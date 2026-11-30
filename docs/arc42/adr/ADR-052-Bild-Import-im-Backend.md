# ADR-052: Bild-Import im Backend — Dithering im Browser, Zerlegen verbindlich auf dem Server

## Status
✅ **Umgesetzt** (Spec 012) — `backend/public/import.php`,
`backend/includes/image_import.php`, `backend/includes/tile_slicer.php`,
`backend/assets/js/{dither,import}.js`, `backend/assets/vendor/cropperjs-1.6.2/`;
`Tools/Importer` entfernt (nur README).

## Kontext
`Tools/Importer` importierte ein PNG als Pulp-Room (8×8-Tiles, Schwellwert,
Pulp-JSON) — seit v0.3 (AD-017, Constitution II) für die App unbrauchbar.
Der Nutzer wünscht: Bild hochladen, Ausschnitt wählen/verschieben (mit einer
Bibliothek), in eindeutige Tiles zerlegen, als Projekt speichern und auf dem
Playdate weiterbearbeiten.

## Optionen

| Option | Vorteile | Nachteile |
|---|---|---|
| **A: Seite im Backend; Browser dithert, Server zerlegt** | Live-Vorschau ohne Roundtrips; WYSIWYG; eine verbindliche Implementierung von Dedup/PDI; Anmeldung existiert; Ergebnis liegt direkt dort, wo das Gerät es holt | Eine Drittbibliothek im Browser |
| B: Lokales Tool, das PDI + JSON zum Download erzeugt | Offline | Zweiter PDI-Encoder in JS; Nutzer müsste Dateien per USB kopieren |
| C: Alles serverseitig (auch Dithering) | Ein Ort | Vorschau träge (Roundtrip je Regler), doppelte Algorithmen für Vorschau |

## Entscheidung
**Option A.** Browser: Cropper.js 1.6.2 (MIT, lokal wegen CSP
`script-src 'self'`, Integrität geprüft) mit festem 5:3, Skalierung auf
400×240, Graustufen + Helligkeit/Kontrast, Floyd–Steinberg/Atkinson/Bayer
4×4/8×8/Schwelle, Live-Vorschau + Zähler eindeutiger Tiles; gesendet wird das
geditherte PNG. Server: Validierung (≤ 300 KB, Signatur, finfo, Maße vor dem
Dekodieren), harte 1-Bit-Quantisierung, `TileSlicer` (FNV-1a + Vergleich,
Tile 1/2 fix), `PdiEncoder`, `frames.json` v1.1, `persistImport` (Row-Lock,
Limit 12, Suffix `-2…`, nie überschreiben).

## Konsequenzen
- Das Originalfoto verlässt den Browser nicht.
- Tile-Reihenfolge = erstes Vorkommen, ohne weitere Bedeutung (Spec 013 darf umordnen).
- Dither-Kern und Server-Pipeline sind in der CI getestet (node/PHP).
