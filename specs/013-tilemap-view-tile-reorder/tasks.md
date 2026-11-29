# Tasks: Tilemap-Ansicht mit Nummerierung und Umordnen von Tiles

**Input**: Design documents from `/specs/013-tilemap-view-tile-reorder/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/

**Tests**: verlangt (Constitution V, SC-001…SC-006) — Headless-Lua in der CI, ein PHP-Test.

## Format: `[ID] [P?] [Story] Description`

## Phase 1: Setup

- [x] T001 `.specify/feature.json` auf Spec 013 setzen; Agent-Kontext (`.github/copilot-instructions.md`) auf `specs/013-…/plan.md`
- [x] T002 `Source/pdxinfo` buildNumber +1

## Phase 2: Foundational (blockiert alle Stories)

- [x] T003 [P] `Source/TileOrder.lua`: `canonicalList`, `numberMap`, `swapInValues`, `swapRaw` (contracts/tile-order.md TO-01…TO-04)
- [x] T004 `tests/headless_tests.lua`: `dofile("Source/TileOrder.lua")` vor EditorRoom; Unit-Tests TileOrder (Reihe mit 1/2 + verdeckter Ebene + absent, Nummern, swapRaw tauscht Bilder/Ebenen/Cache/hashIndex, Bild jeder Zelle gleich, No-op bei a == b)

## Phase 3: User Story 1 + 2 — Tilemap sehen und umordnen (P1)

- [x] T005 [US2] `Source/EditorRoom.lua`: `swapTiles(a, b)` (TileOrder + activeTile + Picker-Cache + Tilemap + Undo-Run), `endTileReorderRun()`, `tileNumber(raw)`
- [x] T006 [US1] `Source/TilemapView.lua`: Room nach contracts/tilemap-view.md (gridview 8 Spalten, Nummern, Cursor/Markierung, D-Pad + Kurbel, Basistiles fest, Hinweis, Kurbel-Ausstieg armiert, Menü leeren, Run schließen)
- [x] T007 [US1] `Source/FrameManagementView.lua`: vorzeichenbehafteter Kurbel-Akkumulator; B + Kurbel rückwärts (armiert) → TilemapView; `init(…, tilemapView)`; Kopfzeile
- [x] T008 [US1] `Source/main.lua`: Import/Init TilemapView, FMV mit TilemapView verdrahten; Pause-Bild + Terminate-Save auch in FMV/TilemapView
- [x] T009 [US1] [US2] Headless-Tests: FMV → TilemapView (Arming), Rückweg, Raster/Nummern gezeichnet, Basistiles nicht markierbar, Links/Rechts/Hoch/Runter/Kurbel verschieben, Klemmen bei 3 und N, Menü leer, alle Frames + Ebenen umnummeriert und Bild je Zelle gleich
- [x] T010 [US2] Headless-Test: Umordnen → `newSaveOperation` → gespeicherte Positionen + Sheet-Reihenfolge (über Tag-Fingerabdruck der Imagetable) entsprechen der neuen Reihenfolge; Nummern vor und nach dem Speichern gleich

## Phase 4: User Story 3 — Nummern überall gleich (P2)

- [x] T011 [US3] `Source/EditorRoom.lua`: Tile-Picker-Label und Pipetten-Meldung zeigen `tileNumber`; Pause-Ansicht 6 × 5 Tiles in Originalgröße mit Nummer, Fußzeile „Tiles: N“/„Frames: M“
- [x] T012 [US3] Headless-Tests: Pause zeigt Nummern und max. 30 Tiles; bestehende Erwartungen angepasst (120 → 30; Picker-Labels nach Rang: verdeckte Kachel 7 → „Tile 3“ usw.); Pipette nach Umordnen zeigt neue Nummer

## Phase 5: User Story 4 — Bearbeiten behält die Nummer (P2)

- [x] T013 [US4] `Source/UndoHistory.lua`: `referencesTile(idx)`; Doku der Eintragsart `tileOrder`
- [x] T014 [US4] `Source/EditorRoom.lua`: `isSoleReference` + `placeImage` (data-model.md §4) in `applyTileEdits` und im Rotation-Undo (`resolvePrevIndex`)
- [x] T015 [US4] Headless-Tests: Einzel-Tile behält Nummer + neuen Inhalt; mehrfach verwendetes Tile → neues Tile am Ende, alte Stellen unverändert; Dedup auf vorhandenes Tile; Basistiles nie überschrieben; Snapshot eines gelöschten Frames verhindert das Ersetzen

## Phase 6: User Story 5 — Undo (P3)

- [x] T016 [US5] `Source/EditorRoom.lua`: Label `reorderTiles`, `applyTileOrderEntry` in `undoLast`; `clearUndoHistory`/Laden/Verlassen schließen den Run
- [x] T017 [US5] Headless-Tests: ein Markier-Vorgang = ein Eintrag; Undo stellt Reihenfolge wieder her, Bild unverändert; Markieren ohne Bewegung erzeugt keinen Eintrag; Label

## Phase 7: Backend

- [x] T018 [P] `backend/tests/run_tests.php`: umgeordnetes Sheet + umnummerierte Positionen rendern pixelgleich; `sliceTiles` liefert Tile n aus Sheet-Zelle n

## Phase 8: Verifikation

- [x] T019 Push, CI grün (`gh run list --branch feature/0.4`); Fehler beheben
- [ ] T020 `pdc`-Gate: OFFEN — offener Punkt beim Nutzer (kein SDK auf dem Bau-Server)

## Phase 9: Doku

- [x] T021 [P] arc42: Kap. 4 (Lösungsstrategie), 5 (Bausteine TileOrder/TilemapView), 6 (Laufzeit: Umordnen, Commit mit Nummernerhalt), 8 (Tile-Nummerierung, Undo-Art), 9 + ADR-056/057/058, 10 (Qualitätsszenario), 11 (Risiken: Pixel-Shift erzeugt neue Nummern; ungenutzte Tiles fallen weg), 12 (Glossar)
- [x] T022 [P] `STEUERUNG.md`: Kurbelkette, Tilemap-Ansicht, Nummern in Pause/Picker
- [x] T023 [P] `README.md`: Feature-Liste ergänzen
- [x] T024 spec.md Status, tasks.md abhaken

## Dependencies

T003 → T004, T005 → T006/T009/T011/T014/T016; T006 → T007 → T008; T019 nach allen Code-Tasks; Doku parallel nach T019.
