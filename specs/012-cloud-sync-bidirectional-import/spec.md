# Feature Specification: Cloud-Sync in beide Richtungen und Bild-Import im Backend

**Feature Branch**: `feature/0.4`

**Created**: 2026-11-29

**Status**: Implemented (Gerätetest durch den Nutzer ausstehend, siehe quickstart.md)

**Input**: Diktat des Nutzers (sinngemäß geglättet): „Cloud-Sync mit der Kurbel: einmal im Uhrzeigersinn ist hochladen, einmal gegen den Uhrzeigersinn ist runterladen. Das muss so dargestellt werden, dass der Nutzer es versteht. Im Ordner Tools gibt es eine HTML-Seite, mit der man eigene Bilder hochladen konnte, die dann mit Dithering angepasst wurden. Dieses Tool ist zu alt und muss angepasst werden. Schön wäre, wenn man auch im Backend ein Bild hochladen kann, das auf die Auflösung heruntergebrochen und in Tiles zerlegt wird, aber in eindeutige (unique) Tiles, sodass man es auf das Playdate importieren kann. Schön wäre auch, wenn man beim Hochladen einen Bildausschnitt wählen und etwas verschieben könnte — dafür gibt es Bibliotheken —, dann speichern, und dann kann man es als Bild auf das Playdate importieren, um es dort zu verfeinern.“

## Clarifications

### Session 2026-11-29 (autonom getroffene Annahmen, kein Rückfrage-Blocker)

- Q: Welche Kurbelrichtung macht was? → A: **Uhrzeigersinn (vorwärts) = Upload** des selektierten Bildes (unverändert seit Spec 004, 720°), **gegen den Uhrzeigersinn (rückwärts) = Download** (neu, ebenfalls 720°). Der Akkumulator ist vorzeichenbehaftet: Zurückdrehen baut den Fortschritt der einen Richtung erst ab, bevor die andere Richtung zu zählen beginnt. Das in Spec 004 FR-013 als „Out of Scope“ geparkte Gegen-Uhrzeigersinn-Gegenstück (dort: Pairing zurücksetzen) wird damit endgültig durch „Download“ belegt.
- Q: Braucht der Download ein selektiertes Bild? → A: **Nein.** Download ist bildunabhängig (funktioniert auch auf dem „+ New Image“-Eintrag und bei leerer Bibliothek). Upload braucht weiterhin ein selektiertes Bild; steht der Cursor auf „+ New Image“, zählt nur die Download-Richtung.
- Q: Was heißt „neu oder neuer als lokal“? → A: Uhren von Gerät und Server sind nicht vergleichbar (Playdate-Epoche 2000, Server Unix-Zeit, keine Synchronisation). Maßgeblich ist deshalb ein **Inhalts-Hash** pro Server-Projekt: Das Gerät merkt sich je Bild-ID den Hash des zuletzt hoch- oder heruntergeladenen Stands (Sync-Record). Ein Server-Bild wird angeboten, wenn es lokal **fehlt** („NEW“) oder sein Hash vom Sync-Record **abweicht** („UPDATED“). Bilder mit gleichem Hash gelten als aktuell und werden nicht angeboten.
- Q: Wann hat ein lokales Bild „ungesicherte Änderungen“? → A: Wenn es keinen Sync-Record hat oder sein `lastEdited` im Index vom beim letzten Sync gemerkten `lastEdited` abweicht. Konservativ: auch ein bloßes Öffnen und „save + exit“ zählt als Änderung (der Editor speichert beim Verlassen immer).
- Q: Konfliktregel? → A: Hat das Ziel-Bild lokal ungesicherte Änderungen, wird **nie überschrieben**, sondern eine **Kopie mit Auto-Suffix** angelegt (`<name>-copy`, `<name>-copy-1`, … — dieselbe Regel wie `ImageStore.copyImage`, Spec 001/002). Ohne ungesicherte Änderungen wird das lokale Bild durch den Server-Stand ersetzt (es ging nichts verloren, der alte Stand liegt identisch auf dem Server).
- Q: Wohin wandert das alte Tool `Tools/Importer`? → A: **Ins Backend** (neue Seite „Bild importieren“). Das alte Tool erzeugte Pulp-JSON mit 8×8-Tiles und Schwellwert — beides verstößt gegen Constitution II (native Formate, 16×16, kein Pulp). Es wird entfernt; `Tools/Importer/README.md` verweist auf die Ablösung (Begründung: plan.md, research.md R4).
- Q: Wo wird gedithert, wo zerlegt? → A: **Dithering im Browser** (Live-Vorschau, mehrere Verfahren), **Zerlegen, Deduplizieren und Speichern verbindlich auf dem Server**. Der Browser schickt das fertige 400×240-Schwarzweißbild als PNG; der Server validiert es (MIME, Maße, Größe), quantisiert es hart auf 1 Bit und erzeugt daraus `sheet.pdi` + `frames.json` (research.md R5).
- Q: Wie heißt ein importiertes Bild? → A: Der Nutzer gibt einen Namen ein; er wird wie auf dem Gerät sanitisiert (`a–z`, `0–9`, `-`, max. 48 Zeichen) und dient als Projekt-ID **und** Anzeigename (ASCII, weil der Playdate-Systemfont keine Umlaute darstellt). Kollidiert die ID mit einem vorhandenen Server-Projekt derselben UID, hängt der Server `-2`, `-3`, … an (nie überschreiben).
- Q: Ist die Tilemap-Ansicht (Spec 013) Teil dieses Features? → A: **Nein.** Spec 012 legt Tiles nur in der kanonischen Reihenfolge ab (Tile 1 weiß, 2 schwarz, danach in Lese-Reihenfolge des ersten Vorkommens) und fügt keine Annahmen über eine feste Tile-Reihenfolge hinzu, damit Spec 013 Tiles später frei umordnen kann.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Bilder per Kurbel rückwärts vom Backend holen (Priority: P1)

Als Nutzer drehe ich im Auswahlscreen die Kurbel zwei volle Umdrehungen **gegen** den Uhrzeigersinn. Ein klar beschrifteter Fortschrittsring mit Pfeil nach unten („DOWNLOAD“) zeigt mir, was passiert. Danach sehe ich eine Liste der Bilder auf hans-dither.de, die bei mir fehlen oder neuer sind, wähle eins aus und habe es als natives Projekt auf dem Gerät — bereit zum Weitermalen.

**Why this priority**: Ohne Download bleibt der Sync eine Einbahnstraße; der Web-Import (US3) ergibt erst mit Download einen Sinn.

**Independent Test**: Auf dem Server liegt ein Projekt, das lokal fehlt. 720° rückwärts kurbeln → Liste zeigt es mit „NEW“ → A → Ergebnis-Screen „Downloaded“ → B → das Bild steht im Raster und öffnet im Editor.

**Acceptance Scenarios**:

1. **Given** der Auswahlscreen ist aktiv, **When** der Nutzer die Kurbel rückwärts dreht, **Then** erscheint ein Fortschrittsring mit Pfeil nach unten und der Beschriftung „DOWNLOAD“, der bis 720° voll läuft.
2. **Given** der Ring ist voll, **When** die Anmeldung beim Backend gelingt, **Then** erscheint eine Liste aller Server-Bilder, die lokal fehlen („NEW“) oder sich seit dem letzten Sync geändert haben („UPDATED“).
3. **Given** die Liste ist leer, **When** der Download-Vorgang endet, **Then** erscheint die Meldung „Everything up to date“ und es wird nichts verändert.
4. **Given** die Liste zeigt Einträge, **When** der Nutzer mit Hoch/Runter wählt und A drückt, **Then** werden `sheet.pdi` und `frames.json` geladen, geprüft, unter `saves/<id>/` gespeichert, eine Vorschau erzeugt und der Index aktualisiert; ein Ergebnis-Screen nennt den lokalen Namen.
5. **Given** die Liste ist offen, **When** der Nutzer B drückt, **Then** schließt sie ohne Änderung.

---

### User Story 2 - Kurbelrichtung verstehen (Priority: P1)

Als Nutzer erkenne ich jederzeit, welche Richtung hochlädt und welche herunterlädt — ohne Handbuch.

**Why this priority**: Zwei Gesten auf derselben Kurbel sind ohne klare Anzeige fehleranfällig (Nutzer-Vorgabe: „Das muss so dargestellt werden, dass der Nutzer es versteht.“).

**Independent Test**: Kurbel leicht vorwärts → Ring füllt sich im Uhrzeigersinn mit Pfeil nach oben, „UPLOAD“; zurückdrehen → Ring leert sich, dann füllt er sich gegen den Uhrzeigersinn mit Pfeil nach unten, „DOWNLOAD“.

**Acceptance Scenarios**:

1. **Given** ein Bild ist selektiert, **When** die Kurbel vorwärts bewegt wird, **Then** zeigt der Screen Pfeil hoch, „UPLOAD“, den Bildnamen-Kontext und den Fortschritt in Prozent; bei 720° startet der bekannte Upload (Spec 004).
2. **Given** „+ New Image“ ist selektiert, **When** die Kurbel vorwärts bewegt wird, **Then** passiert nichts (kein Upload möglich); rückwärts startet der Download wie gewohnt.
3. **Given** die Geste wurde noch nie benutzt, **When** ein Bild selektiert ist, **Then** erklärt ein Hinweis beide Richtungen („crank fwd: upload / back: download“) zusammen mit dem SDK-Kurbel-Icon.
4. **Given** der Nutzer dreht hin und her, **When** die Richtung wechselt, **Then** baut sich der Fortschritt der alten Richtung erst bis 0 ab (kein versehentliches Auslösen durch Wackeln).

---

### User Story 3 - Eigenes Foto im Browser zuschneiden, dithern und als Projekt speichern (Priority: P2)

Als Nutzer melde ich mich auf hans-dither.de an, wähle „Bild importieren“, lade ein Foto, wähle mit Maus/Touch einen Ausschnitt im Seitenverhältnis 5:3 (verschieben, zoomen), probiere Dithering-Verfahren mit Live-Vorschau in 400×240 und speichere. Das Bild liegt danach als Projekt in meiner Liste und lässt sich per Download (US1) aufs Playdate holen.

**Why this priority**: Wertvoll, aber von US1 abhängig, um auf dem Gerät anzukommen.

**Independent Test**: Import-Seite öffnen, beliebiges JPEG wählen, Ausschnitt verschieben, „Atkinson“ wählen, speichern → Projektliste zeigt das Bild mit PNG-Vorschau; Tilemap-Download zeigt nur eindeutige Tiles.

**Acceptance Scenarios**:

1. **Given** der Nutzer ist angemeldet (UID + PIN wie bisher), **When** er „Bild importieren“ öffnet, **Then** sieht er Dateiauswahl, Zuschnitt-Werkzeug (fest 5:3), Verfahrenswahl (mindestens Floyd–Steinberg, Atkinson, Bayer 4×4, Bayer 8×8, Schwelle), Helligkeit/Kontrast, eine 1-Bit-Vorschau 400×240 und die Anzahl eindeutiger Tiles.
2. **Given** ein Ausschnitt ist gewählt, **When** er ihn verschiebt, zoomt oder das Verfahren wechselt, **Then** aktualisiert sich die Vorschau sofort.
3. **Given** der Nutzer speichert, **When** der Server das PNG annimmt, **Then** entsteht ein Projekt mit `sheet.pdi` (Tile 1 weiß, 2 schwarz, alle weiteren Tiles eindeutig, 25 pro Zeile) und `frames.json` (v1.1, ein Frame, eine Ebene), und die Liste zeigt es an.
4. **Given** das Upload-Limit von 12 Bildern ist erreicht, **When** er speichert, **Then** lehnt der Server mit verständlicher Meldung ab.
5. **Given** eine manipulierte Datei (kein PNG, falsche Maße, zu groß), **When** sie gesendet wird, **Then** lehnt der Server sie ab, ohne etwas zu speichern.

---

### User Story 4 - Nichts geht verloren (Priority: P1)

Als Nutzer, der dasselbe Bild auf dem Gerät weitermalt und gleichzeitig eine neuere Fassung auf dem Server hat, verliere ich beim Download nie lokale Arbeit.

**Why this priority**: Datenverlust wäre der schwerste Fehler dieses Features.

**Independent Test**: Bild `hero` hochladen, lokal weitermalen, auf dem Server eine geänderte Fassung `hero` ablegen (erneuter Upload von einem anderen Stand bzw. Test-curl), rückwärts kurbeln, `hero` (UPDATED, „copy“) laden → lokal existieren `hero` (unverändert) und `hero-copy` (Server-Stand).

**Acceptance Scenarios**:

1. **Given** das lokale Bild hat ungesicherte Änderungen, **When** der Server-Stand gleicher ID geladen wird, **Then** entsteht eine Kopie mit Auto-Suffix; das Original bleibt bytegleich.
2. **Given** das lokale Bild ist unverändert seit dem letzten Sync, **When** ein neuerer Server-Stand geladen wird, **Then** wird es ersetzt (keine Kopie).
3. **Given** der Download bricht ab (Netzwerk, defekte Daten), **When** der Vorgang endet, **Then** bleibt der lokale Bestand unverändert (kein halb geschriebenes Bild im Index).

### Edge Cases

- Netzwerkfehler, gesperrte UID (429), noch nie gepairtes Gerät: identisch zur Upload-Kette (Auto-Pairing, Self-Heal, Fehlermeldungen aus Spec 004).
- Token läuft zwischen Liste und Auswahl ab (Liste lange offen): genau ein Re-Login beim 401, danach Abbruch mit Meldung.
- Server liefert kaputte Daten (kein „Playdate IMG“-Header, JSON ohne `frames`): Download bricht ab, neu angelegter Ordner wird entfernt, Index unverändert.
- Server-Projekt ohne `client_image_id` (Alt-Uploads aus dem Web-Formular): lokale ID aus dem `name` in `frames.json` (sanitisiert).
- Server-Projekt im alten Flach-Format (v1.0): der Lader upgradet es wie gewohnt (Spec 010).
- Sehr viele Server-Projekte: maximal 12 pro UID (Spec 007), die Liste scrollt.
- Import eines komplett weißen oder schwarzen Bildes: alle Positionen 1 bzw. 2, `tileCount` = 2.
- Import mit maximaler Detailfülle: höchstens 375 + 2 Tiles → Sheet 400×256 px, innerhalb der Grenzen (Breite ≤ 400, Höhe ≤ 4096).
- Transparente PNG-Pixel beim Import: gelten als weiß.
- Kurbel während laufendem Sync, offener Liste, Ergebnis-Screen, Löschdialog oder Tastatur: wird ignoriert (Akkumulator 0).

## Requirements *(mandatory)*

### Functional Requirements

**Gerät (Playdate)**

- **FR-001**: Der Auswahlscreen MUSS die Kurbel vorzeichenbehaftet akkumulieren: +720° (Uhrzeigersinn) löst den Upload des selektierten Bildes aus (Spec 004, unverändert), −720° (gegen den Uhrzeigersinn) den Download-Ablauf.
- **FR-002**: Upload-Fortschritt DARF nur bei selektiertem Bild entstehen; Download-Fortschritt bei jedem Eintrag.
- **FR-003**: Während einer Kurbelbewegung (|Fortschritt| ≥ 15°) MUSS eine Gesten-Anzeige erscheinen: Ring, der sich in Drehrichtung bis 720° füllt, Pfeil hoch (Upload) bzw. runter (Download), Beschriftung „UPLOAD“/„DOWNLOAD“ und Prozentwert. Alle Texte ASCII (Systemfont).
- **FR-004**: Der Erstnutzungs-Hinweis MUSS beide Richtungen erklären.
- **FR-005**: Der Download MUSS dieselbe Anmeldekette wie der Upload nutzen (Login, autonomes Pairing, Self-Heal, Erlaubnisdialog über `playdate.network.http`, Coroutine via RoomOperation).
- **FR-006**: Das Gerät MUSS die Server-Liste (`GET /sync/images`) laden und nur Einträge anbieten, die lokal fehlen oder deren Hash vom Sync-Record abweicht; Kennzeichnung „NEW“/„UPDATED“, bei drohender Kopie zusätzlich „-> copy“.
- **FR-007**: Nach Auswahl MUSS das Gerät `sheet` (PDI) und `frames` (JSON) laden, den PDI-Header und die JSON-Struktur prüfen, die Dateien unter `saves/<id>/` ablegen (`sheet` ohne Endung, `frames.json`), das Projekt mit dem regulären Lader validieren, `preview.pdi` selbst erzeugen und den Index-Eintrag schreiben (Index zuletzt, Spec 001 C-06).
- **FR-008**: Konfliktregel: Bei ungesicherten lokalen Änderungen MUSS eine Kopie mit Auto-Suffix entstehen; sonst wird ersetzt. Bestehende Bilder DÜRFEN NIE stillschweigend überschrieben werden, wenn sie ungesicherte Änderungen haben.
- **FR-009**: Nach jedem erfolgreichen Upload und Download MUSS das Gerät den Sync-Record (`hash`, `lastEdited`) des Bildes in `sync/state` speichern.
- **FR-010**: Fehlerhafte oder abgebrochene Downloads DÜRFEN keinen Index-Eintrag hinterlassen; ein dafür neu angelegter Ordner wird entfernt.
- **FR-011**: Ein Ergebnis-Screen MUSS den lokalen Namen und ggf. „saved as copy“ zeigen; B schließt ihn, das Raster lädt neu und selektiert das geladene Bild.

**Backend**

- **FR-012**: `GET /sync/images` MUSS für die per `X-Session-Token` angemeldete UID alle Projekte mit `id`, `client_image_id`, `name`, `frame_count`, `hash` (SHA-1 über PDI + JSON) und `last_edited` (Unix-Zeit) liefern.
- **FR-013**: `GET /sync/sheet/{id}` und `GET /sync/frames/{id}` MÜSSEN die gespeicherten Dateien unverändert ausliefern (nur eigene Projekte; 401/404/400 wie bei den Downloads aus Spec 005/009). Der Nutzer-Download `/download/pdi` bleibt entfernt (410, Spec 009).
- **FR-014**: Der Upload-Endpunkt MUSS zusätzlich den `hash` des gespeicherten Stands zurückgeben (additiv).
- **FR-015**: Upload-Validierung und Rendering MÜSSEN das aktuelle Gerätformat `frames.json` v1.1 (Frames mit 1–3 Ebenen, Position 0 = leer auf Ebene 2/3, transparente Pixel) annehmen und korrekt komponieren; v1.0 bleibt gültig. *(Behebt eine Lücke seit Spec 010: das Backend lehnte v1.1-Uploads ab.)*
- **FR-016**: `GET /import` (angemeldet wie `/images`) MUSS die Import-Seite zeigen; `POST /import` MUSS ein PNG annehmen und daraus ein Projekt erzeugen.
- **FR-017**: Der Server MUSS beim Import prüfen: Datei vorhanden, ≤ 300 KB, MIME `image/png` (finfo + Signatur), exakt 400×240 px (vor dem Dekodieren aus dem Header gelesen), Upload-Limit 12 Bilder pro UID unter Row-Lock (Spec 007).
- **FR-018**: Der Server MUSS das Bild hart auf 1 Bit quantisieren (Luminanz < 128 → schwarz, transparent → weiß), in 375 Tiles à 16×16 zerlegen, per FNV-1a-Hash mit Inhaltsvergleich deduplizieren (Tile 1 weiß, Tile 2 schwarz immer vorhanden, weitere Tiles in Reihenfolge des ersten Vorkommens), ein `sheet.pdi` (25 Tiles pro Zeile) im Geräteformat und eine `frames.json` v1.1 mit einem Frame und einer Ebene schreiben.
- **FR-019**: Der PDI-Encoder MUSS Dateien erzeugen, die der vorhandene `PdiParser` bitgenau zurückliest und die dem Format von `playdate.datastore.writeImage` entsprechen (zlib-komprimiert, Stride Vielfaches von 4).

**Web-Oberfläche**

- **FR-020**: Die Import-Seite MUSS Cropper.js (lokal ausgeliefert, MIT) mit festem Seitenverhältnis 5:3 nutzen (verschieben, zoomen, Ausschnitt ändern).
- **FR-021**: Dithering-Verfahren mit Live-Vorschau: Floyd–Steinberg, Atkinson, Bayer 4×4, Bayer 8×8, Schwelle; Regler für Helligkeit und Kontrast; Anzeige der Anzahl eindeutiger Tiles.
- **FR-022**: Die Projektliste (`/images`) MUSS einen Link „Bild importieren“ zeigen und den Projektnamen anzeigen.

### Key Entities

- **Sync-Record** (Gerät, `sync/state.images[id]`): `{ hash, lastEdited }` des zuletzt synchronisierten Stands je Bild-ID.
- **Remote-Eintrag** (Server-Liste): `{ id, client_image_id, name, frame_count, hash, last_edited }`.
- **Download-Kandidat** (Gerät): Remote-Eintrag + `status` („new“/„updated“) + Zielauflösung `{ targetId, targetName, asCopy }`.
- **Import-Projekt** (Server): aus einem 400×240-PNG erzeugtes Paar `sheet.pdi` + `frames.json` unter `uploads/<uid>/<id>.*`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Ein Server-Bild ist mit 720° Rückwärtskurbeln + höchstens 3 Tastendrücken (Auswahl, A, B) lokal verfügbar.
- **SC-002**: In 100 % der Konfliktfälle (ungesicherte lokale Änderung) bleibt das lokale Bild unverändert erhalten (Headless-Test).
- **SC-003**: Ein importiertes Bild enthält kein doppeltes Tile (Server-Test: Anzahl Tiles = Anzahl verschiedener 16×16-Muster + fehlende Basistiles).
- **SC-004**: PDI-Round-Trip: Encoder → `PdiParser` liefert für 100 % der Testbilder identische Pixel.
- **SC-005**: Ein Erstnutzer erkennt ohne Anleitung, welche Kurbelrichtung hoch- bzw. herunterlädt (Gerätetest-Checkliste quickstart.md).
- **SC-006**: Die CI (Lua-Headless-Tests, PHP-Lint + PHP-Tests, JS-Syntax + Dither-Tests) ist grün.

## Assumptions

- Gerätetest ist auf dem Bau-Server nicht möglich (kein SDK, kein pdc); der Nutzer führt die Checkliste in quickstart.md aus. Die SDK-Nutzung ist gegen `inside_playdate/` geprüft und durch die strikten Mocks der Headless-Tests abgesichert.
- `playdate.datastore.readImage(path)` liest eine per `playdate.file` geschriebene, gültige PDI-Datei (gleicher Pfad und gleiches Format wie `writeImage`, Spec 004 R22).
- Der Server liefert maximal 12 Projekte pro UID; die Liste passt in den Speicher.
- Kein automatisches Deployment; der Nutzer spielt Backend-Änderungen selbst mit `backend/deploy.sh` ein (neue Routen landen über die generierte `.htaccess`).
- Kein Löschen von Server-Projekten vom Gerät aus (YAGNI).

## Architecture Governance (iSAQB-Preset)

- **Betroffene Architekturaspekte**: Kontext (Kap. 3: neue Schnittstellen Gerät ← Backend, Browser → Backend), Lösungsstrategie (Kap. 4), Bausteine (Kap. 5: SyncService-Download, `sync.php`, `import.php`, `PdiEncoder`, `TileSlicer`, `FrameComposer`, Cropper.js), Laufzeit (Kap. 6: Download- und Import-Szenario), Verteilung (Kap. 7: Routen, Vendor-Assets, CI), Querschnitt (Kap. 8: Sync-Record, Konfliktregel, PDI-Format), Entscheidungen (Kap. 9 + ADR-050…055), Qualität (Kap. 10), Risiken (Kap. 11), Glossar (Kap. 12).
- **ADR erforderlich**: Ja — Kurbelrichtungen, Geräte-Sync-Endpunkte, Import im Backend mit Browser-Dithering, PDI-Encoder, Konfliktregel/Sync-Record, CI.
- **Sicherheitsrelevant**: Ja — neuer Datei-Upload (Bild) und neue Auslieferungs-Endpunkte. Maßnahmen: Auth wie bestehend, Eigentümerprüfung je Projekt, MIME/Maße/Größe vor dem Dekodieren, kein Speichern des Original-Uploads, Upload-Limit unter Row-Lock, keine neuen Fremd-Abhängigkeiten außer Cropper.js (lokal, CSP `script-src 'self'` bleibt gültig).
