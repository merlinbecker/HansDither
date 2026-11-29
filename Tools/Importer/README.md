# Hans Dither Importer — abgelöst (Spec 012)

Dieses Verzeichnis enthielt bis v0.3 ein Browser-Tool, das ein PNG als
**Pulp-Room** in eine Pulp-JSON importierte (200×120, 8×8-Tiles, einfacher
Schwellwert). Seit v0.3 speichert Hans Dither nicht mehr im Pulp-Format,
sondern nativ (PDI-Tilemap mit 16×16-Tiles + `frames.json`, Constitution II);
das Tool erzeugte also nichts mehr, was die App öffnen kann.

**Nachfolger:** die Seite **„Bild importieren“** im Backend
(`https://www.hans-dither.de` → anmelden → „+ Bild importieren“,
Code unter `backend/public/import.php`, `backend/assets/js/import.js`,
`backend/assets/js/dither.js`, `backend/includes/image_import.php`):

1. Foto wählen, Ausschnitt im Seitenverhältnis 5:3 verschieben/zoomen
   (Cropper.js 1.6.2, MIT).
2. Dithering-Verfahren wählen (Floyd–Steinberg, Atkinson, Bayer 4×4/8×8,
   Schwelle), Helligkeit/Kontrast, Live-Vorschau in 400×240 und 1 Bit,
   Anzeige der eindeutigen Tiles.
3. Speichern: Der Server zerlegt das Bild verbindlich in eindeutige
   16×16-Tiles (Tile 1 weiß, 2 schwarz), schreibt `sheet.pdi` + `frames.json`
   und legt das Projekt zur UID an.
4. Auf dem Playdate im Auswahlscreen die Kurbel **rückwärts** (gegen den
   Uhrzeigersinn) zwei Umdrehungen drehen, Bild wählen, **A** — fertig zum
   Verfeinern im Editor.

Begründung der Ablösung: `specs/012-cloud-sync-bidirectional-import/research.md`
(R4/R5) und arc42 ADR-052. Den alten Code findest du in der Git-Historie
(Commit vor Spec 012).
