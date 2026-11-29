# 3. Kontextabgrenzung

## 3.1 Fachlicher Kontext

Hans Dither ist primaer ein lokaler Pixel-Editor fuer Playdate. Externe
Interaktionen entstehen durch Benutzerbedienung, lokale Persistenz und —
optional — den Upload einzelner Bilder zu einem eigenen Web-Backend.

Die C4-Diagramme dieses Dokuments nutzen **C4-PlantUML** aus der
PlantUML-Standardbibliothek (`!include <C4/...>`). Ebenen-Uebersicht:
Ebene 1 (System-Kontext) hier in 3.1, Ebene 2 (Container) in 5.1.1,
Ebene 3 (Komponenten) in 5.2 — Client in zwei Sichten (Room-Ebene +
EditorRoom-Innenleben) — und im Backend-Abschnitt 5.4, Ebene 4 (Code,
Beispiel Undo-Subsystem) in 5.3.3.

### C4 Ebene 1 — System-Kontext

```plantuml
@startuml C4-1_SystemKontext
!include <C4/C4_Context>
LAYOUT_TOP_DOWN()
skinparam wrapWidth 170
skinparam maxMessageSize 170

Person(user, "Spieler / Kreative:r", "erstellt und animiert 1-Bit-Pixelart auf dem Playdate")

System(hd, "Hans Dither", "1-Bit-Pixel- & Tile-Editor auf dem Playdate; erstellt, animiert und speichert Bilder lokal")

System_Ext(pd, "Playdate OS + Datastore", "Runtime, Eingaben, Beschleunigungssensor, lokaler Datastore / Dateisystem")

System(be, "Hans Dither Sync-Backend", "Projekteigener PHP/MySQL-Dienst: Pairing, Bild-Upload, Web-Ansicht")

Person_Ext(viewer, "Betrachter:in im Web", "oeffnet die Ansichts-URL bzw. scannt den QR-Code")

Rel_D(user, hd, "bedient", "D-Pad, A/B, Crank, Schuetteln, Tastatur")
Rel_D(hd, pd, "rendert, liest Eingaben, speichert Bilder", "Playdate SDK, playdate.datastore")
Rel_D(hd, be, "laedt einzelne Bilder hoch", "HTTPS: /pair, /login, /upload")
Rel_D(viewer, be, "betrachtet hochgeladene Bilder", "HTTPS GET /?uid=")
@enduml
```

Details je Kommunikationspartner:

| Kommunikationspartner | Eingaben an das System | Ausgaben des Systems |
|---|---|---|
| Spieler / Kreative | D-Pad, A/B, Crank, Beschleunigungssensor (Schuettelgeste), Bildschirmtastatur | UI-Rueckmeldung, Tile-/Pixel-Rendering, Bauchbinden-Hinweise, Save/Load-Fortschritt |
| Playdate Datastore / Dateisystem | Pfade + serialisierte Objekte/Bilder | Persistente Bilder (`saves/<id>/`: `sheet.pdi`, `frames.json` v1.1, `preview.pdi`) und der Index `saves/index` |
| Hans Dither Sync-Backend (`www.hans-dither.de`) | Upload (Kurbel vorwaerts): HTTPS-POST `/pair`, `/login`, `/upload` (UID + lokal erzeugte PIN, Multipart mit PDI + `frames.json`); QR-Code verweist auf `/?uid=<UID>`. **Download (Kurbel rueckwaerts, Spec 012):** `GET /sync/images`, `/sync/sheet/{id}`, `/sync/frames/{id}` mit Session-Token | Upload: Bild-Datensatz im Backend + serverseitig gerenderte PNG/GIF-Artefakte. Download: natives Projekt (`sheet` + `frames.json`) im Data-Verzeichnis des Geraets |
| Web-Nutzer im Browser (Spec 012) | Foto, Ausschnitt (5:3), Dithering-Verfahren auf der Seite `/import` (Anmeldung per UID + PIN) | Neues Projekt zur UID (eindeutige 16x16-Tiles, PDI + `frames.json`), per Kurbel rueckwaerts aufs Geraet ladbar. Loest das alte Pulp-Tool `Tools/Importer/` ab (ADR-052) |

Auth-Details des Backends (PIN-Hashing, Rate-Limiting, Dateivalidierung)
sind in Kap. 8.10 und den ADRs 025/026/027/033 beschrieben und werden hier
nicht wiederholt.

## 3.2 Technischer Kontext

| Kontextsystem | Schnittstelle/Technik | Zweck |
|---|---|---|
| Playdate Runtime | Lua + Playdate SDK CoreLibs (graphics, ui, timer, keyboard, object, qrcode) | Rendering, Input, Navigation, Menues |
| Beschleunigungssensor | `playdate.startAccelerometer` / `readAccelerometer` | Rohdaten fuer die eigene Schuettel-Erkennung (`ShakeDetector`, kein SDK-Shake-Ereignis, AD-044) |
| Dateisystem / Datastore | `playdate.file` + `playdate.datastore` (`write`/`read`, `writeImage`/`readImage`) | Lesen/Schreiben von Bildern und Vorschaubildern; Endungen vergibt das SDK |
| Netzwerk (nur beim Sync) | `playdate.network.http` (Playdate OS 2.7+), Port 443, TLS; `post` fuer Pairing/Login/Upload, `get` mit `X-Session-Token`-Header fuer den Download (Spec 012) | Sync in beide Richtungen mit dem Backend |
| Assets im Bundle | `images/*` (Launcher, Basistiles) | Startgrafik und Basis-Tiles 1..3 |
| Browser (Import-Seite, Spec 012) | HTML/JS vom Backend (`/import`, Cropper.js 1.6.2 lokal, `dither.js`), `multipart/form-data` an `POST /import` | Zuschnitt + Dithering im Browser, Zerlegen/Speichern auf dem Server |

Anzeige und Daten fallen zusammen: Runtime **und** Persistenz arbeiten nativ
auf 400x240 mit 16x16-Tiles (25x15-Raster). Der fruehere duale
Pulp-Arbeitsraum (200x120 / 8x8) und das Anzeige-Scaling sind mit AD-016
entfallen.

## 3.3 Mapping fachlich -> technisch

| Fachlicher Vorgang | Technische Umsetzung |
|---|---|
| Bild auswaehlen / neu / kopieren / loeschen | `SelectionRoom` (3x3-Kreisraster, `playdate.ui.gridview`, endloses Scrollen) + `ImageStore` + Index `saves/index` |
| Zeichnen im Tile-Canvas | `EditorRoom`: `playdate.graphics.tilemap` (25x15), Cursor-Overlay, Pipette, Tile-Picker; schreibt nur die aktive Ebene |
| Ebene / Frame wechseln | `EditorRoom`: B halten + D-Pad (AD-042); Frames als Kopie-Semantik, max. 12 |
| Frames anordnen / loeschen | `FrameManagementView` (B halten + Kurbel rueckwaerts) |
| Zwischenzoom fuer 3x3-Tilekontext | `ZoomRoom`: 24x24-Zellraster, Slot-Mapping, Batch-Commit an `EditorRoom:applyTileEdits` |
| Pixelgenaue Bearbeitung + 90°-Rotation | `PixelRoom`: 16x16-`gridview`, 3-Zustands-Malen (Tinte/weiss/transparent), Kurbel-Rotation |
| Riskante Operation zuruecknehmen | Schuettelgeste -> `ShakeDetector` -> `UndoPrompt` -> `EditorRoom:undoLast` (Spec 011) |
| Speichern | `EditorRoom` „save + exit" -> `ImageStoreCodec.newSaveOperation` (Coroutine): dedup. `sheet.pdi` + `frames.json` v1.1 + `preview.pdi`, dann `saves/index` |
| Laden | `ImageStoreCodec.newLoadOperation` (Coroutine): Sheet-Slicing + `hashIndex`-Aufbau; v1.0/v1.1 strukturbasiert erkannt, jeder Frame auf 3 Ebenen aufgefuellt |
| Bild ins Web hochladen | `SelectionRoom` (Kurbel vorwaerts, +720°) -> `SyncService`: `playdate.network.http` an `www.hans-dither.de` (`/pair` -> `/login` -> Multipart `/upload`), danach QR+PIN-Ergebnisscreen; Hash der Antwort als Sync-Record |
| Bilder aus dem Web holen (Spec 012) | `SelectionRoom` (Kurbel rueckwaerts, -720°) -> `SyncService`: Login -> `GET /sync/images` -> Liste NEW/UPDATED -> `GET /sync/sheet|frames/{id}` -> Staging + Lader-Pruefung -> `saves/<id>/` (Kopie bei ungesicherten Aenderungen) -> Vorschau -> Index |
| Eigenes Foto importieren (Spec 012) | Browser `/import` (Cropper.js, `dither.js`) -> `POST /import` -> `ImageImport` + `TileSlicer` + `PdiEncoder` -> `UploadHandler::persistImport` |
