# Contract: TileOrder-Modul und EditorRoom-/FMV-Schnittstellen

## TO-01 `TileOrder.canonicalList(imageData) -> { rawIndex… }`
Aufsteigende Liste {1, 2} ∪ verwendete Indizes aus `frameLayers` (Werte ≠ 0, ≤ `#imagetable`). Fehlen `frameLayers`, wird der flache Cache `frames` gelesen.

## TO-02 `TileOrder.numberMap(list) -> { [rawIndex] = rang }`

## TO-03 `TileOrder.swapRaw(imageData, a, b)`
Tauscht vollständig (data-model.md §2). No-op bei `a == b` oder ungültigen Indizes. Gibt `true` zurück, wenn getauscht wurde.

## TO-04 `TileOrder.swapInValues(arr, a, b)`
Hilfsfunktion: tauscht `a`/`b` in einem Array in place (für Undo-Snapshots, Tests).

## ER-01 `EditorRoom:swapTiles(a, b)`
`TileOrder.swapRaw` + `activeTile` nachziehen + Picker-Cache invalidieren + Tilemap aktualisieren + Schritt im offenen Umordnungs-Run festhalten (legt ihn beim ersten Schritt an). Rückgabe wie TO-03.

## ER-02 `EditorRoom:endTileReorderRun()`
Schließt den offenen Run (weitere Schritte legen einen neuen Eintrag an).

## ER-03 `EditorRoom:tileNumber(rawIndex) -> rang`
Nummer nach FR-003 (für Tests und Ansichten).

## ER-04 Undo-Label `reorderTiles` → „Undo Tile-Umordnung?“

## ER-05 `EditorRoom:applyTileEdits(edits)` (geändert)
Nummernerhalt nach data-model.md §4 vor dem Anhängen.

## UH-01 `UndoHistory:referencesTile(idx) -> bool`
`true`, wenn ein `deleteFrame`-Eintrag (`frameLayersEntry` oder `framesEntry`) den Index enthält.

## FMV-01 `FrameManagementView:init(switchRoom, editorRoom, tilemapView)`
Drittes Argument optional; ohne es bleibt B + Kurbel rückwärts wirkungslos.

## TV-API `TilemapView:init(switchRoom, frameManagementView, editorRoom)`, `TilemapView:setImageData(imageData)`, `entered()`, `update()`, `inputHandler()`
