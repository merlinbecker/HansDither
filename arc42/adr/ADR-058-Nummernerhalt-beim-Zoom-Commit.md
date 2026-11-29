# ADR-058: Zoom-Commit behält die Nummer eines nur einmal verwendeten Tiles

## Status
✅ **Umgesetzt** (Spec 013) — `EditorRoom.placeImage`/`isSoleReference`,
`UndoHistory:referencesTile`.

## Kontext
Bisher legte jeder Commit aus dem Zoom (Spec 003, FR-012) für geänderten
Inhalt ein **neues** Tile am Ende an; das alte verwaiste und fiel beim
Speichern weg. Mit Tile-Nummern als Bedeutung (ADR-056) hätte jede
Korrektur eines Einzel-Tiles dessen Nummer geändert und alle späteren
Nummern verschoben.

## Entscheidung
Commit-Reihenfolge je Zelle:
1. Dedup wie bisher (Hash + Pixelvergleich) → vorhandenes Tile.
2. Sonst: Wird das bisherige Tile (Index > 2) im ganzen Bild **nur an dieser
   Zelle** verwendet — alle Ebenen aller Frames, Composite-Cache (ein
   Mischbild kann per Dedup zufällig auf den Index zeigen) und Snapshots
   gelöschter Frames im Undo-Verlauf —, bekommt es den neuen Inhalt unter
   seinem Index (`imagetable:setImage`, `hashIndex` nachgezogen).
3. Sonst: neues Tile am Ende.

Dasselbe gilt beim Rückgängigmachen einer Rotation (`resolvePrevIndex`).
Content-Snapshots brauchen keinen Schutz, weil `resolvePrevIndex` ohnehin
den Bildinhalt vergleicht.

## Begründung
Erhält „Nummer = Bedeutung“ beim Bearbeiten, ohne Dedup zu verletzen (nie
zwei gleiche Tiles) und ohne andere Verwendungen mitzuändern.

## Konsequenzen
- Die Pixel-Verschiebung (B + Pfeil im Zoom, Spec 010) legt weiterhin neue
  Tiles an (Inhalt wandert zwischen Zellen, keine eindeutige Zuordnung) — R-41.
- Prüfkosten: ein Scan über alle Ebenen je committeter Zelle (bricht beim
  zweiten Treffer ab); unkritisch beim Commit.
