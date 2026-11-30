# Research: Layer Management, Precise Pixel Shifting & Transparency Support

**Feature**: `specs/010-layer-management-with-transparency/`

**Date**: 2026-08-31

**Status**: Complete — All NEEDS CLARIFICATION items from plan.md resolved via research

---

## R1: Image Storage Format Extension (Spec 009 Compatibility)

**Question**: How should layer metadata and pixel transparency be stored while maintaining Spec 009 tile deduplication?

**Research Summary**:

Spec 009 established a hybrid storage model:
- **PDI file**: Deduplicated tile sheet (imagetable, one PDI per image)
- **JSON file**: Frame-to-tile position mapping + metadata

Current JSON schema (Spec 009):
```json
{
  "version": "1.0",
  "frames": [
    {
      "frameIndex": 0,
      "positions": [1, 1, 2, 2, ...],  // 375 tile indices (25×15 grid)
      "duration": 100
    }
  ]
}
```

**Decision**: Extend JSON to include layer structure while keeping PDI unchanged.

**New JSON Schema**:
```json
{
  "version": "1.1",
  "frames": [
    {
      "frameIndex": 0,
      "duration": 100,
      "layers": [
        {
          "layerIndex": 0,
          "name": "Background",
          "positions": [1, 1, 2, 2, ...],  // 375 tile indices
          "transparency": [0, 0, 1, 0, ...]  // 375 bytes: 0=opaque, 1=transparent, 2=empty
        },
        {
          "layerIndex": 1,
          "name": "Character",
          "positions": [0, 0, 0, 9, ...],
          "transparency": [2, 2, 2, 0, ...]
        }
      ]
    }
  ]
}
```

**Rationale**:
- Backward compatible: old images load with all pixels treated as opaque (transparency = 0)
- Per-layer positions allow independent tile management per layer
- Transparency array is compact (1 byte per pixel position)
- Tile deduplication still applies per-layer (Spec 009 `ImageStoreCodec.pruneUnusedTiles()` called per layer)
- No changes to PDI format required (layers are logical containers, not physical separation)

**Alternatives Rejected**:
- **Multiple PDI files per image**: Bloats storage for multi-layer frames; complicated file management
- **Embed in PDI metadata**: Playdate PDI format is immutable; custom extensions would break SDK compatibility

**Evidence**: Playdate SDK `playdate.json` module supports arbitrary nested structures; no custom parser needed.

---

## R2: Pixel Transparency State Representation (revised — per-pixel, in the tile)

**Question**: How is a transparent pixel encoded and rendered?

**Research Summary**:

The early draft stored a per-cell `transparency` array (0/1/2) alongside `positions`. User clarification: transparency is **per pixel** and is only ever set in the Pixel View. A per-cell array cannot express "pixel (6,5) transparent, (5,5) ink in the same 16×16 cell", and `spec.md` also requires that two tiles with the same ink pattern but different transparency deduplicate separately — which only works if transparency is part of the tile.

**Decision**: Transparency lives **per pixel, directly in the 16×16 tile bitmap**, as `gfx.kColorClear`.
- A tile pixel is one of: black (ink), white, transparent (kColorClear).
- `ImageStoreCodec.hashTile` and `imagesVisiblyEqual` compare **3 classes** (black / white / clear), so a white-background tile and a transparent-background tile with the same ink never collide.
- There is **no** per-cell `transparency` array in the JSON. A layer is just `{layerIndex, name, positions[375], visible}`.
- Per-layer non-ink state: Layer 1's non-ink pixels are **white**; Layers 2–3's non-ink pixels are **transparent**. The Pixel/Zoom/Tile edit paths take a per-layer "off state" and, on the upper layers, a whole white tile collapses to "absent" (position 0).

**Pixel View Rendering**:
- Ink: black fill (existing)
- Transparent: checkerboard pattern (FR-011)
- White: white cell (existing)

**Pixel View Input (Fifth Round, 2026-09-01 — from hardware testing)**: painting is **A only**. The earlier design gave B its own paint action ("B sets the layer's non-ink state"); on device this was unwanted (users paint with A) and, worse, the B-held zoom-out gesture dropped a stray non-ink pixel into the tile on every use. B in Pixel View is now inert as a paint key — it only serves the zoom-out modifier (B held + Crank backward, Contract PR-01). Nothing became unreachable: the A toggle already covers `ink ↔ non-ink` per layer, so an A-press on ink on an upper layer erases straight to transparent. `beginStroke()` lost its `button` parameter and the `strokeButton` state; `BButtonDown/Up` are explicit no-ops. Supersedes FR-007's B-paint clause.

**Backward compatibility**: legacy tiles are only black/white, so the 3-class hash and comparison behave exactly as the old 2-class versions did — legacy images are unaffected.

**Alternatives Rejected**:
- *Per-cell 0/1/2 transparency array*: cannot represent mixed-transparency cells; contradicts the "different transparency → different tile" dedup rule.

**Evidence**: Playdate 1-bit images natively carry a transparency mask (`kColorClear`); the existing sheet-compose / slice pipeline already uses `kColorClear` backgrounds, so it preserves transparent pixels without change.

---

## R3: Layer Rendering Order and Active Layer

**Question**: When multiple layers are present, which layer(s) should be rendered in Tile View? Should only the active layer be editable?

**Research Summary**:

Current architecture (single implicit layer per frame):
- Tile View shows complete rendered frame (all tiles stacked)
- Zoom View shows tile-sized chunk of current frame with detailed view
- Pixel View shows 16×16 pixel detail edit area

With layers, two approaches possible:

**Option A: Composite All Layers (Layer Stack)**
- Tile View renders all layers stacked (Layer 1 bottom, Layer N top)
- User sees full composition while editing any layer
- Zoom/Pixel View only edits active layer
- Pro: WYSIWYG (what-you-see-is-what-you-get)
- Con: Performance cost; per-frame tile recalculation affects all layers

**Option B: Single Active Layer (Current Behavior)**
- Tile View renders only the active layer
- User sees only current layer content
- Pro: Simpler state management, faster rendering
- Con: User can't see layer interaction/composition until export

**Decision**: **Option A (Composite All Layers)** — implemented as a flat composite cache.

**Rationale**:
- Matches user expectations from traditional layer-based editors
- Spec requirement (US3) emphasizes seeing all layers in Tile View
- Cheap: the composite is one flat 375-entry array per frame, rendered by the existing tilemap

**Implementation** (as built):
- `imageData.frameLayers[f]` (exactly 3 layers) is the source of truth; `imageData.frames[f]` is a derived flat array where, per cell, the topmost layer with a non-empty tile wins (`LayerModel.compositeToFlat`), else Layer 1's white tile.
- The composite cache is regenerated after every layer mutation (draw, shift, clear, frame add/switch).
- Only the active layer is edited (Zoom/Pixel edits and the Tile-View toggle all route through `writeActiveLayerPosition`).
- Per-pixel transparency lives in the tile bitmap itself (kColorClear), so where an upper layer's tile has clear pixels the lower layers already show through when that tile is drawn.
- **Layer-dependent non-ink colour**: on Layer 1 the "off" tile is the white base tile (index 1); on Layers 2–3 it is "absent" (index 0 → nothing drawn → transparent). `writeActiveLayerPosition` maps a white write to "absent" on the upper layers.

**Evidence**: the existing tilemap render path already draws a flat 375-entry array; no new compositing engine needed.

---

## R4: Layer Persistence Across Frame Switches

**Question**: When user switches frames, which layer should be active? Index-based or content-based?

**Research Summary**:

Scenario: Frame 1 has 3 layers, Frame 2 has 2 layers. User is on Frame 1, Layer 2. Switches to Frame 2.

**Option A: Reset to Layer 1**
- Simple state logic
- Pro: No confusion about non-existent layers
- Con: Repetitive; user must re-select layer on every frame switch

**Option B: Preserve Index with Wrap-Around**
- Active layer index preserved if it exists in new frame
- If index >= frame layer count, wrap to Layer 1
- Pro: Reduces re-selection work; consistent with animation software (Aseprite)
- Con: Risk of working on "wrong" layer if layer counts differ significantly

**Option C: Preserve by Name/ID**
- If layer with same name exists in new frame, activate it
- Pro: Sophisticated; assumes consistent layer naming
- Con: Requires layer IDs; complicates state management

**Decision**: **Option B (Preserve Index)** — trivially, since Third Round fixed every frame at exactly 3 layers.

**Rationale**:
- Every frame has all 3 layers, so a preserved index (1..3) always exists — no wrap is ever needed in practice.
- A defensive `clampActive` to Layer 1 stays in the code for corrupt/legacy data only.
- Minimizes user re-selection work (edit Layer 2 across multiple frames).

**Evidence**: Existing Hans-Dither frame cycling uses index preservation; extending to the fixed 3 layers is natural.

---

## R5: Frame Management View Navigation (revised Third Round)

**Question**: How is the Frame Management View reached and navigated? (There is no Layer View any more — layers are fixed.)

**Research Summary**:

Existing list-navigation pattern (SelectionRoom): D-Pad moves the cursor, A confirms, B cancels/back.

**Design Decision**: One flat view, one entry gesture.

```
Tile View  --(hold B + Crank counterclockwise)-->  Frame Management View
Frame Management View  --(release B)-->  Tile View
```

**In the Frame Management View**:
- D-Pad Up/Down = move the list cursor between frame entries (clears any mark)
- A = mark the frame under the cursor
- A again on the marked frame = delete it (two-step confirmation) — rejected if only one frame remains
- Left / Right (with a frame marked) = move the marked frame one slot earlier / later (clamped at the ends); the mark follows
- release B = return to Tile View; `currentFrame` is clamped into the new sequence

**Rationale**:
- One gesture in (hold B + Crank back), one gesture out (release B) — no hierarchy, so FR-024 ("prevent navigation loops") is satisfied trivially.
- **Delete is confirmed with a second A, not B**: the user is *holding* B the whole time (that hold is what keeps them in the view), so B cannot also mean "delete". Two A-presses is the Session-1 two-step safety pattern with A in place of B.
- B + Crank-backward in Tile View was a no-op (`zoomTickAccu <= -ZOOM_TICK_THRESHOLD` — "outermost zoom, backward is a no-op"), so the entry gesture is free and does not touch the Contract CR-01 zoom chain.
- Reuses the SelectionRoom list-navigation feel.

**Evidence**: Existing EditorRoom `handleCrank` already reserves the B + backward-crank slot as an explicit no-op; SelectionRoom provides the list-UI precedent.

---

## R6: Tile Recalculation After Pixel Shifts

**Question**: When user shifts content pixel-by-pixel (US1), how should tiles be recalculated to maintain visual integrity?

**Research Summary**:

Current tile system (Spec 009):
- ImageStore stores content as 16×16 tile indices
- Each position in frame references a tile from the tile sheet (imagetable)
- Tiles are deduplicated via hash (same 16×16 pixel content = same tile index)

Pixel shifting requirement: User holds B + arrow to shift all frame content 1 pixel in any direction.

**Challenge**: Shifting by 1 pixel moves content within and across tile boundaries. Example:
- Pixel at tile position (1,0) shifts up → wraps into tile above (0,15)
- Pixel at tile position (0,0) shifts up → wraps to opposite edge or out-of-bounds

**Decision**: Implement via intermediate pixel buffer → tile recalculation

**Algorithm**:
1. Extract all pixels from current frame (iterate all layer positions, fetch tile content)
2. Shift entire pixel buffer by 1 pixel in requested direction (use wraparound or clamp)
3. Re-tile the shifted buffer via Spec 009 `ImageStoreCodec.pruneUnusedTiles()` per layer
4. Update frame positions with new tile indices

**Rationale**:
- Decouples shift logic from tile boundary issues
- Reuses existing Spec 009 tile pruning logic (proven, tested)
- Performance acceptable: 400×240 image = 240×240 pixel buffer (typical artist resolution), single shift per frame = ~57KB memory overhead
- Matches user mental model: "shift content" not "remap tile indices"

**Alternatives Rejected** *(the "per-tile shifting" rejection below was itself overturned on 2026-09-01 — see the Nachtrag)*:
- **Direct tile index remapping**: Error-prone at boundaries; tile index logic becomes fragile

**Evidence**: Spec 009 already provides robust tile recalculation via ImageStoreCodec; reuse proven code.

**Nachtrag (Review nach Hardware-Test, 2026-09-01, ADR-043)** — der oben
beschriebene Ganz-Ebenen-Ansatz wurde in ZWEI Runden ersetzt:

1. *Perf.* `LayerModel.shiftLayerContent` lief bei jedem Tastendruck ueber
   die ganze Ebene. Standalone-Messung (375-Tile-Ebene, ein 1px-Schritt):
   **~192.000 `image:sample()`-Aufrufe + 375 `image.new()`** — auf dem
   Playdate geschaetzt mehrere hundert ms je Tastendruck (genau das im Risk
   Record vorhergesehene Risiko). *(Erste, verworfene Loesung: dieselbe
   Ganz-Ebenen-Verschiebung, Materialisierung ans Gesten-Ende aufgeschoben —
   `pendingShift`/`flushLayerShift`.)*
2. *Umfang.* Die zweite Rueckmeldung: verschoben werden soll **nur die Zelle
   unter dem Cursor**, nicht der ganze Screen; der Inhalt soll in die
   Nachbarzelle wandern und dort bleiben.

**Neuer Ansatz — `LayerModel.shiftTileContent(entry, active1, cellIdx, dir,
getTile, registerTile)`**: Ausgangszelle + der eine Nachbar in
Schieberichtung bilden einen **2-Tile-Streifen** (32×16 bzw. 16×32), der als
Ganzes um 1px verschoben wird. Die von der Schieberichtung abgewandte Kante
der Ausgangszelle wird mit dem Nicht-Tinte-Zustand gefuellt (weiss / clear
je Ebene); die abgewandte Kante des Nachbarn faellt weg (KEIN Wrap, KEIN
Weiterreichen an eine dritte Zelle). Am Rasterrand ohne Nachbar aendert sich
nur die Ausgangszelle. Innerhalb der Zelle bleibende Pixel wandern einfach
1px mit — die frueher hier notierte Ablehnung „per-tile shifting kann keine
In-Zell-Verschiebungen“ war eine Fehleinschaetzung. ~2500 Ops/Tastendruck,
also synchron je Tastendruck; die aufgeschobene Materialisierung entfaellt.
`LayerModel.shiftLayerContent` + `decodeLayerGrid`/`materializeShiftedGrid`/
`imageFromGrid` sind entfernt. Details: [ADR-043](../../docs/arc42/adr/ADR-043-Pixel-Verschiebung-pro-Tile.md).

---

## R7: Backward Compatibility (Old Images Without Layers)

**Question**: How should existing images (from Spec 009, created before layer support) load correctly?

**Research Summary**:

Current JSON (Spec 009) has no `layers` array:
```json
{
  "version": "1.0",
  "frames": [{"frameIndex": 0, "positions": [...], "duration": 100}]
}
```

New JSON (this feature) includes `layers` array.

**Decision**: Automatic upgrade on load, detected by **structure** not by the version field.

**Algorithm** (as built):
1. On load, look at `frames[1]`. If it has a `.layers` table → v1.1 (nested). Otherwise → v1.0 (flat 375-entry array per frame).
2. v1.0: each flat frame becomes `{duration, layers=[{layerIndex:0, name:"Layer 1", positions:<copied>, visible:true}]}`.
3. **Every frame is then padded to exactly 3 layers** (Layers 2–3 = empty: all positions 0). No `transparency` array anywhere.
4. Next save writes v1.1; empty Layers 2–3 are simply omitted (still 1 layer entry on disk for legacy art).

**Rationale**:
- Structure-based detection is robust against a missing / wrong `version` field (FR-010).
- Old tiles are black/white only, so the 3-class tile hash behaves identically — legacy images render unchanged.
- Padding to 3 on load means the editor never has to special-case "this frame only has 1 layer".

**Evidence**: `playdate.json` parses both shapes; the codec already round-trips the flat form in the Spec 009 tests.

---

## R8: Test Strategy for Layer & Transparency Features

**Question**: What test scenarios are required to verify layer and transparency features work end-to-end?

**Research Summary**:

Constitution V (Testpflicht) requires:
1. Headless tests: `lua tests/headless_tests.lua` MUST pass
2. Build gate: `buildNumber` increment + `pdc Source "Hans Dither.pdx"` MUST succeed

For this feature, focus on pure Lua logic (no simulator/device interaction):

**Headless coverage (as built / to build)** in `tests/headless_tests.lua`:

- **US1 Shift (per-tile, ADR-043)**: `LayerModel.shiftTileContent` moves a known pixel by 1 in each of the four directions; the strip that crosses the boundary lands at the neighbour's facing edge while the neighbour's own content shifts along and its far edge is discarded (2-tile strip); repeated presses accumulate the content in the neighbour; a pixel not on the leading edge just moves 1px and stays; at the tile-grid edge only the source tile changes (no wrap); on an upper layer a source tile emptied by the shift collapses to `absent` (0). `EditorRoom:shiftActiveLayer(dir, cellIdx)` touches only the source cell + one neighbour, leaves the base layer and other frames untouched, recomposites the 1–2 affected cells; without `cellIdx` it uses the editor cursor's cell. ZoomRoom B+arrow forwards `slots[<cursor slot>].frameIndexPos` and keeps the zoom cursor put so repeated presses walk the same tile.

- **US2 Transparency**: PixelRoom paints with **A only** (Fifth Round) — an A-press on ink erases to the layer's off-state (white on Layer 1, kColorClear on Layers 2–3); a lone B-tap is inert (no stray pixel on zoom-out); B held + Crank backward still zooms out; 3-class `hashTile` separates white-bg and transparent-bg tiles; `setCurrentTile` reads the three classes back.
- **US3 Layer/Frame Switching (Fourth Round)**: B + Up/Down cycles the 3 layers with wrap; B + Left/Right steps frames (B + Right at the last frame appends a deep copy); the Crank with no B switches nothing; the active layer index is preserved across frame switches; a B-release that followed a B + D-Pad nav does **not** also fire the eyedropper (`bNavConsumed`).
- **US3 fixed-3**: `LayerModel` always yields exactly 3 layers; load pads to 3; save omits empty Layers 2–3; a v1.0 flat image loads as 3 layers.
- **US5 Tile Picker (Fourth Round)**: Crank without B steps the active tile through the *referenced* indices — scanned from the layer positions (`frameLayers[*].layers[*].positions`), so a tile on a covered layer is still reachable — at ~30°/tile with wraparound; overlay auto-hides ~1.5 s after the last turn; the eyedropper toast shows "Tile N picked".
- **Editing model**: an edit on Layer 2 does not touch Layer 1; the A-press eraser on an upper layer returns the cell to "absent" (0), not opaque white; round-trips through save/reload.
- **US4 Frame Management**: reorder moves a frame one slot (clamped at ends); delete removes it (rejected at 1 frame); `currentFrame` clamps on return; reorder/delete persist through save/reload.

**Rationale**: headless tests catch SDK-API misuse and state-management bugs before the simulator; pixel-through-PDI round-trips (`image:draw` is a no-op in the mock) are verified manually in the simulator instead.

---

## R9: Layer Count — Fixed Structure of Exactly 3 (revised Third Round)

**Question**: Should the number of layers per frame be user-modifiable at all?

**Research Summary**:

Second Round set a *maximum* of 3 layers (Layer 1 mandatory, 2–3 optional, add/delete via a Layer View). Third Round (2026-08-31) tightened this: layers are a **fixed structure of exactly 3 per frame**, like the hard cap of 12 animation frames — there is no gesture and no UI to add or remove a layer.

**Decision**: **Every frame has exactly 3 layers, always.**
- Layer 1 (index 0): bottom/base. Its non-ink pixels are **white** (Layer 1's background).
- Layers 2–3 (index 1–2): stacked above. Their non-ink pixels are **transparent** (kColorClear) so lower layers show through.
- No add, no delete. The layer count is not part of the editing model — it is a constant.
- An entirely empty Layer 2 or 3 is **omitted from the saved JSON** and reconstituted on load; single-layer artwork stays compact on disk.

**Rationale**:
1. **Simplicity (Constitution IV)**: no add/delete state machine, no active-layer-was-deleted handling, no Layer View. `activeLayer` is a plain 1..3 cursor.
2. **Backward Compatibility**: a legacy flat image becomes Layer 1 + two empty upper layers; the save still writes a single layer entry while 2–3 stay empty.
3. **Predictability**: fixed 3 × 375 tile-index positions per frame; frame switching never changes the layer count, so the active index always exists.
4. **Matches the 12-frame precedent**: hard, simple limits are explicitly encouraged (Constitution IV) and already used for frames.

**Alternatives Rejected**:
- *1–3 optional layers with add/delete (Second Round)*: needs a Layer View, delete-active-layer handling, and a "how do you create Layer 2" gesture the spec never defined — more UI and state for no clear workflow gain.

**Implementation Impact**:
- **Data Model**: `LayerModel` always builds/validates exactly 3 layers; `addLayer`/`deleteLayer` are removed.
- **Storage Format**: on save, trailing empty upper layers are dropped (1–3 layer entries on disk); on load, every frame is padded back to 3.
- **Pixel editing**: the non-ink (A-press eraser) result is white on Layer 1, transparent on Layers 2–3 — the Pixel/Zoom/Tile edit paths take a per-layer "off state". *(Fifth Round: the A-press eraser is the only paint route in Pixel View; B does not paint.)*
- **US4**: no Layer View. US4 becomes a **Frame Management View** (reorder + delete frames, min. 1).

**Status**: ✅ Clarified (Spec 010 Clarifications, Third Round). Supersedes the Second-Round "1–3 optional" model.

---

## R10: Tile View Control Redesign (Fourth Round — from hardware testing)

**Question**: On device, layer + frame switching on the Crank felt awkward and the Crank was otherwise idle in Tile View. What should the Tile View controls be?

**Research Summary**:

Hardware testing of the Third-Round build showed three problems: (1) "hold Up/Down + full Crank revolution" for a *single* layer step is slow and easy to overshoot; (2) a full 360° revolution to advance one frame is imprecise; (3) the Crank does nothing useful on its own in Tile View, while tile selection still requires walking the cursor onto an existing tile and eyedropping it.

**Decision**: Move layer/frame switching to **B + D-Pad**; give the free Crank a **tile picker**.

```
B + Up / Down     -> active layer  +1 / -1   (wrap 1..3)
B + Left / Right  -> frame  prev / next      (B + Right at last frame = append deep copy)
Crank (no B)      -> tile-picker overlay: FULL revolution (>=360deg, signed) to open;
                     then ~30 deg/tile through the REFERENCED tiles, wrap  (Tenth Round)
B + Crank fwd/back-> zoom chain / Frame Management View   (UNCHANGED)
short B-tap       -> eyedropper; Bauchbinde shows "Tile N picked" ~1.5 s
```

**Rationale**:
- **One press = one step** for layer and frame — no revolution counting, no overshoot.
- The picker iterates only tiles actually referenced by the image, scanned from the **layer positions** (`frameLayers[*].layers[*].positions`, skipping `0`) — **not** the flat composite cache. The cache keeps only the topmost tile per cell (`compositeToFlat`), so a tile that lives only on a covered layer would be missing and could disappear mid-session when a higher layer covers its cell. `imagetable:getLength()` is also wrong (session-orphaned tiles, pruned only on save). Selecting index 1 (white) means "no selection" (`activeTile = nil`, toggle mode) — set with an explicit `if`, not `(picked == 1) and nil or picked` (Lua yields `picked` there, always). `EditorRoom:buildPauseMenuImage` (the pause/context view, CR-06) shares this exact scan — its old composite-cache iteration under-counted covered-layer tiles in "Tiles: N".
- `referencedTileIndices()` is the plain factual scan (no seed). `pickerList()` memoises it for the picker (`stepTilePicker` can fire ~12×/`update()` on a fast crank, plus once per `draw()`; invalidated on every tile mutation via `recompositeCell`/`recompositeCurrentFrame`/`entered()`) **and prepends index 1** as the deselect slot so the toggle-mode path is always reachable — even for an image where no cell references tile 1 (which would otherwise strand the picker). The pause view calls the un-seeded scan directly, keeping its count factual.
- `bNavConsumed` latches when B + D-Pad runs, so the subsequent B-release does not also fire the eyedropper. It is cleared only in `BButtonDown`/`BButtonUp`, never derived from live button state (the user may release the direction key before B).
- **CR-01 preserved**: the B branch of `handleCrank` still calls `getCrankTicks(4)`; the no-B branch uses `getCrankChange()` — never both APIs for logic in one frame. *(Tenth Round, 2026-09-07)* the no-B branch now has **two** signed `getCrankChange()` accumulators, used one at a time by `pickerVisible`: while the picker is closed, `pickerArmDegrees` accumulates until `|·| ≥ PICKER_ACTIVATE_DEGREES` (360°) and opens it (jiggle cancels toward 0; either direction opens; the opening turn selects no tile); while it is open, `crankAccumDegrees` does the unchanged 30°/tile stepping. Reset on activation, on the 1.5 s auto-hide, on any B-hold, and on `entered()`.
- B + arrow means pixel-shift in Zoom View (FR-001) and layer/frame switch in Tile View — different rooms, no conflict.

**Alternatives Rejected**:
- *Keep layer/frame on the Crank, add a modifier for the picker*: adds a third Crank mode; the Crank was already the awkward part.
- *Tick-based picker via a second `getCrankTicks(tpr)`*: `getCrankTicks` is stateful in this codebase (see `EditorRoom:update` line ~941) and the headless mock can't catch a tpr-switching bug — would ship blind to hardware.

**Status**: ✅ Implemented (EditorRoom; headless green). Supersedes the "Up/Down + Crank" layer control and "Crank alone = frames" from R3/R4/R9. **Tenth Round (2026-09-07, hardware testing)**: the picker opened on the smallest crank movement — incidental contact while docking/undocking the Crank kept popping the overlay. Added the full-revolution activation gate (`pickerArmDegrees`, signed, ≥ 360°). B + Crank tick thresholds untouched. See ADR-042 (Tenth-Round amendment).

---

## R11: Frame Thumbnails in the Frame Management Room (Eighth Round — from hardware testing)

**Question**: How does the Frame Management Room render every frame as a rectangular thumbnail (FR-019) without blowing one frame on `entered()`?

**Research Summary**:

`SelectionRoom` (the "Bild-Auswahl-Room" the user referenced) renders its grid with `playdate.ui.gridview` and per-cell thumbnails from `ImageStore.getPreviewImage(id)` — a *saved* preview. Frames have no saved preview. The candidate render is: for each frame `f`, feed `imageData.frames[f]` (the flat 375-entry composite cache) into a `playdate.graphics.tilemap` (`setTiles(imageData.frames[f], 25)`), draw it into a 400×240 image, then `image:scaledImage(cellW/400)` into the grid cell.

Spec 010's own history is the warning here: the R6 Nachtrag measured the whole-layer pixel shift at **~192,000 `image:sample()` calls per keypress**. A naïve "rebuild all 12 thumbnails every draw" would be the same mistake.

**Decision**: **Build once, cache, invalidate narrowly — and measure on device before committing to full-frame renders.**

- On `FrameManagementView:entered()`: build `thumbCache[f]` for every frame (≤ 12). One tilemap render + one `scaledImage` per frame.
- **`thumbCache` is keyed by sequence position** and is **not** touched by `swapFrames` (which only swaps `frameLayers` and `frames`). `moveMarked` gets one *added* line: `thumbCache[marked], thumbCache[t] = thumbCache[t], thumbCache[marked]` right next to each `swapFrames` step. With that line, **reorder costs zero re-render**; without it the grid shows stale thumbnails.
- **Delete**: `table.remove(thumbCache, i)` alongside the two `table.remove` calls — zero re-render.
- No thumbnail changes while merely navigating (the room cannot edit pixels).
- **Device measurement (R-33, owner Merlin)**: time the `entered()` build for a 12-frame image on hardware. If it exceeds ~1 frame, fall back to lazy per-cell rendering in `drawCell` with a small LRU, or a coarser scale. Decision recorded in ADR-048 after the measurement.

**Rationale**: the room is entered rarely and deliberately; a one-time build on entry is the natural budget. Keying the cache by position + swapping alongside `swapFrames` means reorder — the common in-room action — costs nothing. Building inside `FrameManagementView` from `imageData.frames` + `imageData.imagetable` keeps the no-`import "EditorRoom"` rule (`main.lua` wires the room graph by DI).

**Alternatives Rejected**:
- *Rebuild all thumbnails per `draw()`*: the R6 mistake; 12 tilemap renders per frame.
- *Ask `EditorRoom` for each frame image*: would need `FrameManagementView` to import or deeply couple to `EditorRoom`; the room already only holds a passed `editorRoom` reference for the Spec 011 hooks.
- *Render at full 400×240 and let `gridview` scale on draw*: `gridview:drawInRect` does not scale cell content; scaling must be baked into the cached image.

**Evidence**: `playdate.graphics.tilemap` + `image:scaledImage()` are SDK primitives already used elsewhere in the codebase; `SelectionRoom` proves the `gridview` + per-cell-image pattern.

---

## R12: Frame Management Room Lifecycle & Exit Gesture (Eighth Round — from hardware testing)

**Question**: The room becomes persistent (enter B + Crank backward, leave B + Crank forward). How is the exit made deterministic, given the entry gesture is *also* a B + Crank motion on the same axis?

**Research Summary**:

Today `FrameManagementView` is a hold-B modal: `entered()` records `bWasHeld`, `update()` exits when B goes held→released. `c2cbb6f fix(spec 010): FrameManagementView-Sackgasse beim B-Timing verhindern` exists because that timing already had a dead-end (the last entry-gesture crank tick could arrive after the B release, leaving `bWasHeld` false and no way out).

The Eighth-Round design removes the B-release exit entirely and makes exit **B + Crank forward**. But: `EditorRoom.handleCrank` fires `openFrameManagementView()` at `zoomTickAccu <= -ZOOM_TICK_THRESHOLD` (4 backward ticks) and does **not** reset the accumulator on room switch (`EditorRoom:entered()` does, on the *return* trip). On entry the user has just cranked backward with B held; the crank is still decelerating and can jitter forward. Those forward ticks would feed straight into a room whose only exit is forward ticks — the c2cbb6f bug class, mirrored onto the forward axis. `research.md` R10 also warns that this codebase's `getCrankTicks` is stateful/shared and that mixing it with `getCrankChange()` in one frame violates CR-01.

**Decision**: **Arm the exit with a one-shot boolean; one crank API in the room.**

- `FrameManagementView` session state adds `bReleasedSinceEnter` (false on `entered()`) and `crankAccu` (0 on `entered()`).
- `update()`: read `playdate.getCrankTicks(4)` **once** (same `tpr` as `EditorRoom`; never `getCrankChange()` in this room — CR-01), add to `crankAccu`.
  - If B **not** pressed → `bReleasedSinceEnter = true`.
  - If B pressed **and** `bReleasedSinceEnter` **and** `crankAccu >= ZOOM_TICK_THRESHOLD` → `returnToEditor()`.
- The B-release exit path and `bWasHeld` are deleted.

**Rationale**: the arming boolean makes entry and exit symmetric ("release B, then do the forward gesture") without any reasoning about crank deceleration or tick signs. It is a single pure state bit → headless-testable by feeding a `(ticks, bPressed)` sequence and asserting the exit fires only after a B-release. Reusing `ZOOM_TICK_THRESHOLD` and `getCrankTicks(4)` keeps the room consistent with the editor's crank accounting.

**Spec gap**: `FR-022` does not mention arming. Recorded in the plan's *Spec refinements surfaced during planning*; `FR-022` should gain the clause + an Edge Case.

**Alternatives Rejected**:
- *Fresh accumulator, rely on residual ticks being backward*: assumes the user's hand stops instantly; false on a physical crank (advisor).
- *Exit on a button instead of the crank*: the user explicitly asked for "B + Kurbel vorwärts raus".
- *Keep the B-release exit as a second way out*: reintroduces the c2cbb6f fragility this round is meant to remove.

**System menu** *(revised — Ninth Round, `/speckit-clarify` 2026-09-06)*: the earlier draft had the room register **no** menu items. The clarification aligns the room's controls to `SelectionRoom`, whose destructive/creational actions live on the Playdate system menu ("new / copy / delete image"). So the room now, in `entered()`, calls `getSystemMenu():removeAllMenuItems()` then registers **"delete frame"** and **"duplicate frame"** (mirroring `SelectionRoom:buildSystemMenu`). "delete frame" acts on the **cursor** frame and opens the reused `SelectionRoom` confirm dialog (`confirmingDelete` state + `drawConfirmDeleteDialog`, A = yes / B = no); rejected with no dialog at 1 frame. "duplicate frame" deep-copies the cursor frame (`LayerModel.cloneFrameLayers` + flat-composite copy), inserts at `cursor+1` in both `frameLayers` and `frames`, notifies `onFramesReindexed({ inserted = cursor+1 })`; rejected at 12 frames. `EditorRoom:entered()` already rebuilds its own menu on return, so there is no leakage. **`A` becomes a plain mark/unmark toggle** (it no longer deletes) → the `movedSinceMark` bit is dropped. Recorded in ADR-048.

**Reorder decomposition**: `FR-021` "Up/Down by one grid row" = a 3-position move (`numColumns = 3`). A single `swapFrames(from, from±3)` misorders the two intervening frames and produces a `{swapped}` reindex payload Spec 011's `onFramesReindexed` would mis-apply. **Decision**: Up/Down runs *sequential adjacent* `swapFrames` (up to `numColumns` steps, fewer at the ends), each firing `onFramesReindexed({swapped})`. Net effect is observably remove-and-insert; mechanically it is only the adjacent swaps the code and Spec 011 already handle. No new reindex payload for reorder. *(The Ninth-Round "duplicate frame" does need a new `{ inserted }` payload for `undoHistory:remapFrames` — the mirror of the `{ removed }` shift; its exact shape is a task-level detail.)*

**Evidence**: `EditorRoom.handleCrank` (lines 1042–1065) for the entry gesture and the shared crank drain; `FrameManagementView.moveMarked`/`swapFrames`/`deleteMarked` for the reorder + Spec 011 hooks; `c2cbb6f` commit message for the B-timing precedent.

---

## R13: Consolidated Tile View Overlay Bar (Eighth Round — from hardware testing)

**Question**: How do the frame/layer label (FR-015), the tile-picker filmstrip (FR-025), the "Tile N picked" toast (FR-027), status messages, and the Spec 011 `UndoPrompt` share the Tile View without covering the cursor or each other (FR-028 / SC-008)?

**Research Summary**:

Current `EditorRoom.draw`:
- `bauchbinde:drawBottom(label, side, 400, 240)` — label always at the **bottom**, horizontal `side` chosen from `cursor.x` (Spec 006 FR-003 convention).
- `drawTilePickerOverlay()` — a panel at **screen centre** (`px=(400-panelW)//2`, `py=(240-panelH)//2`), over the artwork and often the cursor. This is the reported defect.
- `statusMessage` → a **second** `bauchbinde:drawBottom(statusMessage, "left", ...)` — collides with the label when the cursor is on the right half (both bottom-left).
- `UndoPrompt.draw()` — centred modal box (Spec 011), drawn last.

The Bauchbinde already follows a "opposite the cursor" convention *horizontally*. The fix generalises it *vertically* and folds the picker + status into the same region.

**Decision**: **One anchored region, pure placement functions, `UndoPrompt` stays its own layer.**

- `overlayAnchor(cursorY, rows)` → `"bottom"` if `cursorY <= rows/2` else `"top"` (tie → `"bottom"`). Horizontal `hSide` unchanged.
- `overlayRegionRect(anchor, contentHeight, screenH)` → the band rect; `contentHeight` grows when the picker filmstrip is visible (label line + filmstrip stacked).
- `EditorRoom.draw` composes **one** content block for the region: `pickMessageVisible and pickMessage or "<frame/layer label>"`, plus `statusMessage` as a second line **in the same band** (no separate fixed-side `drawBottom` — this removes the pre-existing collision), plus the picker filmstrip when `pickerVisible`.
- `Bauchbinde` gains `vAnchor` (`"top"|"bottom"`); `drawBottom` becomes a `vAnchor="bottom"` wrapper.
- `drawTilePickerOverlay`: horizontal centring kept; vertical position becomes `vAnchor`-relative instead of screen-centre.
- `UndoPrompt.draw()` still drawn last as a separate modal layer (Spec 011 FR-013 requires it stay fully modal — it cannot fold into a passive band). Its centred box already clears a top- or bottom-anchored bar; ADR-049 records the coordination rule so future changes keep it.
- Headless test (SC-008): for every `cursorY` in `1..GRID_ROWS`, `overlayRegionRect(overlayAnchor(cursorY, GRID_ROWS), h, 240)` does not intersect `cursorCellRect(cx, cursorY)`; with the picker visible, the label / filmstrip / status sub-rects are pairwise disjoint.

**Rationale**: the placement is a handful of pure integer functions — no rendering needed to test the contract that satisfies SC-008. Keeping `UndoPrompt` separate respects the Spec 011 modality requirement and avoids re-opening Spec 011. Folding status into the band fixes a latent collision for free.

**Alternatives Rejected**:
- *Merge `UndoPrompt` into the bar*: breaks Spec 011 FR-013 (full modality) / SC-005 (verified headless V20) — a Spec 011 renegotiation, out of scope.
- *Keep the picker centred but shrink it*: still over the artwork; does not satisfy "never covers the cursor".
- *Anchor purely by `cursor.x` (horizontal only, as today)*: a horizontally-offset centre panel still overlaps a cursor near the vertical middle.

**Evidence**: `EditorRoom.draw` (lines ~1134–1174), `Bauchbinde.lua` (`drawBottom` only), `drawTilePickerOverlay` (lines ~1100–1132); Spec 011 `UndoPrompt` + FR-013 / SC-005.

---

## Summary Table (Updated)

| Research Item | Decision (current) |
|---------------|--------------------|
| R1: Storage Format | JSON v1.1: `frames[].layers[].{layerIndex,name,positions[375],visible}`; **no** transparency array |
| R2: Transparency State | Per-pixel `kColorClear` in the tile; 3-class tile hash (black/white/clear) |
| R3: Layer Rendering | Composite all 3 layers into a flat cache; topmost non-empty cell wins |
| R4: Frame Switching | Preserve active layer index (all frames have 3 layers, so it always exists) |
| R5: Frame Management View | One flat view; enter with B + Crank-backward from Tile View, exit on B release |
| R6: Pixel Shifting | Decode layer → 400×240 buffer → shift 1px (wrap) → re-tile all 375 cells |
| R7: Backward Compat | Structure-based v1.0/v1.1 detection; pad every frame to 3 layers on load |
| R8: Tests | Headless section per user story + Constitution V gates |
| R10: Tile View Controls | B + Up/Down = layer, B + Left/Right = frame, Crank = tile picker (scans layer positions, not the composite cache); B + Crank unchanged. **10th round**: the picker opens only after a **full crank revolution** (≥360° net, signed `pickerArmDegrees`, either direction); 30°/tile stepping unchanged once open |
| **R9: Layer Count** | **Exactly 3 layers per frame, always — no add/delete (Third Round)** |
| **R11: Frame Thumbnails (8th)** | Build `thumbCache` once on `entered()`; key by position + swap alongside `swapFrames` (reorder = 0 re-render); `table.remove` on delete; device-measure the `entered()` build (R-33) |
| **R12: Frame Room Lifecycle (8th + 9th)** | Persistent room; enter B+Crank back / exit B+Crank forward; exit **armed** by `bReleasedSinceEnter`; one crank API (`getCrankTicks(4)`); B-release exit + `bWasHeld` deleted; reorder = sequential adjacent `swapFrames` (Spec-011-safe). **9th round**: controls mirror `SelectionRoom` — A is a mark/unmark toggle; delete + duplicate are system-menu items with the reused confirm dialog; `movedSinceMark` dropped |
| **R13: Consolidated Overlay (8th)** | One region on the cursor-opposite edge (`overlayAnchor(cursorY, rows)`); label + picker filmstrip + toast + status folded in; `UndoPrompt` stays a separate modal layer; SC-008 = pure placement functions |

---

**Status**: ✅ Research complete — Third-Round fixed-3-layer clarification + **Eighth-Round (2026-09-06) Frame Room & overlay consolidation (R11–R13)**.
