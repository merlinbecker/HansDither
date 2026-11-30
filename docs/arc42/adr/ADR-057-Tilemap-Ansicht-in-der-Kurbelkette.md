# ADR-057: Tilemap-Ansicht als dritte Stufe der B+Kurbel-Kette

## Status
✅ **Umgesetzt** (Spec 013) — `Source/TilemapView.lua`,
`Source/FrameManagementView.lua`, `Source/main.lua`.

## Kontext
Der Nutzer wünscht „zusätzlich zur Frame-Anordnen-Sicht eine
Tilemap-Anordnen-Sicht“ mit derselben Bedienung. Die Frame-Verwaltung
(ADR-048) wird mit B + Kurbel rückwärts aus der Tile View betreten und mit
B + Kurbel vorwärts verlassen; ihre Kurbel-rückwärts-Richtung war frei.

## Entscheidung
- Frame-Verwaltung + **B + Kurbel rückwärts** (armiert nach B-Release, wie
  ADR-048) → neuer Room `TilemapView`; dort **B + Kurbel vorwärts**
  (armiert) → zurück. Der Kurbel-Akkumulator der Frame-Verwaltung wird
  vorzeichenbehaftet.
- `TilemapView` nutzt `playdate.ui.gridview` (8 Spalten, Zellen 50 × 54),
  Tiles per `image:drawScaled(…, 2)`, Nummer in der Systemschrift.
- Bedienung wie die Frame-Verwaltung: D-Pad Cursor, A markieren/aufheben,
  D-Pad bei Markierung verschiebt (±1 / ±8 als Nachbar-Schritte), dazu
  Kurbel ohne B je 30° ±1 (beide Kurbel-Zähler jeden Frame gelesen, ADR-047).
- Systemmenü in der Tilemap-Ansicht leer (die Einträge der Frame-Verwaltung
  dürfen dort nicht wirken).
- `main.lua`: Pause-Bild und Speichern beim Beenden auch in
  Frame-Verwaltung und Tilemap-Ansicht.
- Pause-Bild: 6 × 5 Tiles in Originalgröße mit Nummer statt 12 × 10
  verkleinert (Systemschrift braucht Platz; eigene Mini-Schrift wäre
  Eigenbau ohne SDK-Asset, Constitution I).

## Begründung
Gleiche Metapher wie die Zoomkette (rückwärts = Überblick), keine neue Geste,
kein Menü-Slot; Bedienlogik und SDK-Widget aus der Frame-Verwaltung
wiederverwendet (Constitution IV).

## Konsequenzen
- Die Tilemap-Ansicht nimmt wie die Frame-Verwaltung keine Schüttelgeste an;
  das Umordnen wird in Tile/Zoom/Pixel View per Schütteln zurückgenommen.
- Das Pause-Bild zeigt höchstens 30 Tiles; alle zeigt die Tilemap-Ansicht.
