# Feature Specification: Import-Ausschnitt einpassen, füllen, zurücksetzen

**Feature Branch**: `020-import-einpassen` (von `main` = 67a53f4)

**Created**: 2026-11-29

**Status**: Implemented (Deploy und Browser-Prüfung durch den Nutzer ausstehend, siehe quickstart.md)

**Input**: Wunsch des Nutzers nach dem Deploy von Spec 019: Auf `/import` kann man höchstens so weit herauszoomen, bis die Bildbreite den 5:3-Rahmen füllt; ein Hochformatfoto passt in der Höhe nie hinein. Gewünscht: (1) weiter herauszoomen, mindestens bis das ganze Bild im Rahmen liegt, und etwas darüber hinaus; (2) Knöpfe „Einpassen“ (ganzes Bild sichtbar), „Füllen“ (Rahmen voll) und „Zurücksetzen“; (3) leere Fläche neben dem Bild wählbar weiß oder schwarz füllen (Standard weiß), ohne Ränder durch das Dithering. Vorschau und gespeichertes Ergebnis müssen übereinstimmen.

## Befund (Stand main 67a53f4)

1. **Zoom-Grenze**: `import.js` startet Cropper.js mit `viewMode: 1` und `autoCropArea: 1`. In `viewMode 1` muss der Zuschnittrahmen im Bild liegen; der Rahmen kann also nie größer als das Bild werden. Bei einem Hochformatbild ist die Bildbreite die Grenze.
2. **Weg zum Server**: Es gehen **keine Crop-Koordinaten** an den Server. Der Browser rendert den Ausschnitt (`getCroppedCanvas`, 400×240), dithert ihn (`dither.js`) und schickt **die Vorschau selbst** als 1-Bit-PNG an `POST /import`. Der Server (`includes/image_import.php`) quantisiert nur noch hart (Luminanz < 128 → schwarz) und zerlegt in Tiles. Dithering findet auf dem Server nicht statt.
3. **Folge für die Parität**: Was in der Vorschau steht, ist bitgenau das, was gespeichert wird, solange die PNG-Kodierung verlustfrei ist (ist sie) und der Server dieselben Pixel liest. Füllfarbe und Lage des Bildes im Rahmen müssen daher nur an **einer** Stelle (Browser) berechnet werden; der Server muss sie nicht kennen.
4. **Ränder**: Eine reine Füllfläche (255 oder 0) bleibt beim Dithern ohne Regler unverändert. Sobald Helligkeit/Kontrast verstellt sind oder „invertieren“ an ist, wird sie grau bzw. umgekehrt und erhält ein Muster; die Kante zum Bild zeigt halb bedeckte Mischpixel.

## Clarifications

### Session 2026-11-29 (autonom getroffene Annahmen)

- Q: Wie wird der Ausschnitt größer als das Bild? → A: Cropper.js `viewMode: 0` (keine Begrenzung von Rahmen und Bild), Rahmen fest (nicht verschieb- oder skalierbar, `cropBoxMovable/Resizable: false`), mittig mit 90 % der Arbeitsfläche; der Nutzer verschiebt und zoomt das Bild dahinter. Die untere Zoom-Grenze setzt der Handler des Events `zoom`: kleiner als die Hälfte der Einpassen-Größe wird das Bild nicht (Konstante `MIN_ZOOM_FACTOR = 0.5`); ein Wheel-Schritt über die Grenze hinaus landet genau auf der Grenze. Nach oben bleibt der Zoom wie bisher frei.
- Q: Startansicht und „Zurücksetzen“? → A: Start wie bisher „Füllen“ (Rahmen voll, Bild mittig). „Zurücksetzen“ stellt die Startansicht und die Füllfarbe Weiß wieder her; Dithering-Regler bleiben unverändert (eigene Regler, eigener Zustand).
- Q: Wo und wie wird gefüllt? → A: Im Browser. Der Ausschnitt wird selbst auf ein 400×240-Canvas gezeichnet (erst Füllfarbe, dann das Bild an der aus `getData()` berechneten Stelle), nicht mehr mit `getCroppedCanvas`. Nach dem Dithern werden alle Pixel, deren Mitte nicht im Bild liegt, hart auf die Füllfarbe gesetzt (Weiß = 1, Schwarz = 0). So bleibt die Fläche unabhängig von Verfahren, Helligkeit, Kontrast und Invertieren rein; „invertieren“ wirkt nur auf das Bild.
- Q: Was bedeutet „Weiß/Schwarz“ bei „invertieren“? → A: Die Farbe im **Ergebnis** (auf dem Playdate), nicht vor der Invertierung.
- Q: Füllfarbe an den Server? → A: Nein. Der Server erhält wie bisher das fertige 1-Bit-PNG; Crop-Koordinaten und Füllfarbe haben dort keine Wirkung. Ein Parameter ohne Wirkung würde eine Prüfung vortäuschen, die nicht stattfindet. Die Füllfarbe ist im Browser ein validierter Wert (`HansDither.normalizeFill`: nur `white`/`black`, sonst `white`). Die Zuschnitt-Geometrie (`HansDither.placement`) behandelt negative x/y und Breiten größer als das Bild; sie ist rein rechnerisch und unter node getestet.
- Q: Parität testen? → A: `dither_test.js --parity` gibt für feste Fälle (Hochformat eingepasst, Querformat mit Rand oben/unten, weiß/schwarz, mehrere Verfahren, verstellte Regler) die 1-Bit-Zeilen und die Tile-Zahl als JSON aus. `run_tests.php` ruft das mit node auf, schreibt jede Vorschau so als PNG wie der Browser (Schwarz/Weiß, deckend), dekodiert sie mit `ImageImport::decodeToRows` und vergleicht Zeilen und `tileCount` von `buildProject`. In der CI (`CI=true`) ist fehlendes node ein Fehler, lokal ein Hinweis.
- Q: Neue Abhängigkeiten, CSP? → A: Keine. CSP bleibt `'self'`; keine neue Asset-Datei.
- Q: buildNumber? → A: Unverändert (reine Backend/Web-Änderung).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Ganzes Hochformatfoto übernehmen (Priority: P1)

Als Nutzer wähle ich ein Hochformatfoto, tippe „Einpassen“ und sehe das ganze Bild im 5:3-Rahmen, links und rechts weiße Fläche. Das gespeicherte Projekt sieht genauso aus wie die Vorschau.

**Independent Test**: Hochformatbild laden, „Einpassen“; die Vorschau zeigt das ganze Bild mit reinen weißen Seitenflächen; nach dem Speichern zeigt `/images` dasselbe Bild.

**Acceptance Scenarios**:

1. **Given** ein Hochformatbild ist geladen, **When** ich „Einpassen“ tippe, **Then** liegt das ganze Bild mittig im Rahmen und die Flächen daneben sind rein weiß.
2. **Given** „Einpassen“ ist aktiv, **When** ich weiter herauszoome, **Then** wird das Bild noch kleiner, aber nie kleiner als die Hälfte der Einpassen-Größe.
3. **Given** ein beliebiger Ausschnitt, **When** ich „Füllen“ tippe, **Then** füllt das Bild den Rahmen vollständig und mittig.
4. **Given** ich habe gezoomt, verschoben und Schwarz gewählt, **When** ich „Zurücksetzen“ tippe, **Then** gilt wieder die Startansicht (Füllen) mit Weiß.

### User Story 2 - Schwarze Fläche ohne Ränder (Priority: P1)

Als Nutzer wähle ich „Schwarz“ als Füllfarbe; die leere Fläche ist im Ergebnis rein schwarz, auch wenn ich Helligkeit, Kontrast oder „invertieren“ verstelle oder ein anderes Verfahren wähle.

**Acceptance Scenarios**:

1. **Given** Füllfarbe Schwarz und Helligkeit +60, **When** ich Floyd–Steinberg wähle, **Then** ist jede Pixelreihe der Füllfläche schwarz, ohne Muster an der Kante.
2. **Given** Füllfarbe Weiß und „invertieren“, **Then** bleibt die Fläche weiß, das Bild ist invertiert.

### User Story 3 - Vorschau und Server stimmen überein (Priority: P1)

**Acceptance Scenarios**:

1. **Given** eine Vorschau mit Füllfläche, **When** sie gespeichert wird, **Then** liest der Server bitgenau dieselben Pixel und zählt dieselben eindeutigen Tiles wie die Vorschau (in der CI geprüft).

### Edge Cases

- Ausschnitt ganz außerhalb des Bildes (Bild herausgeschoben): Vorschau ist vollständig Füllfarbe.
- Bild exakt 5:3: Einpassen und Füllen ergeben denselben Ausschnitt.
- Sehr breites Panorama: Einpassen lässt oben/unten Fläche.
- Ungültiger Füllfarben-Wert (manipuliertes Formular): wird als Weiß behandelt.
- Fenstergröße ändert sich: Cropper baut neu auf und behält den Ausschnitt (`responsive`, `restore`).

## Requirements *(mandatory)*

- **FR-001**: Der Zuschnittrahmen (5:3) darf größer als das Bild sein; der Nutzer kann herauszoomen, bis das Bild auf die Hälfte der Einpassen-Größe geschrumpft ist, nicht weiter.
- **FR-002**: Knöpfe „Einpassen“ (contain, mittig), „Füllen“ (cover, mittig) und „Zurücksetzen“ (Startansicht = Füllen, Füllfarbe Weiß).
- **FR-003**: Füllfarbe wählbar Weiß/Schwarz, Standard Weiß; nur diese zwei Werte gelten, andere werden als Weiß behandelt.
- **FR-004**: Pixel außerhalb des Bildes sind im 1-Bit-Ergebnis rein in der Füllfarbe, unabhängig von Verfahren, Helligkeit, Kontrast und „invertieren“.
- **FR-005**: Das gespeicherte Projekt entspricht bitgenau der Vorschau; ein CI-Test prüft das für Fälle mit Ausschnitt außerhalb des Bildes (negative x/y, Breite größer als Bild), weiß und schwarz.
- **FR-006**: Keine neue Abhängigkeit, kein CDN, keine neue Asset-Datei; CSP unverändert; der Asset-Test aus Spec 019 bleibt grün.
- **FR-007**: Doku: STEUERUNG (Import-Abschnitt), `backend/TESTING.md`, arc42 (Kap. 8/9/11 soweit betroffen), ADR-066, quickstart mit Browser-Prüfschritten.

### Key Entities

- **Ausschnitt** (`getData()` von Cropper): x, y, Breite, Höhe in Bildpixeln; darf negativ bzw. größer als das Bild sein.
- **Platzierung**: Lage des Bildes im 400×240-Ergebnis (dx, dy, dw, dh) und der Pixelbereich, der als Bild gilt (x0..x1, y0..y1); alles andere ist Füllfläche.
- **Füllfarbe**: `white` | `black`.

## Success Criteria *(mandatory)*

- **SC-001**: Ein Hochformatfoto lässt sich mit einem Tipp vollständig im Rahmen platzieren.
- **SC-002**: In 100 % der getesteten Fälle (alle 5 Verfahren, weiß/schwarz, verstellte Regler) ist die Füllfläche einfarbig.
- **SC-003**: In 100 % der Paritätsfälle stimmen Vorschau und vom Server gelesenes Bild pixelgleich überein, ebenso die Tile-Zahl.
- **SC-004**: CI und Playdate-Build auf dem Branch grün.

## Architektur-Governance (iSAQB-Preset)

| Checkpunkt | Bewertung |
|---|---|
| Architekturziele / Qualitätsziele | Betroffen: Benutzbarkeit des Imports, WYSIWYG-Treue (Vorschau = Ergebnis) bleibt erhalten. |
| Kontext / Schnittstellen | N/A: `POST /import` unverändert (gleiches PNG-Format, keine neuen Parameter). |
| Laufzeitsicht | Betroffen (nur Browser): eigene Zeichnung statt `getCroppedCanvas`, Füllmaske nach dem Dithern. |
| Verteilung | N/A: keine neue Datei, deploy.sh unverändert. |
| Sicherheit | N/A: keine neue Eingabe am Server, CSP unverändert, Füllfarbe nur im Browser (Whitelist). Secure-Architecture-Preset nicht nötig. |
| Technische Schulden / Risiken | R-39 (Drittbibliothek) unverändert; neues Restrisiko: Browser-Unterschiede beim Zeichnen (Glättung) betreffen nur Mischpixel im Bild, nicht die Füllfläche. |
| ADR | ADR-066 (Ausschnitt größer als Bild, Füllung im Browser, Parität per CI). |
| Evidenz | Repo führt Architektur unter `docs/arc42/` (nicht `docs/architecture/`): Kap. 8, 9, 11 und ADR-066. |

## Assumptions

- „Etwas darüber hinaus“ = bis 50 % der Einpassen-Größe; Konstante in `import.js`, leicht änderbar.
- Browser zeichnen ein `<img>` per `drawImage` mit angewandter EXIF-Ausrichtung (wie bisher `getCroppedCanvas`, `checkOrientation: false`).
- Der Ausschnitt wird ohne Drehung genutzt (Cropper `rotatable` bleibt unbenutzt).
- Die Arbeitsfläche erhält eine feste 5:3-Form (max. 60 % der Fensterhöhe), damit der Rahmen bei Panoramen nicht winzig wird.
