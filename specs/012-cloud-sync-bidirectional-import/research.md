# Research: Spec 012 — Cloud-Sync in beide Richtungen und Bild-Import

**Date**: 2026-11-29

## R1: SDK-Grundlagen für den Download (verifiziert gegen `inside_playdate/`)

- **HTTP**: `playdate.network.http.new(server, [port], [usessl], [reason])` öffnet keinen Socket, fragt aber ggf. per `coroutine.yield()` nach Erlaubnis → nur aus einer von `playdate.update()` getriebenen Coroutine (`Inside Playdate.md`, Abschnitt „HTTP“). `http:get(path, [headers])` existiert („Opens the connection … sends the given request … headers … table of key/value pairs“), Rückgabe `true` bzw. `false, err`. Antwort callback-getrieben: `setHeadersReadCallback`, `setRequestCallback` + `getBytesAvailable` + `read(len)` (max. 64 KB je Aufruf), `setRequestCompleteCallback`, `setConnectionClosedCallback`, `getResponseStatus`, `getError`. Damit ist `SyncService.httpAndWait(…, "GET")` (bereits für die Netzwerk-Sonde R19 aus Spec 004 im Einsatz) ohne neue SDK-Fläche nutzbar; nur der Header-Parameter (Session-Token) kommt hinzu.
- **Datei schreiben**: `playdate.file.open(path, playdate.file.kFileWrite)` + `file:write(string)` + `file:close()` (`7.18 Files.md`). Lua-Strings sind 8-Bit-sauber → Binärdaten (PDI) gehen unverändert durch.
- **PDI lesen**: `playdate.datastore.readImage(path)` „kann nur kompilierte PDI-Dateien laden (Standardausgabe von `writeImage()`)“ (`7.18 Files.md`). Der Pfad wird wörtlich verwendet, `writeImage` hängt keine Endung an (Spec 004 R22) → das Gerät liest `saves/<id>/sheet`. Wir schreiben genau diese Datei mit genau dem Byte-Format, das `writeImage` erzeugt (R3). `gfx.image.new(path)` wird bewusst NICHT genutzt (sucht im Spielpaket, nicht im Data-Verzeichnis).
- **JSON**: globales `json.decode` (Spec 004 R21) zum Prüfen der Liste und der `frames.json`; geschrieben wird `frames` über `playdate.datastore.write(table, path)` — so landet bei einer Kopie der neue Name im Projekt und das Gerät schreibt die Datei in seinem eigenen JSON-Dialekt.
- **Kein neues SDK-Feature** außer `http:get` mit Header-Tabelle, `file.kFileWrite`/`file:write` und `gfx.drawArc`/`gfx.fillTriangle` für die Gesten-Anzeige (beides in `7.20.6 Drawing.md`).

## R2: Vorzeichenbehafteter Kurbel-Akkumulator

- **Decision**: Ein Akkumulator `crankAccumDegrees ∈ [−720, +720]` in `SelectionRoom`. `getCrankChange()` wird wie bisher jeden Frame gelesen (Drain, CR-01). Positiv nur bei selektiertem Bild (sonst auf ≤ 0 geklemmt). Auslösen bei ±720°, danach 0. Anzeige ab |acc| ≥ 15°, damit Wackeln keinen Ring aufblitzen lässt.
- **Rationale**: Spiegelbildlich zur bestehenden Upload-Geste (Spec 004 R2: Gegendrehen baut Fortschritt ab). Ein Richtungswechsel muss erst durch 0 → kein Auslösen durch Hin-und-her. Die reine Zuordnung Grad → `{direction, fraction}` liegt als `SyncService:gestureFromDegrees()` vor und ist headless testbar.
- **Alternatives**: Getrennte Akkumulatoren je Richtung (unnötig, Wackeln summiert sich in beiden), Systemmenü-Eintrag „download“ (Menü hat nur drei Slots, alle belegt — Spec 004 R1).

## R3: PDI-Format und Encoder

- **Quelle**: jaames/playdate-reverse-engineering, `formats/pdi.md` (abgerufen 2026-11-29). Little Endian. Header `"Playdate IMG"` (12 Byte) + `uint32 flags`; `flags & 0x80000000` → komprimiert. Bei Kompression folgt ein Bild-Header `uint32 decompressed_size, width, height, reserved(0)`, danach ein zlib-Strom. Inhalt: eine Zelle mit 8×`uint16` (`clip_width, clip_height, stride, clip_left, clip_right, clip_top, clip_bottom, flags`), `flags & 0x3` → Alpha-Ebene vorhanden. Farbbits MSB zuerst, `1` = weiß, `0` = schwarz; Alpha `1` = deckend. „The stride is always a multiple of 4, ensuring that the data can be accessed with 32-bit reads.“ Endbreite = `clip_left + clip_width + clip_right`.
- **Abgleich**: `backend/includes/pdi_parser.php` (Spec 005/009) liest genau dieses Format und hat die echten Geräte-Uploads (writeImage) seit Spec 004 korrekt gerendert — das bestätigt den komprimierten Pfad empirisch.
- **Decision**: `PdiEncoder::encode(rows, alphaRows = null, compress = true)` schreibt komprimiert (identisch zur Gerätausgabe), `clip_*` = 0, Stride = `ceil(width / 32) * 4` (Vielfaches von 4), Füllbits = 0, Alpha-Ebene nur bei Bedarf (`flags = 0x3`). Der unkomprimierte Pfad bleibt für Tests verfügbar, wird aber nicht ausgeliefert, weil nur der komprimierte Pfad durch echte Geräte-Dateien belegt ist.
- **Verifikation**: PHP-Round-Trip-Tests Encoder → `PdiParser` (Pixel identisch, Stride-Ausrichtung, Header-Bytes); Gerätetest im quickstart.md (Import → Download → Editor).

## R4: Ablösung von `Tools/Importer`

- **Befund**: `Tools/Importer` (HTML/JS) importiert ein PNG als *Pulp-Room* in eine Pulp-JSON: 200×120 → 25×15 Tiles à **8×8**, Schwellwert statt Dithering, Ausgabe Pulp-JSON. Seit v0.3 (Constitution II, AD-017) liest das Gerät kein Pulp mehr; das Tool erzeugt also nichts, was die App öffnen kann.
- **Decision**: Funktion **ins Backend** verlagern (Seite `/import`) und das Tool entfernen; README bleibt als Verweis.
- **Rationale**: (1) Ergebnis muss sowieso auf den Server, damit das Gerät es per Download holen kann; (2) eine Implementierung von Zerlegen/Dedup/PDI statt zweier (Browser + Server); (3) die Anmeldung (UID + PIN) existiert schon; (4) kein Pulp-Altformat mehr im Repo (Constitution II).
- **Alternatives**: Tool lokal umbauen, das `sheet.pdi` + `frames.json` als Download erzeugt — der Nutzer müsste die Dateien dann manuell per USB in den Data-Ordner kopieren; verworfen (umständlich, zweiter PDI-Encoder in JS).

## R5: Dithering im Browser, Zerlegen verbindlich auf dem Server

- **Decision**: Browser: Zuschnitt (Cropper.js), Skalierung auf 400×240 (Canvas, `imageSmoothingQuality = "high"`), Graustufen (Rec. 601), Helligkeit/Kontrast, Dithering (Floyd–Steinberg, Atkinson, Bayer 4×4/8×8, Schwelle) mit Live-Vorschau; gesendet wird das Ergebnis als PNG. Server: Validierung, harte 1-Bit-Quantisierung, Zerlegen, Dedup, PDI/JSON, Speicherung.
- **Rationale**: Live-Vorschau braucht lokale Rechenzeit (Regler, Verschieben → < 30 ms je Bild im Browser, ein Server-Roundtrip je Regelbewegung wäre träge und belastet Shared Hosting). Was der Nutzer sieht, wird gespeichert (WYSIWYG), weil das geditherte Bild selbst übertragen wird. Verbindlich bleibt der Server: er vertraut dem Browser nicht (jeder Nicht-Schwarzweiß-Pixel wird hart quantisiert), erzeugt das Speicherformat selbst und prüft alle Grenzen. Das Originalfoto verlässt den Browser nie (Datensparsamkeit, kleine Uploads ≈ 10–40 KB).
- **Alternatives**: Dithering serverseitig in PHP (doppelte Implementierung für die Vorschau oder träge Roundtrips); Rohbitmap statt PNG senden (spart GD-Dekodierung, aber keine MIME-Prüfung, unhandlich für curl-Tests).

## R6: Crop-Bibliothek

- **Decision**: **Cropper.js 1.6.2** (MIT, © Chen Fengyuan), `dist/cropper.min.js` + `dist/cropper.min.css` + `LICENSE` lokal unter `backend/assets/vendor/cropperjs-1.6.2/`. Integrität des npm-Tarballs geprüft: `sha512-nhymn9GdnV3CqiEHJVai54TULFAE3VshJTXSqSJKa8yXAKyBKDWdhHarnlIPrshJ0WMFTGuFvG02YjLXfPiuOA==` (identisch zum Registry-Eintrag).
- **Rationale**: Ausgereift, ohne Abhängigkeiten, Touch + Maus, `aspectRatio`, `getCroppedCanvas({width, height})`. Lokal statt CDN, weil die bestehende CSP `script-src 'self'` erzwingt (deploy.sh) und keine Drittanbieter-Requests nötig sind. Version 1.x statt 2.x: 2.x ist ein Web-Components-Neuschrieb mit anderer API; 1.6.2 ist die langjährig stabile Linie. `checkOrientation: false`, weil moderne Browser die EXIF-Orientierung beim `<img>` selbst anwenden (sonst Doppeldrehung).
- **Alternatives**: Croppie (unmaintained), eigenes Drag/Zoom (mehr Code, schlechtere Touch-Bedienung).

- **Erratum (Spec 019)**: Die Dateien wurden nur lokal abgelegt; die Root-`.gitignore`-Regel `vendor/` schloss `backend/assets/vendor/` aus, sodass sie nie eingecheckt und nie deployt wurden. Behoben in Spec 019 (gleiche Integrität, sha256 je Datei in `backend/assets/vendor/cropperjs-1.6.2/SOURCE.txt`).

## R7: Download-Endpunkte unter `/sync/` statt Wiederbelebung von `/download/pdi`

- **Decision**: Neue Maschinen-Endpunkte `GET /sync/images`, `/sync/sheet/{id}`, `/sync/frames/{id}` (nur `X-Session-Token`), eigener Front-Controller `public/sync.php`. `/download/pdi` bleibt 410.
- **Rationale**: Spec 009 hat den PDI-Download aus der *Nutzer*-Oberfläche entfernt (für Menschen nutzlos). Das Gerät braucht das PDI aber zwingend. Getrennter Namensraum = getrennter Zweck; die Web-Downloads und ihre Tests (B5) bleiben unberührt.

## R8: Hash statt Zeitstempel

- **Decision**: `hash = sha1(pdi_bytes . "\n" . json_bytes)`, bei jeder Listenanfrage aus den Dateien berechnet (≤ 12 Projekte à ≤ 300 KB). Kein DB-Feld, keine Migration.
- **Rationale**: Geräte- und Serveruhr sind nicht vergleichbar (R2 der Spec-Clarifications); Hash ist exakt und zustandslos.

## R9: Backend-Lücke `frames.json` v1.1 (Fund bei der Analyse)

- **Befund**: `Validation::validateFramesJsonSchema` verlangt je Frame ein flaches 375er-Array, `Renderer::composeFrame` ebenso. Seit Spec 010 schreibt das Gerät aber v1.1 (`{frameIndex, duration, layers:[{positions…}]}`) → Uploads vom Gerät scheitern mit 400 („frames[0] hat 3 statt 375 Werte“), Rendering liefert falsche Bilder.
- **Decision**: Validierung und Rendering verstehen v1.0 und v1.1. Rendering komponiert die sichtbaren Ebenen von unten nach oben; transparente Pixel (PDI-Alpha) und Position 0 lassen die untere Ebene durchscheinen; Ebene 1 ist auf Weiß hinterlegt. Die Komposition liegt in der reinen Klasse `FrameComposer` (ohne DB testbar).
