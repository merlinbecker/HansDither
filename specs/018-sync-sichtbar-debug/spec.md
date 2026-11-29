# Feature Specification: Sync sichtbar machen und Debug-Ansicht

**Feature Branch**: `018-sync-sichtbar-debug` (von `main` = df62891, PR nach `main`)

**Created**: 2026-11-29

**Status**: Implemented (Gerätetest durch den Nutzer ausstehend, siehe quickstart.md)

**Input**: Fehlermeldung des Nutzers nach Build 46 (Spec 017): Das Projekt „pocket-tilemap“ wurde vom Server aus für die UID des Geräts hochgeladen (`POST /login`, `POST /upload` mit `image_id=pocket-tilemap`). Im Auswahlscreen des Geräts erscheint es nicht, auch nicht ausgegraut; ein Download ist so nicht möglich. Weitere Server-Einträge derselben UID: „service-manager“, „csm-demo-1“. Dazu der Wunsch nach einer Debug-Ansicht auf dem Gerät.

Messung vom Server für genau diese UID: `GET /sync/images` mit `X-Session-Token` → `200`, `Content-Type: application/json`, bei HTTP/1.1 **`Transfer-Encoding: chunked`, kein `Content-Length`**, `Connection: keep-alive`, `Vary: Accept-Encoding,User-Agent`. Body `{"status":…,"images":[{id, client_image_id, name, frame_count, hash, last_edited}, …]}` mit 3 Einträgen, der erste mit `client_image_id` „pocket-tilemap“, `last_edited` als Zahl.

## Befund (systematische Prüfung, Stand main df62891)

Zeilennummern beziehen sich auf den Stand vor dieser Spec.

### 1. Läuft der Abgleich an?

- **Verknüpft**: `isLinked()` (`Source/SyncService.lua:878`) verlangt `paired == true` und eine UID. Der Nutzer hat die UID aus dem Code-Screen; der zeigt sie nur verknüpft (`openSyncCode`, Z. 956). Annahme: verknüpft.
- **Trigger**: `SelectionRoom:entered()` ruft `prewarmWifi()` (`Source/SelectionRoom.lua:102`) und direkt danach `refreshRemote(false)` (Z. 106). Der Job startet sofort; im ersten `tick()` läuft erst `setEnabled(true, cb)` und im selben Frame schon der erste Request, während das WLAN noch verbindet. **Schwachstelle A**: Scheitert dieser Request mit einem Netzwerkfehler, bleibt das still (`refreshRemote`, Z. 1693), und `lastRefreshMs` wurde **vor** dem Ergebnis gesetzt (Z. 1684): 60 s lang kein neuer Versuch, auch nicht beim erneuten Betreten.
- **Token-Cache**: Ohne Token läuft der Login. **Schwachstelle B**: Liefert `/login` 200 mit einem Body, den `json.decode` nicht versteht, wird das als `reason = "network"` gemeldet (Z. 563–567) und damit beim Abgleich **still** verworfen.
- **Kein Timeout**: `requestOnce` wartet `while not done` ohne Zeitgrenze (Z. 397). Kommt weder `requestComplete` noch `connectionClosed`, hängt der Job; `hasJob("list")` bleibt wahr, ein Kurbel-Download setzt nur `pickerWanted` (Z. 1645) und tut sichtbar nichts. **Schwachstelle C**.

### 2. Passt die Kennung?

- Die Liste hängt serverseitig an der Session-UID (`SyncApi::handle`, `$session['uid']`); das Gerät meldet sich mit `st.uid` an, der Server-Upload lief mit derselben UID. **Kein Fehler.**

### 3. Parsing und Filter

- `fetchRemoteList` (Z. 1463) dekodiert den Body und verlangt `images` als Tabelle.
- `getRemoteOnlyProjects` (Z. 1729) und `classifyRemote` (Z. 1438) verlangen nur `id` und `hash` als String. `frame_count` und `last_edited` werden **nicht** ausgewertet; es gibt keinen Filter auf Frame-Anzahl (6/7 Frames egal), keine camelCase-Erwartung. Die lokale ID kommt aus `client_image_id` (sonst `name`), per `sanitizeName` → „pocket-tilemap“ bleibt „pocket-tilemap“. **Kein Fehler**, wenn der Body ankommt.
- **`json.decode` ist ungeschützt** (Z. 563, 824, 1468, 1488): Bei einem fremden Body (z. B. Chunk-Rahmen) ist das Verhalten des SDK-Decoders offen (nil oder Lua-Fehler).

### 4. Darstellung

- `reloadEntries` hängt die Server-only-Einträge hinter die lokalen Bilder und vor „+ New Image“; kein Limit. Das Raster rechnet `index = (row - 1) * 3 + column`, Zeilen `ceil(#entries / 3)`; Selektion und Scroll nutzen dieselben Indizes. Neuaufbau über `getStateVersion()`. **Kein Fehler**, sobald `remoteList` gefüllt ist.

### 5. Transport (Hauptursache)

- Spec 017 sendet jede Backend-Anfrage mit `setKeepAlive(true)` (Z. 383–384). Apache antwortet auf eine keep-alive-Anfrage an ein PHP-Skript ohne `Content-Length` mit **`Transfer-Encoding: chunked`** (Messung). Bis Spec 014 lief jede Anfrage ohne keep-alive; der Server beendete die Antwort durch Schließen, und genau so funktionierte die Liste auf dem Gerät.
- SDK-Doku (`inside_playdate/Inside Playdate.md`, `setRequestCompleteCallback`): „called when all data for the request has been received (**if the response contained a Content-Length header** and the size is known) or the request times out.“ Ein Dekodieren von chunked ist nirgends dokumentiert. Folgen:
  - Das Ende wird erst mit dem SDK-Timeout bzw. dem Schließen durch den Server erkannt (R-50); die `getProgress()`-Prüfung (Z. 369–371) greift nicht, weil die Gesamtgröße unbekannt ist.
  - Reicht das SDK den Rohstrom durch, stehen **Chunk-Kopfzeilen im Body** (`1f3\r\n{…}\r\n0\r\n\r\n`). `json.decode` scheitert; beim Login führt das über Schwachstelle B zu einem stillen Abbruch, bei der Liste zu `invalid_data`.
- **Ergebnis**: Die Liste kommt nicht als Tabelle an, `remoteList` bleibt `nil`, der Auswahlscreen zeigt keinen Server-Eintrag, und kein Hinweis erklärt das. Auf dem Gerät nicht direkt beobachtbar (kein Mitschnitt); die Kombination aus Messung, SDK-Doku und dem Unterschied zu Spec 014 macht es zur wahrscheinlichsten Ursache. Der Fix deckt beide Varianten ab (Rohstrom und spätes Ende) und zusätzlich A bis C.

## Clarifications

### Session 2026-11-29 (autonom getroffene Annahmen)

- Q: Wie wird chunked behandelt? → A: **Doppelt abgesichert**. (1) Kommt ein Body mit Chunk-Rahmen an (Header `Transfer-Encoding: chunked` oder ein Body, der vollständig als Chunk-Folge mit `0`-Abschluss lesbar ist), wird er auf dem Gerät dekodiert. (2) Das Ende einer Antwort gilt außerdem als erkannt, wenn der Rohstrom mit dem Abschluss-Chunk `0\r\n\r\n` endet oder auf einer keep-alive-Verbindung ohne `Content-Length` 300 ms lang nichts mehr kommt und der Body vollständiges JSON ist.
- Q: keep-alive behalten? → A: **Nur wo es sicher ist.** `GET /sync/images` läuft immer auf einer eigenen Verbindung ohne keep-alive (wie Spec 014; der Server beendet die Antwort durch Schließen). Antwortet der Server auf eine keep-alive-Anfrage ohne `Content-Length`, wird diese Verbindung nicht wiederverwendet, und keep-alive bleibt bis zum Neustart der App aus (Rückfall auf Spec-014-Verhalten). Mit dem Backend-Fix (siehe unten) bleibt keep-alive für Login, Upload und Download erhalten. Beleg: SDK-Doku zu `requestComplete` (oben) und Messung.
- Q: Zeitgrenze? → A: **20 s je Request** ohne Abschluss → Fehler `timeout`. Kamen bis dahin Status und Daten, gilt die Antwort als beendet (wie der SDK-Timeout); die Verbindung wird geschlossen.
- Q: WLAN-Vorwärmen? → A: Ein **automatischer Abgleich** wartet vor dem ersten Request, bis das gerade gestartete Vorwärmen fertig ist (Callback), höchstens 10 s. Vom Nutzer ausgelöste Vorgänge warten nicht.
- Q: Drossel nach Fehler? → A: Scheitert ein automatischer Abgleich, wird die 60-s-Drossel zurückgesetzt; der nächste Anlass (Betreten des Auswahlscreens) versucht es erneut.
- Q: Welche Fehler sieht der Nutzer? → A: Beim automatischen Abgleich ein dezenter Hinweis in der Statuszeile für: Parse-Fehler (`Server list: invalid data`), unerwarteter Status (`Server list: HTTP <code>`), Timeout (`Server timeout`), Anmeldefehler (bisherige Texte). **Offline** (Verbindung nicht möglich, kein Status) bleibt still, steht aber in der Debug-Ansicht. Ein ungültiger Login-Body zählt als Parse-Fehler, nicht mehr als Netzwerkfehler.
- Q: Backend? → A: `SyncApi::json` sowie die JSON-Antworten von `/login`, `/pair` und `/upload` setzen `Content-Length` (nicht bei aktiver `zlib.output_compression`). **Sinnvoll, nicht nötig**: Das Gerät funktioniert auch ohne Deploy; nach `backend/deploy.sh` bleibt keep-alive wirksam.
- Q: Wo öffnet sich die Debug-Ansicht? → A: Systemmenü „sync code“ öffnet wie bisher den Code-Screen (bzw. „Not linked yet“); dort öffnet **(A)** die Debug-Ansicht. Kein vierter Menüeintrag (SDK erlaubt 3, alle belegt), keine Tastenkombination im Raster (Kollision mit Navigation/Kurbel). B schließt die Debug-Ansicht; Up/Down bzw. die Kurbel scrollen.
- Q: Was zeigt sie? → A: Kopf: verknüpft ja/nein, ID als `..xxxx`, letzter Abgleich (Uhrzeit HH:MM:SS, Art, Ergebnis bzw. letzter Fehler), Anzahl lokal / Server / nur Server, Token gecacht ja/nein (nie das Token), keep-alive an/aus, WLAN (Vorwärmen und `playdate.network.getStatus()`). Darunter die letzten **20** Zeilen `SYNC-HTTP`/`SYNC-TIMING` (Ringpuffer). Nie PIN, Token oder volle UID; ein Test prüft das.
- Q: buildNumber? → A: 46 → **47**.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Server-Projekte erscheinen wieder (Priority: P1)

Als Nutzer sehe ich ein Projekt, das nur auf dem Server liegt, im Auswahlscreen als ausgegrauten Eintrag und kann es mit A herunterladen.

**Independent Test**: Headless-Regressionstest mit einer Antwort wie gemessen (chunked, kein `Content-Length`, keep-alive, 3 Einträge, snake_case); danach steht „pocket-tilemap“ als `remote`-Eintrag vor „+ New Image“.

**Acceptance Scenarios**:

1. **Given** verknüpft, Server liefert die Liste chunked mit Rohrahmen und ohne `requestComplete`, **When** der Abgleich läuft, **Then** erscheinen die Server-only-Einträge im Auswahlscreen.
2. **Given** das SDK dekodiert chunked selbst und meldet das Ende erst spät, **Then** endet der Request trotzdem ohne Hängen (Schließen durch Server, Ruhe-Erkennung oder Timeout).
3. **Given** ein keep-alive-Login ohne `Content-Length`, **Then** wird die Verbindung danach nicht wiederverwendet und keep-alive für die Sitzung abgeschaltet.
4. **Given** das Vorwärmen läuft noch, **When** der automatische Abgleich startet, **Then** wartet er auf den WLAN-Callback (max. 10 s).

### User Story 2 - Fehler im Hintergrund sind sichtbar (Priority: P1)

**Acceptance Scenarios**:

1. **Given** automatischer Abgleich, **When** Parse-Fehler, unerwarteter Status oder Timeout, **Then** erscheint ein Hinweis in der Statuszeile.
2. **Given** offline, **Then** kein Hinweis, aber der Fehler steht in der Debug-Ansicht.
3. **Given** ein Abgleich ist gescheitert, **When** der Auswahlscreen erneut betreten wird, **Then** läuft sofort ein neuer Versuch.

### User Story 3 - Debug-Ansicht (Priority: P2)

**Acceptance Scenarios**:

1. **Given** Code-Screen offen, **When** A, **Then** öffnet sich die Debug-Ansicht mit Sync-Zustand und den letzten 20 SYNC-Zeilen.
2. **Given** Debug-Ansicht, **When** Up/Down oder Kurbel, **Then** scrollt die Liste; **When** B, **Then** schließt sie.
3. **Given** beliebiger Zustand, **Then** zeigt die Ansicht nie PIN, Token oder volle UID.

### Edge Cases

- Body mit Chunk-Rahmen über mehrere `read()`-Aufrufe verteilt: Dekodieren am Ende über den gesamten Body.
- Body beginnt zufällig mit Hex-Zeichen, ist aber kein Chunk-Strom: nur dekodieren, wenn die ganze Folge exakt aufgeht; sonst unverändert.
- Binäre Antworten (Sheet) haben `Content-Length`; der Rohrahmen-Test greift nur ohne `Content-Length`.
- `getResponseHeaders` fehlt oder liefert nil: keine Abschaltung von keep-alive; Dekodieren nur nach exaktem Formtest.
- `playdate.network.getStatus` fehlt: WLAN-Status „?“.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Antwort-Bodys mit Chunk-Rahmen MÜSSEN dekodiert werden (Header `Transfer-Encoding: chunked` oder exakt aufgehende Chunk-Folge).
- **FR-002**: Das Ende einer Antwort MUSS zusätzlich zu `requestComplete`/`connectionClosed`/`getProgress` am Abschluss-Chunk und (keep-alive, ohne `Content-Length`) an 300 ms Ruhe mit vollständigem JSON erkannt werden.
- **FR-003**: Jeder Request MUSS nach 20 s ohne Abschluss enden; ohne Status als Fehler `timeout`.
- **FR-004**: `GET /sync/images` MUSS ohne keep-alive auf eigener Verbindung laufen. Eine Antwort ohne `Content-Length` auf keep-alive MUSS die Verbindung unbrauchbar machen und keep-alive bis zum App-Neustart abschalten.
- **FR-005**: `json.decode` MUSS geschützt aufgerufen werden; ein ungültiger Login-Body ist `invalid_data`.
- **FR-006**: Ein automatischer Abgleich MUSS auf ein laufendes WLAN-Vorwärmen warten (max. 10 s).
- **FR-007**: Ein gescheiterter automatischer Abgleich MUSS die Drossel zurücksetzen.
- **FR-008**: Beim automatischen Abgleich MÜSSEN Parse-Fehler, unerwartete Status, Timeouts und Anmeldefehler als Hinweis erscheinen; offline bleibt still und wird im Debug-Zustand vermerkt.
- **FR-009**: Die letzten 20 `SYNC-HTTP`/`SYNC-TIMING`-Zeilen MÜSSEN in einem Ringpuffer liegen.
- **FR-010**: A im Code-Screen MUSS die Debug-Ansicht öffnen; Up/Down/Kurbel scrollen, B schließt.
- **FR-011**: Die Debug-Ansicht MUSS die Angaben aus den Clarifications zeigen und DARF NIE PIN, Token oder volle UID zeigen.
- **FR-012**: Backend: JSON-Antworten von `/sync/*`, `/login`, `/pair`, `/upload` SOLLEN `Content-Length` setzen; das Gerät DARF davon NICHT abhängen.
- **FR-013**: `buildNumber` 47; STEUERUNG.md, README, arc42 (ADR-064, R-50), quickstart.

### Key Entities

- **Debug-Zustand**: `{ lastKind, lastAtEpoch, lastOk, lastReason, lastDetail, keepAliveOff }` nur im Speicher.
- **Log-Ringpuffer**: höchstens 20 Zeilen, nur die ohnehin geheimnisfreien `SYNC-`-Zeilen.

## Success Criteria *(mandatory)*

- **SC-001**: Der Regressionstest (gemessene Antwort) zeigt „pocket-tilemap“ als Server-Eintrag im Auswahlscreen-Modell.
- **SC-002**: Kein Sync-Request kann länger als 20 s hängen (Test).
- **SC-003**: Auf dem Gerät erscheinen die drei Server-Einträge nach dem Start ohne Deploy (Gerätetest, quickstart.md).
- **SC-004**: Kein gezeichneter Text der Debug-Ansicht enthält PIN, Token oder volle UID (Test).

## Assumptions

- Das Gerät ist verknüpft (`paired = true`), die UID stimmt mit der des Server-Uploads überein.
- Das SDK reicht chunked entweder roh durch oder meldet das Ende erst spät; beide Fälle sind abgedeckt. Ein Gerätemitschnitt fehlt.
- Spec 014 (ohne keep-alive) hat die Liste auf dem Gerät korrekt geladen.
- Lokal existiert keines der drei Projekte; falls doch, erscheinen sie als normale Bilder mit Plakette.
- `playdate.getTime()` liefert die lokale Uhrzeit für die Debug-Ansicht.
