# Research: Spec 013 — Tilemap-Ansicht, Nummerierung, Umordnen

## R1 — Was ist die angezeigte Nummer?

- **Decision**: Rang eines Tiles in der kanonischen Reihe `{1, 2} ∪ {alle in frameLayers verwendeten Indizes ≤ #imagetable}`, aufsteigend nach internem Index (`TileOrder.canonicalList` / `numberMap`).
- **Rationale**: Während einer Sitzung wächst die Imagetable nur (neue Tiles, Mischbilder mehrerer Ebenen für den Composite-Cache, verwaiste Alt-Tiles). Der interne Index eines neu gemalten Tiles kann deshalb z. B. 57 sein, obwohl es nach dem Speichern Tile 12 ist. `pruneUnusedTilesLayered` behält genau {1, 2} ∪ verwendete Indizes in aufsteigender Reihenfolge → der Rang ist exakt der Index nach dem Speichern. So ist die angezeigte Nummer schon vor dem Speichern „die echte“.
- **Alternatives considered**: (a) Interner Index direkt anzeigen — springt beim Speichern, unbrauchbar für „Nummer = Bedeutung“. (b) Imagetable laufend kompaktieren — teuer, invasiv (Undo-Indizes, Composite-Cache, ZoomRoom-Kontexte).

## R2 — Wie wird umgeordnet?

- **Decision**: Ein Verschiebe-Schritt tauscht zwei interne Indizes `a`, `b` vollständig (`TileOrder.swapRaw`): Bilder in der Imagetable, jede Position jeder Ebene jedes Frames, der flache Composite-Cache `imageData.frames`, die Werte in `hashIndex`. EditorRoom zieht `activeTile` nach und invalidiert den Picker-Cache. Die Tilemap-Ansicht verschiebt ein Tile von Rang p nach p±1 durch `swapRaw(list[p], list[p±1])`; die Menge der internen Indizes bleibt gleich, nur ihr Inhalt wandert.
- **Rationale**: Tausch ist eine Bijektion auf den Verweisen → jede Zelle zeigt danach dasselbe Bild (SC-001). Weil die Bereinigung beim Speichern nach internem Index sortiert, ist die neue Reihenfolge automatisch die gespeicherte (R4). Mischbilder im Composite-Cache haben eigene Indizes außerhalb der Reihe und bleiben unberührt.
- **Alternatives considered**: Eine separate Permutationstabelle in `frames.json` — neues Format (Constitution II), alle Leser (Backend-Renderer, Loader) müssten sie kennen. Abgelehnt.
- **Einfügen vs. Tausch**: Verschieben = Folge von Nachbar-Tauschen (identisch zur Frame-Verwaltung, Spec 010 Ninth Round). Hoch/Runter = 8 Einzel-Schritte.

## R3 — Einstieg in die Ansicht

- **Decision**: Kurbelkette verlängern: Frame-Verwaltung + B + Kurbel rückwärts (armiert nach B-Release) → Tilemap-Ansicht; dort B + Kurbel vorwärts (armiert) → zurück. Der Akkumulator der Frame-Verwaltung wird dafür vorzeichenbehaftet.
- **Rationale**: Gleiche Metapher wie Zoom-In/Out (vorwärts = näher ans Detail, rückwärts = Überblick); keine neue Geste zu lernen, kein Menü-Slot nötig.
- **Alternatives considered**: Systemmenü-Eintrag „tilemap“ in der Frame-Verwaltung (dritter Slot frei) — weniger entdeckbar und bricht die Kettenlogik; kann später ergänzt werden.

## R4 — Speichern/Laden erhalten die Reihenfolge

- **Decision**: Keine Code-Änderung an `pruneUnusedTilesLayered`/Loader nötig; durch Tests abgesichert (Umordnen → Speichern → gespeicherte Positionen und Sheet-Reihenfolge entsprechen der neuen Reihenfolge).
- **Rationale**: Die Bereinigung nutzt `table.sort(keepList)` über interne Indizes — ordnungserhaltend. Der Loader schneidet das Sheet sequenziell. Neue Tiles erhalten beim Malen `#imagetable + 1` → hinten.
- **Backend**: `UploadHandler::handleUpload` speichert die hochgeladenen Bytes unverändert (`move_uploaded_file`), `FrameComposer::sliceTiles` schneidet in Sheet-Reihenfolge, `SyncApi::projectHash` hasht die Bytes → Umordnen ändert den Hash (gewollt, Spec-012-Annahme „Reihenfolge trägt keine Bedeutung“ wird hiermit abgelöst). Neuer Backend-Test sichert die Sheet-Reihenfolge beim Rendern ab.

## R5 — Nummer beim Bearbeiten erhalten

- **Decision**: `EditorRoom:applyTileEdits` und das Rotation-Undo verwenden einen gemeinsamen Pfad: (1) Dedup über `hashIndex` wie bisher; (2) sonst, wenn der bisherige Index `old > 2` im ganzen Bild nur an genau dieser Zelle verwendet wird, das Bild **unter `old` ersetzen** (`imagetable:setImage(old, img)`, `hashIndex` nachziehen); (3) sonst neues Tile anhängen.
- **„Nur hier verwendet“** prüft: alle Ebenen aller Frames (genau 1 Treffer, und zwar diese Zelle), den flachen Composite-Cache aller Frames (kein Treffer außer dieser Zelle — ein Mischbild kann per Dedup zufällig auf `old` zeigen), und die Snapshots gelöschter Frames im Undo-Verlauf (`UndoHistory:referencesTile`). Content-Snapshots brauchen keinen Schutz: `resolvePrevIndex` vergleicht ohnehin den Bildinhalt und registriert bei Abweichung neu.
- **Rationale**: Ohne diese Regel bekäme jedes im Zoom korrigierte Einzel-Tile eine neue Nummer am Ende, und alle späteren Tiles rückten auf — „Nummer = Bedeutung“ wäre beim ersten Pixel kaputt.
- **Alternatives considered**: Immer in place ersetzen — würde andere Verwendungen mitändern. Gar nicht — siehe oben. Pixel-Verschiebung (Spec 010) bleibt bewusst beim Anhängen (Inhalt wandert zwischen Zellen; keine eindeutige Zuordnung).

## R6 — Undo für das Umordnen

- **Decision**: Neue Eintragsart `{kind = "tileOrder", op = "reorderTiles", swaps = {{a, b}, …}, runOpen}`. Der erste Schritt eines Markier-Vorgangs legt den Eintrag an, weitere Schritte hängen an; Aufheben der Markierung, Cursor-Bewegung ohne Markierung oder Verlassen schließt ihn. Anwenden = Tausche in umgekehrter Reihenfolge.
- **Warum keine Umnummerierung älterer Einträge**: Der Verlauf ist LIFO, und ein `tileOrder`-Eintrag ist immer anwendbar. Ältere Einträge (Content-/Löschen-Snapshots mit internen Indizes) können erst angewendet werden, nachdem der neuere Umordnungs-Eintrag zurückgenommen wurde — dann gelten ihre Indizes wieder. Verdrängung (Ringpuffer 3) entfernt immer den ältesten zuerst. Zusätzlich sichert `resolvePrevIndex` per Bildvergleich ab.
- **Alternatives considered**: Ältere Einträge bei jedem Tausch umnummerieren (wie `remapFrames`) — wäre hier falsch, weil das Undo des Tauschs die Nummern wieder zurückdreht. Frame-Umordnung ist nicht undo-fähig, deshalb braucht sie `remapFrames`; Tile-Umordnung ist undo-fähig und braucht es nicht.

## R7 — Nummern in der Pause-Ansicht

- **Decision**: 6 × 5 Raster (30 Tiles) in Originalgröße (16 px) in 32 × 38-px-Zellen, Nummer zentriert darunter in der Systemschrift; „Tiles: N“ und „Frames: M“ in einer Fußzeile.
- **Rationale**: Die Systemschrift ist für 13-px-Kacheln (bisher 12 × 10 = 120) zu groß; eine eigene Mini-Schrift wäre Eigenbau ohne SDK-Asset (Constitution I) und auf dem Gerät kaum lesbar. Die vollständige Liste zeigt die Tilemap-Ansicht.
- **Alternatives considered**: 3×5-Pixel-Ziffern selbst zeichnen (abgelehnt, s. o.); skalierte Schrift via `drawScaled` (unleserlich bei 1 Bit).

## R8 — Pause und Beenden in Frame-Verwaltung/Tilemap

- **Decision**: `main.lua` behandelt FrameManagementView und TilemapView beim Pause-Bild und beim Terminate-Save wie die Editier-Räume.
- **Rationale**: Umordnen ist Arbeit am Bild; Beenden in der Tilemap-Ansicht darf sie nicht verwerfen (vorher ging das auch bei Frame-Änderungen verloren).

## R9 — Performance

- Tausch: 12 × 3 × 375 + 12 × 375 ≈ 18 000 Vergleiche → wenige Millisekunden auf dem Gerät. „Nur hier verwendet“-Prüfung bricht beim zweiten Treffer ab; schlimmster Fall ein Vollscan je Zoom-Commit-Zelle (≤ 9 je Commit). Gridview zeichnet nur sichtbare Zellen.
