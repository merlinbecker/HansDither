# Data Model: Spec 013

Kein neues Persistenzformat. `sheet.pdi` und `frames.json` v1.1 (Spec 001/010) bleiben byte-kompatibel; die Tile-Reihenfolge steckt bereits in der Sheet-Reihenfolge und den Indizes.

## 1. Kanonische Tile-Reihe (abgeleitet, nicht gespeichert)

```
canonicalList(imageData) = sort( {1, 2} ∪ { p | p ∈ layer.positions, layer ∈ entry.layers,
                                             entry ∈ imageData.frameLayers, 1 ≤ p ≤ #imagetable } )
numberMap(list)[rawIndex] = Rang (1-basiert)
```

- `0` („absent“, obere Ebenen) zählt nicht.
- Mischbilder des Composite-Caches (`imageData.frames`) zählen nicht.
- Invariante: `numberMap` nach dem Speichern = Identität (Index = Nummer).

## 2. Umordnungs-Schritt `swapRaw(imageData, a, b)`

| Ziel | Wirkung |
|---|---|
| `imagetable` | Bild an `a` ↔ Bild an `b` (`setImage`) |
| `frameLayers[*].layers[*].positions[*]` | jeder Wert `a` → `b`, `b` → `a` |
| `frames[*][*]` (Composite-Cache) | dito |
| `hashIndex[h]` | Werte `a` ↔ `b` |
| EditorRoom `activeTile` | `a` ↔ `b` (über `EditorRoom:swapTiles`) |

Vorbedingung: `a, b > 2`, `a ≠ b`, beide ≤ `#imagetable`. Nachbedingung: Bild jeder Zelle unverändert.

## 3. Undo-Eintrag (Erweiterung Spec 011, data-model §2)

```
{ kind = "tileOrder", op = "reorderTiles", swaps = { {a1, b1}, {a2, b2}, … }, runOpen = bool }
```

- Anlage beim ersten Schritt eines Markier-Vorgangs (`EditorRoom:swapTiles`), weitere Schritte hängen an, solange `runOpen`.
- Schließen: `EditorRoom:endTileReorderRun()` (Markierung aufgehoben, Cursor ohne Markierung bewegt, Ansicht verlassen).
- `peekValid`: immer anwendbar. `remapFrames`: unberührt (keine Frame-Indizes).
- Anwenden: `for i = #swaps, 1, -1 do swapRaw(swaps[i]) end`.
- Label: „Undo Tile-Umordnung?“.

## 4. Nummernerhalt beim Commit (EditorRoom-intern)

```
placeImage(frameIdx, layerArrayIdx, cellIdx, img):
  existing = hashIndex[hash(img)]; if existing and gleich(img) -> existing
  old = layer.positions[cellIdx]
  if old > 2 and isSoleReference(old, frameIdx, layerArrayIdx, cellIdx):
      hashIndex[hash(alt)] = nil (falls == old); imagetable:setImage(old, img); hashIndex[hash(img)] = old
      -> old
  -> registerTile(img)   (anhängen)
```

`isSoleReference`: genau ein Treffer in allen Ebenen aller Frames (an der Zielzelle), kein Treffer im Composite-Cache außer an der Zielzelle des Ziel-Frames, kein Treffer in `deleteFrame`-Snapshots des Undo-Verlaufs.

## 5. TilemapView-Zustand (Sitzung)

| Feld | Bedeutung |
|---|---|
| `imageData` | geteiltes Objekt des EditorRoom |
| `list` | kanonische Reihe beim Betreten (Menge ändert sich durch Umordnen nicht) |
| `cursor` | Rang 1..#list |
| `marked` | Rang oder nil (nie 1/2) |
| `bReleasedSinceEnter`, `crankTicksAccu`, `crankDegAccu` | Kurbel-Arming / -Schritte |
| `hint`, `hintUntilMs` | kurze Statuszeile („Tile 1 + 2 are fixed“) |
