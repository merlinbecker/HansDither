# ADR-056: Tile-Nummer = Rang in der kanonischen Reihe, Umordnen per Index-Tausch

## Status
✅ **Umgesetzt** (Spec 013) — `Source/TileOrder.lua`, `Source/EditorRoom.lua`.

## Kontext
Tiles sollen eine stabile, sichtbare Nummer tragen, weil die Nummer später
die Bedeutung eines Tiles ist (Tilemap mit festen Nummern). Die Imagetable
wächst während einer Sitzung nur (neue Tiles, Mischbilder des
Composite-Cache, verwaiste Alt-Tiles); erst `pruneUnusedTilesLayered` beim
Speichern macht die Indizes lückenlos. Spec 012 hatte die Reihenfolge
ausdrücklich als bedeutungslos offen gelassen.

## Entscheidung
- **Nummer** = Rang in `{1, 2} ∪ {in frameLayers verwendete Indizes}`,
  aufsteigend nach internem Index (`TileOrder.canonicalList`/`numberMap`).
  Das ist exakt der Index nach dem nächsten Speichern. Tilemap-Ansicht,
  Pause-Bild, Tile-Picker und Pipette zeigen diese Nummer.
- **Umordnen** = vollständiger Tausch zweier interner Indizes
  (`TileOrder.swapRaw`): Bilder in der Imagetable, alle Ebenen-Positionen
  aller Frames, Composite-Cache, `hashIndex`, Pipetten-Auswahl. Verschieben
  über mehrere Plätze = Folge von Nachbar-Tauschen (Einfüge-Semantik).
- Tile 1 (weiß) und 2 (schwarz) sind fest.
- **Kein neues Format**: Die Reihenfolge steckt in `sheet.pdi` und den
  Indizes von `frames.json`; die Bereinigung beim Speichern sortiert nach
  internem Index und erhält damit die Reihenfolge. Neue Tiles kommen hinten.
- Umordnen ändert den Inhalts-Hash des Syncs (Spec 012) — gewollt.
- Undo: ein Markier-Vorgang = ein Eintrag `tileOrder` mit der Liste der
  Tausche; ältere Einträge werden nicht umnummeriert (LIFO: sie kommen erst
  dran, wenn der Tausch zurückgenommen ist).

## Begründung
Ein Tausch ist eine Bijektion auf den Verweisen — das Bild bleibt pixelgleich,
ohne dass irgendein Leser (Loader, Backend-Renderer) etwas Neues lernen muss
(Constitution II). Interne Indizes direkt anzuzeigen hätte Nummern geliefert,
die beim Speichern springen; die Imagetable laufend zu kompaktieren wäre
invasiv (Undo-Snapshots, Zoom-Kontexte).

## Konsequenzen
- Picker-Labels zeigen nicht mehr den internen Index (bestehende Tests
  angepasst).
- Ein in keinem Frame mehr verwendetes Tile fällt weiter weg; die Nummern
  dahinter rücken sofort sichtbar auf (R-40).
- Abgelöst: Spec-012-Annahme „Tile-Reihenfolge trägt keine Bedeutung“.
