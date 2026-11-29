# Feature Specification: Sync beschleunigen

**Feature Branch**: `017-sync-beschleunigen` (von `main`, PR nach `main` durch den Concierge)

**Created**: 2026-11-29

**Status**: Implemented (Gerätetest durch den Nutzer ausstehend, siehe quickstart.md); User Story 2 nur vorbereitet

**Input**: Auftrag nach dem Gerätetest von Spec 014: Upload, Download und Abgleich fühlen sich auf dem Gerät langsam an. Messung vom Bau-Server aus mit curl im selben Ablauf wie auf dem Gerät:

| Request | Dauer | Größe |
|---|---|---|
| login | 0,34–0,46 s, davon ca. 0,25 s bcrypt | – |
| upload | 0,39 s | 14 KB |
| sync/images | 0,13 s | – |
| sheet | 0,13 s | 5,7 KB |
| frames | 0,12 s | 7,8 KB |

Eine neue TLS-Verbindung kostet ca. 0,1 s; über keep-alive auf derselben Verbindung dauert eine Anfrage 0,02 s statt 0,12 s. Backend und Datenmenge sind also nicht das Problem.

## Befund (Code des Geräts)

- **Jede Anfrage baut eine neue Verbindung auf.** `httpAndWait` in `Source/SyncService.lua` ruft je Request `playdate.network.http.new` auf und schließt die Verbindung danach (`connection:close()`). Ein Download (Login → Sheet → Frames) kostet damit drei TLS-Handshakes, ein Upload mit anschließendem Abgleich vier.
- **Vor jedem Vorgang läuft ein neuer Login.** `ensurePairedAndLoggedIn` wird in jeder Kette aufgerufen; das Token aus `/login` wird nach dem Vorgang verworfen (Spec 014, Assumption „kein Token-Cache“). Jeder Login kostet ca. 0,25 s bcrypt auf dem Server plus eine Verbindung.
- **Das WLAN wird nicht vorgewärmt.** Laut SDK-Doku kann das Verbinden mit dem Access Point „upwards of 10 seconds“ dauern; ohne Vorwärmen fällt das in den ersten Request.
- **Es gibt keine Messung auf dem Gerät.** Die vorhandene Zeile `HTTP: … -> status (ms, bytes)` nennt weder Wiederverwendung noch die Summe eines Vorgangs und gibt volle Pfade (UUIDs) und an anderen Stellen die volle UID aus.
- **Kleinkram**: Antwort-Chunks werden per String-Verkettung gesammelt (quadratisch bei vielen Chunks).

## Clarifications

### Session 2026-11-29 (autonom getroffene Annahmen, kein Rückfrage-Blocker)

- Q: Wie lange gilt ein gemerktes Token? → A: **25 Minuten ab Empfang** (Backend-`SESSION_TIMEOUT` 1800 s minus 5 min Sicherheitsabstand). `expires_at` aus `/login` ist ein Zeitstempel `Y-m-d H:i:s` **ohne Zeitzone** in Serverzeit (`backend/includes/auth.php`); die Geräteuhr kann eine andere Zeitzone haben oder falsch gehen. Ein Vergleich mit der Geräteuhr wäre unzuverlässig. Gemessen wird daher relativ: Spielzeit (`getCurrentTimeMilliseconds`) **und** Wanduhr (`getSecondsSinceEpoch`, läuft auch im Ruhezustand weiter) müssen beide unter 25 min liegen. Liefert ein späterer Backend-Stand ein kürzeres Ablaufdatum, greift der 401-Pfad.
- Q: Wo liegt das Token? → A: **Nur im Speicher** von `SyncService` (Modul-Variable), nie in `sync/state`, nie in einer Datei. Ein Neustart der App verwirft es. Es ist an die UID gebunden; ein Zurücksetzen der Verknüpfung (Entwickler-Taste „0“) verwirft es.
- Q: Was passiert bei 401? → A: Das Token wird verworfen, das Gerät meldet sich **genau einmal** neu an und wiederholt **genau den** abgelehnten Request. Ein zweites 401 ist ein Fehler wie bisher. Das gilt für Upload (T022, Spec 004), Liste (`/sync/images`) und Download (Sheet/Frames). Beim Upload bleibt die Kette aus T022 unverändert: zweiter Versuch mit frischem Login.
- Q: Was ist ein „Vorgang“? → A: Ein Hintergrund-Job aus Spec 014: **upload**, **list** (Kurbel rückwärts), **refresh** (Abgleich), **download**. Die Entwickler-Trigger sind auch Jobs, zählen aber nicht zum Umfang.
- Q: Wie lange lebt eine wiederverwendete Verbindung? → A: Über alle Requests eines Jobs und weiter in den **direkt anschließenden** Job (z. B. Upload → Abgleich), solange die Queue nicht leer wird. Wird die Queue leer, wird die Verbindung geschlossen. Kein Offenhalten im Leerlauf (Strom, Serverlast, Leerlauf-Timeout des Servers).
- Q: Erlaubt das SDK das? → A: Ja, laut Inside Playdate: `http:setKeepAlive(flag)` existiert; `get()`/`query()`/`post()` öffnen die Verbindung nur, „if it’s not already open (e.g. from a previous request with keep-alive enabled)“; `close()`: „The connection may be used again for another request.“ Belege in research.md R2. Auf dem Gerät ist das noch unbestätigt; deshalb gibt es einen Schalter `SyncService.KEEP_ALIVE` und einen automatischen Rückfall.
- Q: Was, wenn die Wiederverwendung scheitert? → A: Hat der Server die Verbindung geschlossen (Callback `connectionClosed`), wird für den nächsten Request eine neue aufgebaut. Scheitert ein Request auf einer **wiederverwendeten** Verbindung ohne jede Antwort (Senden schlägt fehl oder kein Status), wird er **einmal** auf einer neuen Verbindung wiederholt. Das ist auch für `POST /upload` sicher, weil der Server bei gleicher `image_id` im Platz aktualisiert (Spec 004 R9, `UploadHandler::persistProject`).
- Q: Wann wird das WLAN vorgewärmt? → A: Beim Betreten des Auswahlscreens, **nur wenn verknüpft**. `playdate.network.setEnabled(true, callback)` wird nicht im Eingabe-Handler aufgerufen, sondern im nächsten `tick()` (aus `playdate.update`), und höchstens alle 20 s erneut. Das ist nicht blockierend; ein Fehler im Callback wird nur geloggt.
- Q: Erlaubnis-Dialog? → A: `setEnabled` fragt laut Doku **nicht** nach einer Erlaubnis; der Dialog „Netzwerkzugriff erlauben?“ hängt an `http.new`/`requestAccess` je Server und bleibt beim ersten Request (unverändert seit Spec 004). Vorwärmen ändert daran nichts.
- Q: Stromverbrauch? → A: Das System schaltet das WLAN nach **30 s Leerlauf** von selbst ab (SDK-Doku). Vorwärmen hält das Radio also höchstens ca. 30 s nach dem letzten Betreten an, und nur bei verknüpften Geräten, bei denen ohnehin direkt danach der Abgleich läuft. Ein explizites `setEnabled(false)` gibt es nicht (der Abgleich direkt danach braucht das WLAN ohnehin).
- Q: Wie sehen die Messzeilen aus? → A: Zwei Präfixe, beide beginnen mit `SYNC-`:
  - je Request: `SYNC-HTTP <METHOD> <pfad> status=<code|ERR> <ms>ms <bytes>B conn=new|reused`
  - je Vorgang: `SYNC-TIMING <vorgang>: total=<ms>ms requests=<N> connects=<M> login=cached|fresh|none relogin=<0|1> wifi=<ms>ms|pending|error|off ok=<true|false>`
  - Pfad-IDs (Segmente länger als 8 Zeichen, z. B. UUIDs) werden auf die ersten und letzten 4 Zeichen gekürzt (`aaaa..0142`).
  - `wifi` nennt, wie lange das letzte Vorwärmen bis zum Callback gebraucht hat; `pending`, wenn es beim Start des Vorgangs noch lief, `off`, wenn nicht vorgewärmt wurde.
- Q: Welche Geheimnisse dürfen nie ins Log? → A: **PIN** (wie Spec 014 FR-010), **Session-Token**, **UID** im Klartext. Die UID erscheint höchstens als `..` plus die letzten 4 Zeichen. Das betrifft auch bestehende Zeilen (QR, Pair, Auth, startSync, startDownload, Dev-Trigger 1, 2 und 4). Die **Anzeige** auf dem Display (Statuszeile, Code-Screen) bleibt vollständig, denn sie ist kein Log.
- Q: Bündel-Endpunkt und ETag? → A: **Nur vorbereitet** (User Story 2): Contract-Entwurf in `contracts/sync-bundle.md`, Phase in plan.md und tasks.md, kein Code, keine Backend-Änderung. Bedingung: Gebaut wird erst, wenn Gerätezahlen (SYNC-TIMING) zeigen, dass nach US1 der Download oder der Abgleich spürbar langsam bleibt, denn es braucht ein `deploy.sh` beim Nutzer.
- Q: Backend-Deploy für US1? → A: **Nein.** Alles läuft auf dem Gerät; der Server unterstützt keep-alive bereits (Messung).
- Q: buildNumber? → A: 45 → **46**.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sync spürbar schneller (Priority: P1)

Als Nutzer lade ich ein Bild hoch oder herunter bzw. lasse den Abgleich laufen, und der Vorgang ist nach deutlich kürzerer Zeit fertig als bisher, ohne dass sich die Bedienung ändert.

**Why this priority**: Das ist das gemeldete Problem; die Messung zeigt, dass Logins und Verbindungsaufbau den größten Teil der Zeit kosten.

**Independent Test**: Simulator oder Gerät, verknüpft: App starten (Abgleich), ein Bild hochladen, ein Server-Projekt herunterladen. In der Konsole steht je Vorgang eine `SYNC-TIMING`-Zeile; nach dem ersten Vorgang zeigen die folgenden `login=cached`, und innerhalb eines Vorgangs ist `connects` kleiner als `requests`.

**Acceptance Scenarios**:

1. **Given** ein gültiges Token liegt im Speicher, **When** ein Upload, Download oder Abgleich startet, **Then** gibt es keinen `/login`-Request.
2. **Given** kein Token oder ein Token älter als 25 min, **When** ein Vorgang startet, **Then** meldet sich das Gerät zuerst an und merkt sich das neue Token.
3. **Given** der Server lehnt ein gemerktes Token mit 401 ab, **When** das bei Upload, Liste oder Download passiert, **Then** meldet sich das Gerät genau einmal neu an und wiederholt den Request; der Nutzer sieht nur das Ergebnis.
4. **Given** auch der wiederholte Request liefert 401, **Then** endet der Vorgang mit der bisherigen Fehlermeldung (kein dritter Versuch).
5. **Given** ein Vorgang mit mehreren Requests, **When** das SDK keep-alive unterstützt, **Then** laufen alle Requests über eine Verbindung.
6. **Given** der Server hat die Verbindung geschlossen oder ein wiederverwendeter Request bekommt keine Antwort, **Then** wird eine neue Verbindung aufgebaut und der Request einmal wiederholt.
7. **Given** das Gerät ist verknüpft, **When** der Auswahlscreen betreten wird, **Then** wird das WLAN im Hintergrund eingeschaltet, ohne Wartezeit und ohne Dialog.
8. **Given** das Gerät ist nicht verknüpft, **When** der Auswahlscreen betreten wird, **Then** wird das WLAN nicht eingeschaltet.

---

### User Story 2 - Weniger Requests beim Download und Abgleich (Priority: P3, nur vorbereitet)

Als Nutzer bekomme ich ein Server-Projekt mit einer einzigen Anfrage, und der Abgleich überspringt unveränderte Projekte.

**Why this priority**: Nach US1 kostet ein Request auf einer offenen Verbindung ca. 0,02 s; Sheet und Frames getrennt zu holen kostet dann kaum noch etwas. Lohnt sich nur, wenn Gerätezahlen das Gegenteil zeigen. Braucht ein Backend-Deploy beim Nutzer.

**Independent Test**: (erst nach dem Bau) Download eines Server-Projekts zeigt `requests=2` (Login gecacht: 1) statt 3; ein Abgleich ohne Änderungen überträgt keine Liste.

**Acceptance Scenarios** (Entwurf, siehe `contracts/sync-bundle.md`):

1. **Given** `GET /sync/bundle/{id}`, **Then** liefert der Server Sheet und Frames in einer Antwort.
2. **Given** `GET /sync/images` mit `If-None-Match` und unveränderter Liste, **Then** antwortet der Server `304` ohne Body.

**Bedingung für den Bau**: SYNC-TIMING-Zeilen vom Gerät zeigen nach US1 für `download` oder `refresh` mehr als ca. 1 s `total` bei `login=cached`. Bis dahin: kein Code, keine Backend-Änderung.

---

### User Story 3 - Messbar und ohne Geheimnisse im Log (Priority: P1)

Als Entwickler bzw. Nutzer kann ich die Zeiten jedes Requests und jedes Vorgangs aus der Konsole lesen und weiterschicken, ohne dass PIN, Token oder UID darin stehen.

**Why this priority**: Ohne Gerätezahlen lässt sich weder die Wirkung von US1 belegen noch über US2 entscheiden. Die Zeilen sollen weitergegeben werden, also dürfen sie nichts Geheimes enthalten.

**Independent Test**: Simulator-Konsole bzw. Gerät per USB: alle Zeilen mit `SYNC-` sammeln. Je Request eine `SYNC-HTTP`-Zeile, je Vorgang eine `SYNC-TIMING`-Zeile. Weder PIN noch Token noch die volle UID kommen vor.

**Acceptance Scenarios**:

1. **Given** ein Request ist beendet (Erfolg oder Fehler), **Then** steht genau eine `SYNC-HTTP`-Zeile mit Methode, gekürztem Pfad, Status, Dauer, Bytes und `conn=new|reused` in der Konsole.
2. **Given** ein Vorgang ist beendet, **Then** steht genau eine `SYNC-TIMING`-Zeile mit Name, Gesamtdauer, Zahl der Requests und Verbindungen, Login-Art, Re-Login und WLAN-Zeit.
3. **Given** beliebige Sync-Pfade (Upload mit Re-Pair, 401-Retry, Liste, Download, Abgleich, Code-Screen, Entwickler-Trigger 1/2/4), **Then** enthält keine Log-Zeile PIN, Token oder volle UID; die UID höchstens als die letzten 4 Zeichen.

### Edge Cases

- App wird neu gestartet: Token weg, der erste Vorgang meldet sich an (`login=fresh`).
- Gerät war lange im Ruhezustand: Wanduhr zeigt > 25 min → frischer Login, auch wenn die Spielzeit weniger zeigt.
- Geräteuhr wird zurückgestellt: Spielzeit-Prüfung greift weiter; schlimmstenfalls 401 → ein Re-Login.
- UID wechselt (Entwickler-Taste „0“ und neuer Sync): Token gehört zur alten UID und wird nicht benutzt.
- Login schlägt fehl (404/400 → Re-Pair wie bisher, 429): kein Token gemerkt; Fehlermeldungen unverändert.
- Server antwortet auf der wiederverwendeten Verbindung mit `Connection: close`: nächster Request baut neu auf (`conn=new`).
- Request auf wiederverwendeter Verbindung scheitert und die neue Verbindung scheitert auch: normaler Netzwerkfehler wie bisher (`pendingUpload` beim Upload).
- Vorgang stürzt ab (`chain CRASHED`): Verbindung wird geschlossen, eine SYNC-TIMING-Zeile mit `ok=false` erscheint.
- `playdate.network.setEnabled` fehlt (ältere OS-Version): Vorwärmen entfällt still (`wifi=off`).
- Antwort ohne `Content-Length` auf keep-alive: Ende wird über `requestComplete` oder Vollständigkeit laut `getProgress()` erkannt; bleibt beides aus, greift der SDK-Timeout (Risiko, siehe research.md R3).
- Die Entwickler-Sonde gegen example.com (Taste „5“) nutzt nie eine wiederverwendete Backend-Verbindung.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Nach einem erfolgreichen Login MUSS das Session-Token im Speicher gemerkt werden, gebunden an die UID, gültig 25 min ab Empfang (Spielzeit und Wanduhr). Es DARF NICHT persistiert werden.
- **FR-002**: Upload, Liste, Download und Abgleich MÜSSEN ein gültiges gemerktes Token verwenden und DÜRFEN dann KEINEN `/login`-Request senden.
- **FR-003**: Ohne gültiges Token MUSS die bestehende Login-Kette (Login, bei 404/400 Re-Pair, Login) laufen; Fehlerbehandlung und Meldungen bleiben unverändert.
- **FR-004**: Liefert ein Request mit Token 401, MUSS das Token verworfen, genau einmal frisch angemeldet und der Request genau einmal wiederholt werden. Für den Upload bleibt T022 (Spec 004) gültig.
- **FR-005**: Ist `SyncService.KEEP_ALIVE` an, MÜSSEN alle Backend-Requests eines Vorgangs über eine Verbindung mit `setKeepAlive(true)` laufen; folgt direkt ein weiterer Job, DARF die Verbindung weiterverwendet werden; wird die Queue leer, MUSS sie geschlossen werden.
- **FR-006**: Hat der Server die Verbindung geschlossen, MUSS der nächste Request eine neue aufbauen. Scheitert ein Request auf einer wiederverwendeten Verbindung ohne Antwort, MUSS er einmal auf einer neuen Verbindung wiederholt werden.
- **FR-007**: Ist `KEEP_ALIVE` aus, MUSS das Verhalten von Spec 014 gelten (eine Verbindung je Request, danach schließen).
- **FR-008**: Beim Betreten des Auswahlscreens MUSS bei verknüpftem Gerät das WLAN über `playdate.network.setEnabled(true, callback)` vorgewärmt werden: aus dem Update-Kontext, nicht blockierend, höchstens alle 20 s, nur wenn die Funktion existiert.
- **FR-009**: Jeder Request MUSS genau eine Zeile `SYNC-HTTP <METHOD> <pfad> status=<code|ERR> <ms>ms <bytes>B conn=new|reused` ausgeben; lange Pfad-Segmente gekürzt.
- **FR-010**: Jeder Vorgang MUSS bei seinem Ende genau eine Zeile `SYNC-TIMING <vorgang>: total=… requests=… connects=… login=… relogin=… wifi=… ok=…` ausgeben.
- **FR-011**: Keine Log-Ausgabe DARF PIN, Session-Token oder die vollständige UID enthalten; die UID DARF höchstens mit ihren letzten 4 Zeichen erscheinen.
- **FR-012**: Antwort-Chunks MÜSSEN in einer Tabelle gesammelt und am Ende mit `table.concat` zusammengefügt werden.
- **FR-013**: Die Bedienung (Hintergrund-Jobs, Hinweise, Code-Screen, Abgleich) MUSS unverändert bleiben (Spec 014).
- **FR-014**: Das Backend bleibt für US1 unverändert, kein Deploy.
- **FR-015** (US2, vorbereitet): Contract-Entwurf für `GET /sync/bundle/{id}` und ETag/`If-None-Match` an `GET /sync/images`; Bau nur unter der Bedingung aus US2.
- **FR-016**: `Source/pdxinfo` buildNumber MUSS 46 sein; `STEUERUNG.md` nennt 46 und „bis Spec 017“.

### Key Entities

- **Session-Cache**: `{ token, uid, receivedMs, receivedEpoch }`, nur im Speicher.
- **Job-Verbindung**: die aktuell offene `playdate.network.http`-Verbindung zum Backend mit Merker „vom Server geschlossen“.
- **Vorgangs-Messung**: `{ name, startMs, requests, connects, login, relogin, wifi }` je Job.
- **WLAN-Vorwärmen**: `{ startedMs, doneMs, error }`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Ein Download eines Server-Projekts braucht bei gültigem Token **2 Requests statt 3** und **höchstens 1 neue Verbindung statt 3**.
- **SC-002**: Ein Upload mit anschließendem Abgleich braucht bei gültigem Token **2 Requests statt 4** und höchstens **1 Verbindung**.
- **SC-003**: Die Gesamtdauer eines Vorgangs auf dem Gerät sinkt gegenüber Build 45 messbar (Ziel: Download und Abgleich je unter 1 s bei aktivem WLAN); belegt durch SYNC-TIMING-Zeilen des Nutzers.
- **SC-004**: In keinem Testlauf erscheinen PIN, Token oder volle UID im Log (automatisch geprüft).
- **SC-005**: Alle bestehenden Headless-, PHP- und JS-Tests bleiben grün.

## Assumptions

- Der Server unterstützt keep-alive (Messung per curl vom Bau-Server; Apache-Standard).
- `SESSION_TIMEOUT` des Backends ist 1800 s (`backend/deploy.sh`); ein kürzerer Wert führt nur zu einem zusätzlichen Re-Login über 401.
- Das SDK verhält sich wie dokumentiert (research.md R2); auf dem Gerät unbestätigt, daher Schalter und Rückfall.
- `setEnabled` zeigt keinen Dialog und darf aus `playdate.update` heraus aufgerufen werden (Doku nennt keine Einschränkung; vorsichtshalber nicht aus Eingabe-Handlern).
- Die vollständige UID auf dem Display (Statuszeile, Code-Screen) bleibt; FR-011 betrifft nur Logs.
- Upload mit gleicher `image_id` ist serverseitig idempotent (Update-in-place), daher ist die Wiederholung nach Verbindungsfehler sicher.
- Kein neues Feld in `sync/state`, keine neue Abhängigkeit, keine UI-Änderung.
