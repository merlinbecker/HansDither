# Feature Specification: Geräte-ID, Sync-Code und Sync im Hintergrund

**Feature Branch**: `014-sync-code-anzeige` (von `main`, PR nach `main`)

**Created**: 2026-11-29

**Status**: Implemented (Gerätetest durch den Nutzer ausstehend, siehe quickstart.md)

**Input**: Wunsch des Nutzers nach dem ersten Gerätetest (Backend ist deployed, Upload/Download/Tilemap laufen): „Ich sehe auf dem Gerät nicht, wie ich mit hans-dither.de verknüpft bin. (1) Im Projektauswahlscreen dauerhaft die eigene ID/UID sichtbar, damit ich weiß, wohin ich im Web muss. (2) Im Pause-Menü (System-Menü) des Startscreens bzw. über einen eigenen Menüeintrag ‚Sync-Code‘ jederzeit den QR-Code mit URL und PIN aufrufbar, nicht nur direkt nach einem Upload. Schließen mit B.“ Sicherheitsvorgabe: Die PIN wird nur auf dem Gerät angezeigt und niemals geloggt.

**Ergänzung des Nutzers (gleicher Tag, in diese Spec aufgenommen)**: „(1) Upload und Download laufen im Hintergrund und blockieren die Bedienung nicht: kein modaler Spinner, Fortschritt dezent, Weiterarbeiten möglich, Fehler als Hinweis. (2) Hintergrund-Abgleich: Sobald das Gerät verknüpft ist, regelmäßig Abgleich lokal/Server (beim Start, beim Betreten des Startscreens, nach jedem Sync). (3) Projektauswahlscreen: Projekte nur auf dem Server erscheinen ausgegraut mit Download-Symbol; Auswählen startet Download im Hintergrund. Zusätzlich Kennzeichnung ‚nur lokal, noch nicht hochgeladen‘ und ‚geändert‘. (4) Ehrlicher Befund: Reicht `sync/state` aus Spec 012 dafür? Laufen die HTTP-Aufrufe asynchron oder blockieren sie? Was blockiert, beheben. Backend-Änderungen nur, wenn nötig.“

## Befund (Punkt 4 der Ergänzung)

- **HTTP blockiert nicht.** `playdate.network.http` wird callback-getrieben genutzt (`setRequestCallback`/`setRequestCompleteCallback`); `httpAndWait` wartet in einer Coroutine mit `coroutine.yield()` pro Frame, nie per blockierendem `read()`. Ein Frame kostet während des Wartens nur ein `coroutine.resume`.
- **Blockiert hat die Bedienung, nicht das Netzwerk.** Bis Spec 013 (a) zeichnete jeder Sync-Vorgang das modale Vollbild-Overlay `loadingBar`, (b) behandelte der Auswahlscreen `SyncService:isBusy()` wie ein Modal (alle Tasten und die Kurbel gesperrt), (c) trieb nur `SelectionRoom:update()` die Coroutine an — wer in den Editor ging, fror den Vorgang ein, (d) folgte auf jeden Erfolg ein modaler Ergebnis-Screen. Alle vier Punkte werden behoben.
- **Kurze synchrone Stücke bleiben**: Lesen der Bilddateien vor dem Upload, Prüfladen und Schreiben eines heruntergeladenen Projekts (`runLoad`, Vorschau, Index) laufen jeweils in einem Frame. Das ist einmalig pro Bild und dauert auf dem Gerät Bruchteile einer Sekunde; ein Zerlegen über Frames lohnt nicht (Assumption, R2). Der System-Dialog „Netzwerkzugriff erlauben?“ beim allerersten Zugriff ist vom Betriebssystem vorgegeben und bleibt modal.
- **`sync/state` reicht – mit einer Ergänzung im Speicher.** Für „nur lokal“ und „geändert“ genügen die Sync-Records (`images[id] = { hash, lastEdited }`) zusammen mit `lastEdited` aus dem lokalen Index. Für „nur auf dem Server“ und „Server neuer“ braucht es die Server-Liste (`GET /sync/images`); sie wird **nur im Speicher** gehalten (nicht persistiert) und beim Start, beim Betreten des Auswahlscreens (gedrosselt) und nach jedem Sync neu geladen. Kein neues Feld in `sync/state`.
- **Backend: keine Änderung nötig.** `GET /sync/images` liefert bereits `id`, `client_image_id`, `name`, `hash`, `last_edited`; Download über `/sync/sheet/{id}` und `/sync/frames/{id}` (Spec 012). Kein Deploy.

## Clarifications

### Session 2026-11-29 (autonom getroffene Annahmen, kein Rückfrage-Blocker)

- Q: Welcher Screen ist der „Projektauswahlscreen (Startscreen)“? → A: Der **Auswahlscreen** (`SelectionRoom`, 3×3-Kreisraster, Spec 002) — dort entscheidet der Nutzer, was er öffnet, hochlädt oder herunterlädt. Der vorgeschaltete Titelbildschirm (`TitleRoom`) ist nur ein Splash und bleibt unverändert.
- Q: Wo und wie erscheint die ID? → A: In der bestehenden **Statuszeile unten rechts** (Spec 004 FR-012), die bisher „linked to www.hans-dither.de“ bzw. „not linked yet“ zeigt. Ist das Gerät verknüpft, steht dort künftig **`ID pd-xxxxxxxxxxxxxxxx`** (die vollständige UID, 19 Zeichen). Sie ist immer sichtbar, solange kein Vollbild-Overlay, Dialog oder die Tastatur sie verdeckt. Kurzzeitige Meldungen (z. B. „Network error …“) verdrängen sie wie bisher für wenige Sekunden.
- Q: Warum die vollständige UID und nicht gekürzt? → A: Auf hans-dither.de kann man die UID auf der Startseite **eintippen** (Feld „Playdate UID“). Eine gekürzte ID wäre dort nutzlos.
- Q: Was steht da, solange es keine Verknüpfung gibt? → A: **`not linked yet`** — wie bisher. Das gilt auch, wenn bereits lokal eine UID erzeugt wurde, die Anmeldung beim Backend aber noch nie geklappt hat (z. B. Netzwerkfehler beim ersten Upload): Eine UID, die das Backend nicht kennt, führt im Web ins Leere und würde in die Irre führen. „Verknüpft“ heißt: mindestens ein Login beim Backend war erfolgreich (`paired = true` in `sync/state`, gesetzt durch Upload oder Download).
- Q: Wird eine UID erzeugt, nur um sie anzuzeigen? → A: **Nein.** UID und PIN entstehen wie bisher erst beim ersten Sync-Versuch (Spec 004 FR-001/FR-004). Weder die Statuszeile noch der Sync-Code-Screen legen Zustand an.
- Q: Wie ruft man den Sync-Code auf? → A: Über einen eigenen Eintrag **„sync code“** im Systemmenü (⊞-Taste) des Auswahlscreens. Das Playdate-SDK erlaubt höchstens **drei** eigene Einträge, und alle drei sind belegt („new image“, „copy image“, „delete image“, Spec 002). **„new image“ entfällt**, weil es genau dasselbe tut wie A auf dem immer vorhandenen Eintrag „+ New Image“ im Raster. „copy image“ und „delete image“ sind nur über das Menü erreichbar und bleiben.
- Q: Was zeigt der Sync-Code-Screen? → A: Denselben Vollbild-Screen wie nach einem Upload (Spec 004 FR-003/FR-007a, gleicher QR-Code mit `https://www.hans-dither.de/?uid=<UID>`), nur mit anderer Überschrift: **„Sync code - PIN: NNNN“** statt „Uploaded! PIN: NNNN“. Zusätzlich zeigen **beide** Varianten jetzt die UID als Text (`ID: pd-…`) und den Hinweis „Scan or open hans-dither.de“, damit man auch ohne QR-Scanner im Web hinfindet.
- Q: Und wenn das Gerät noch nicht verknüpft ist? → A: Der Menüeintrag ist trotzdem da (das SDK kann Einträge nicht ausgrauen). Er öffnet einen Vollbild-Hinweis **„Not linked yet“** mit der Erklärung, dass der erste Upload (Kurbel vorwärts auf einem Bild) oder Download (Kurbel rückwärts) das Gerät verknüpft. Es wird **kein** QR-Code und **keine** PIN gezeigt und **kein** Netzwerkzugriff gestartet.
- Q: Wie schließt man? → A: Mit **B** (beide Varianten). A und das D-Pad sind wirkungslos, solange der Screen offen ist; die Kurbel löst darunter keine Sync-Geste aus.
- Q: Was passiert, wenn der Menüeintrag in einem ungünstigen Moment gewählt wird? → A: Ist die Download-Liste, ein Code-Screen, die Lösch-Bestätigung oder die Namenstastatur offen, **passiert nichts**. Ein laufender Hintergrund-Job hindert das Öffnen **nicht**.
- Q: Wie sieht „im Hintergrund“ konkret aus? → A: Kein Vollbild-Spinner mehr. Über der Statuszeile steht, solange ein Job läuft, eine dezente Zeile mit ASCII-Spinner, z. B. `/ uploading hero (+1)` (`+1` = ein weiterer Job wartet). Raster, Editor, Menü und Kurbel bleiben bedienbar. Jobs laufen nacheinander (Queue); derselbe Upload wird nicht doppelt eingereiht. Die Jobs laufen auch weiter, wenn der Nutzer in den Editor wechselt.
- Q: Was passiert nach einem Upload? → A: Ein Hinweis `Uploaded: <id>`. Nur wenn **dieser** Upload das Gerät erstmals verknüpft hat und der Auswahlscreen noch offen ist, erscheint wie bisher der Code-Screen (QR + ID + PIN) — der Nutzer muss die PIN ja einmal sehen.
- Q: Und nach einem Download? → A: Kein Ergebnis-Screen mehr, nur der Hinweis `Downloaded: <name>` bzw. `Downloaded as copy: <name>`; das Raster lädt neu und selektiert das Bild wie bisher.
- Q: Kurbel rückwärts (Download-Liste, Spec 012)? → A: Bleibt. Login und Liste laufen im Hintergrund; die Liste öffnet sich, sobald sie da ist — sofern der Nutzer noch im Auswahlscreen ist und nichts anderes offen hat. Sonst Hinweis `N new on server - crank back`. Die Liste selbst bleibt ein Modal (Auswahl durch den Nutzer, kein Warten).
- Q: Fehler? → A: Als kurzer Hinweis in der Statuszeile (wie bisher). Der Hinweis wird erst ab dem ersten Anzeigen gezählt, damit er nicht abläuft, während der Nutzer im Editor ist. Netzwerkfehler des **automatischen** Abgleichs bleiben still (offline beim Start ist normal), die zuletzt geladene Server-Liste bleibt stehen.
- Q: Wann wird abgeglichen? → A: Nur wenn verknüpft. Beim ersten Betreten des Auswahlscreens (= App-Start, der Titel ist nur ein Splash), bei jedem weiteren Betreten, aber höchstens alle **60 Sekunden**, und **immer** direkt nach einem erfolgreichen Upload oder Download. Kein Timer im Hintergrund (Akku, Last auf dem Server).
- Q: Wie erscheinen Server-Projekte? → A: Projekte, die auf dem Server, aber nicht lokal liegen, stehen im Raster **hinter** den lokalen Bildern und **vor** „+ New Image“: grau gerasterter Kreis mit Download-Pfeil, Namenszeile `<name> (on server, A: download)`. A startet den Download im Hintergrund. Kurbel vorwärts, „copy image“ und „delete image“ wirken dort nicht. Vorschaubilder vom Server gibt es nicht (kein Endpunkt; nicht nötig).
- Q: Welche Kennzeichnung bekommen lokale Bilder? → A: Nur wenn verknüpft, als kleine Plakette unten rechts am Kreis plus Zusatz in der Namenszeile: **nur lokal** (weiß, Pfeil hoch, `(not uploaded)`), **geändert** seit dem letzten Sync (schwarz, Pfeil hoch, `(changed)`), **Server neuer** (weiß, Pfeil runter, `(newer on server)`). Synchron: nichts. Nicht verknüpft: keine Kennzeichnung (sonst trüge jedes Bild eines Nutzers ohne Backend eine Plakette).
- Q: Was, wenn ein Download ein Bild ersetzen würde, das gerade im Editor offen ist? → A: Dann wird **immer** eine Kopie angelegt (wie bei ungesicherten Änderungen, Spec 012 FR-008), damit der Editor beim nächsten Speichern nichts überschreibt.
- Q: Ein lokal gelöschtes, aber hochgeladenes Bild? → A: Erscheint danach als Server-Projekt (ausgegraut) — es liegt ja noch auf dem Server. Löschen auf dem Server ist nicht Teil dieser Spec.
- Q: PIN und Logs? → A: Die PIN erscheint **ausschließlich** auf dem Display. Sie wird nie per `print` ausgegeben, in keine Logdatei geschrieben und in keinem Test ausgegeben. Dazu wird auch der bestehende Simulator-Entwickler-Trigger „4“ (Zustand ins Log) korrigiert, der bisher die PIN mit ins Simulator-Log schrieb — er nennt künftig nur noch, ob eine PIN gesetzt ist.
- Q: Pause-Bild (rechte Menühälfte) im Auswahlscreen? → A: Bleibt **ohne** Sync-Code. Die PIN soll nicht bei jedem Druck auf ⊞ für Umstehende sichtbar sein; der QR-Code erscheint nur nach bewusster Wahl von „sync code“.
- Q: Backend-Änderungen? → A: **Keine.** Die Startseite von hans-dither.de nimmt die UID schon heute als Formularfeld und als `?uid=` (QR) entgegen und leitet zu PIN-Login bzw. Pairing weiter (`backend/public/index.php`). Kein Deploy nötig.
- Q: buildNumber? → A: `Source/pdxinfo` stand bei 43, `STEUERUNG.md` nannte bereits 44 (Doku war voraus). Mit dieser Spec wird die buildNumber auf **45** gesetzt (Vorgabe des Nutzers), damit Build und Doku wieder übereinstimmen.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Eigene ID im Auswahlscreen sehen (Priority: P1)

Als Nutzer sehe ich im Auswahlscreen jederzeit, mit welcher ID mein Playdate bei hans-dither.de verknüpft ist, damit ich im Web meine Bilder finde.

**Why this priority**: Das ist das konkrete Problem aus dem Gerätetest — ohne ID weiß der Nutzer nicht, wohin er im Web muss.

**Independent Test**: Ein verknüpftes Gerät (mindestens ein erfolgreicher Upload) öffnet den Auswahlscreen → unten rechts steht `ID pd-…` mit genau der UID, die auch der QR-Code enthält. Auf einem frisch installierten Gerät steht `not linked yet`.

**Acceptance Scenarios**:

1. **Given** das Gerät ist verknüpft, **When** der Nutzer den Auswahlscreen betritt, **Then** steht unten rechts `ID <UID>` mit der vollständigen UID.
2. **Given** das Gerät ist verknüpft, **When** der Nutzer durch das Raster navigiert oder ein anderes Bild selektiert, **Then** bleibt die ID sichtbar.
3. **Given** das Gerät wurde noch nie verknüpft (keine UID oder nur eine lokal erzeugte UID ohne erfolgreichen Login), **When** der Nutzer den Auswahlscreen betritt, **Then** steht dort `not linked yet` und keine UID.
4. **Given** der erste Upload war gerade erfolgreich, **When** der Nutzer den Ergebnis-Screen mit B schließt, **Then** zeigt die Statuszeile sofort die ID.
5. **Given** eine kurzzeitige Meldung (z. B. Netzwerkfehler) wird angezeigt, **When** sie abläuft, **Then** erscheint wieder die ID bzw. `not linked yet`.

---

### User Story 2 - Sync-Code jederzeit aufrufen (Priority: P1)

Als Nutzer rufe ich im Auswahlscreen über das Systemmenü „sync code“ den QR-Code mit URL, ID und PIN auf, ohne erst ein Bild hochladen zu müssen, und schließe ihn mit B.

**Why this priority**: Die PIN ist der Schlüssel zur Web-Galerie; bisher sah man sie nur direkt nach einem Upload.

**Independent Test**: Verknüpftes Gerät → ⊞ → „sync code“ → Vollbild mit QR-Code, „Sync code - PIN: NNNN“, „ID: pd-…“, „Scan or open hans-dither.de“, „(B) close“. QR-Code mit dem Handy scannen → Login-Seite von hans-dither.de mit dieser UID; PIN eingeben → eigene Bilder. B → zurück zum Raster, Selektion unverändert.

**Acceptance Scenarios**:

1. **Given** der Auswahlscreen ist offen, **When** der Nutzer ⊞ drückt, **Then** stehen im Systemmenü „sync code“, „copy image“ und „delete image“ (in dieser Reihenfolge); „new image“ gibt es nicht mehr.
2. **Given** das Gerät ist verknüpft, **When** der Nutzer „sync code“ wählt, **Then** erscheint der Vollbild-Screen mit QR-Code (URL + UID), PIN, UID als Text und Web-Adresse.
3. **Given** der Sync-Code-Screen ist offen, **When** der Nutzer B drückt, **Then** schließt er sich und das Raster mit unveränderter Selektion ist wieder da.
4. **Given** der Sync-Code-Screen ist offen, **When** der Nutzer A, das D-Pad oder die Kurbel betätigt, **Then** passiert nichts (kein Editor, keine Navigation, kein Upload/Download).
5. **Given** das Gerät ist nicht verknüpft, **When** der Nutzer „sync code“ wählt, **Then** erscheint ein Vollbild-Hinweis „Not linked yet“ mit Erklärung, ohne QR-Code und ohne PIN; B schließt ihn; es wird nichts erzeugt und nichts übertragen.
6. **Given** ein Upload oder Download läuft bzw. ein Dialog, die Download-Liste, ein Ergebnis-Screen oder die Namenstastatur ist offen, **When** der Nutzer „sync code“ wählt, **Then** passiert nichts.

---

### User Story 3 - Upload-Ergebnis zeigt auch die ID (Priority: P2)

Als Nutzer sehe ich nach einem erfolgreichen Upload neben QR-Code und PIN auch meine ID und die Web-Adresse als Text.

**Why this priority**: Gleiche Information an beiden Stellen; wer keinen QR-Scanner zur Hand hat, tippt die ID im Web ein.

**Independent Test**: Bild hochladen (Kurbel vorwärts) → Ergebnis-Screen zeigt „Uploaded! PIN: NNNN“, „ID: pd-…“, „Scan or open hans-dither.de“, „(B) close“.

**Acceptance Scenarios**:

1. **Given** ein Upload war erfolgreich, **When** der Ergebnis-Screen erscheint, **Then** zeigt er QR-Code, „Uploaded! PIN: NNNN“, die UID als Text und die Web-Adresse.

---

### User Story 5 - Upload und Download im Hintergrund (Priority: P1)

Als Nutzer starte ich einen Upload (Kurbel vorwärts) oder Download und kann sofort weiter navigieren, ein Bild öffnen und malen. Den Fortschritt sehe ich dezent in einer Zeile, das Ergebnis als kurzen Hinweis.

**Why this priority**: Das modale Warten war nach dem Gerätetest der größte Bremsklotz.

**Independent Test**: Bild hochladen, sofort mit dem D-Pad weiterwandern und ein anderes Bild öffnen → der Editor öffnet sich, der Upload läuft weiter; zurück im Auswahlscreen steht `Uploaded: <id>`.

**Acceptance Scenarios**:

1. **Given** ein Upload läuft, **When** der Nutzer navigiert, A drückt oder das Menü öffnet, **Then** reagiert die App normal; es gibt kein Vollbild-Overlay.
2. **Given** ein Job läuft, **When** der Nutzer den Auswahlscreen ansieht, **Then** steht über der Statuszeile `<spinner> uploading <id>` bzw. `downloading <name>` / `checking server`, mit `(+N)` für wartende Jobs.
3. **Given** ein Upload läuft, **When** der Nutzer einen zweiten Upload oder die Download-Liste anstößt, **Then** wird der Job eingereiht; derselbe Upload wird nicht doppelt eingereiht (Hinweis `Already uploading <id>`).
4. **Given** ein Upload war erfolgreich und das Gerät war schon verknüpft, **Then** erscheint nur `Uploaded: <id>`; **Given** er hat das Gerät erstmals verknüpft und der Auswahlscreen ist offen, **Then** erscheint der Code-Screen.
5. **Given** ein Job schlägt fehl, **Then** erscheint der Fehler als Hinweis in der Statuszeile, auch wenn der Nutzer erst später aus dem Editor zurückkommt.

---

### User Story 6 - Abgleich und Server-Projekte im Auswahlscreen (Priority: P1)

Als verknüpfter Nutzer sehe ich im Auswahlscreen auch die Projekte, die nur auf dem Server liegen (ausgegraut mit Download-Symbol), und an meinen lokalen Bildern, ob sie noch nicht hochgeladen, geändert oder auf dem Server neuer sind.

**Why this priority**: Ohne Abgleich weiß der Nutzer nicht, was wo liegt; der Download über die Liste allein war umständlich.

**Independent Test**: Auf hans-dither.de ein Bild importieren, App neu starten → im Auswahlscreen erscheint es nach wenigen Sekunden ausgegraut mit Pfeil. A darauf → Hinweis `Downloaded: <name>`, der Eintrag wird ein normales Bild.

**Acceptance Scenarios**:

1. **Given** das Gerät ist verknüpft, **When** die App startet bzw. der Auswahlscreen betreten wird (höchstens alle 60 s) oder ein Sync fertig ist, **Then** wird die Server-Liste im Hintergrund geladen.
2. **Given** die Liste enthält Projekte ohne lokales Gegenstück, **Then** stehen sie ausgegraut mit Download-Pfeil vor „+ New Image“; die Selektion des Nutzers bleibt beim Neuaufbau erhalten.
3. **Given** ein Server-Projekt ist selektiert, **When** A gedrückt wird, **Then** startet sein Download im Hintergrund; danach ist es ein normales lokales Bild.
4. **Given** ein lokales Bild wurde nie hochgeladen / seit dem Sync geändert / ist auf dem Server neuer, **Then** trägt es die passende Plakette und den Zusatz in der Namenszeile.
5. **Given** das Gerät ist nicht verknüpft, **Then** gibt es weder Abgleich noch Plaketten noch Server-Einträge.
6. **Given** der Abgleich scheitert am Netzwerk, **Then** bleibt die zuletzt geladene Liste stehen, ohne Fehlermeldung.

---

### User Story 4 - PIN bleibt auf dem Gerät (Priority: P1)

Als Nutzer kann ich mich darauf verlassen, dass meine PIN nirgends außer auf dem Display erscheint.

**Why this priority**: Sicherheitsvorgabe; die PIN schützt die Web-Galerie.

**Independent Test**: Simulator: Sync-Code öffnen, Upload durchführen, Entwickler-Taste „4“ drücken → das Simulator-Log enthält an keiner Stelle die PIN.

**Acceptance Scenarios**:

1. **Given** eine PIN ist gesetzt, **When** Sync-Code geöffnet, gezeichnet und geschlossen wird, ein Upload/Download läuft oder der Entwickler-Trigger „4“ gedrückt wird, **Then** enthält keine Log-Ausgabe die PIN.

### Edge Cases

- Gerät verknüpft, aber die PIN fehlt in `sync/state` (z. B. manuell gelöschter Zustand): Sync-Code zeigt den Hinweis „Not linked yet“ statt eines Screens mit leerer PIN (es wird keine neue PIN erzeugt).
- QR-Code wird beim ersten Öffnen noch erzeugt (asynchron, Spec 004): Bis er fertig ist, steht „Generating QR code...“ an seiner Stelle; PIN, ID und Hinweise sind sofort lesbar.
- Sync-Code ist offen und der Nutzer öffnet erneut das Systemmenü und wählt „sync code“: bleibt einfach offen (keine Doppelung).
- Sync-Code ist offen, der Nutzer wählt im Systemmenü „copy image“ oder „delete image“: wirkungslos, solange der Screen offen ist (bestehende Regel für Sync-Modals).
- Nach „sync code“ und B kehrt eine eventuell vorher unvollständige Kurbelbewegung nicht zurück: der Kurbel-Akkumulator ist während des Screens gesperrt und danach leer.
- Lange Statusmeldungen (Netzwerkfehler etc.) haben weiter Vorrang vor der ID, aber nur für ihre Anzeigedauer.
- Der Ergebnis-Screen eines Downloads (Spec 012) bleibt unverändert.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Die Statuszeile des Auswahlscreens MUSS bei verknüpftem Gerät (`paired = true` und UID vorhanden) `ID <UID>` mit der vollständigen UID zeigen; sonst `not linked yet`.
- **FR-002**: Die Statuszeile MUSS immer gezeichnet werden, wenn das Raster sichtbar ist und kein Sync-Vollbild läuft (bestehende Bedingung, Spec 004); kurzzeitige Meldungen DÜRFEN sie für ihre Dauer ersetzen.
- **FR-003**: Weder Statuszeile noch Sync-Code DÜRFEN UID oder PIN erzeugen oder `sync/state` verändern.
- **FR-004**: Das Systemmenü des Auswahlscreens MUSS die Einträge „sync code“, „copy image“, „delete image“ enthalten (höchstens drei, SDK-Grenze); „new image“ entfällt (gleichwertig: A auf „+ New Image“).
- **FR-005**: „sync code“ MUSS bei verknüpftem Gerät mit vorhandener PIN den Vollbild-Code-Screen öffnen: QR-Code mit `https://www.hans-dither.de/?uid=<UID>` (gleiche Erzeugung und gleicher Cache wie Spec 004), Überschrift „Sync code - PIN: <PIN>“, Zeile „ID: <UID>“, Zeile „Scan or open hans-dither.de“, Zeile „(B) close“.
- **FR-006**: „sync code“ MUSS bei nicht verknüpftem Gerät (oder fehlender PIN) einen Vollbild-Hinweis „Not linked yet“ mit kurzer Erklärung und „(B) close“ öffnen; ohne QR-Code, ohne PIN, ohne Netzwerkzugriff.
- **FR-007**: „sync code“ DARF NICHTS tun, während ein Sync-Modal (Download-Liste, Code-Screen), die Lösch-Bestätigung oder die Namenstastatur offen ist; ein laufender Hintergrund-Job DARF das Öffnen NICHT verhindern.
- **FR-008**: Code-Screen und Hinweis MÜSSEN modal sein: B schließt; A, D-Pad und Kurbel DÜRFEN keine Aktion auslösen; nach dem Schließen MUSS der Auswahlscreen unverändert (gleiche Selektion) weiterlaufen.
- **FR-009**: Der Ergebnis-Screen nach erfolgreichem Upload MUSS dasselbe Layout wie FR-005 verwenden, mit Überschrift „Uploaded! PIN: <PIN>“.
- **FR-010**: Die PIN DARF NICHT über `print`, eine Logdatei oder Test-Ausgaben ausgegeben werden; das gilt für alle Codepfade inklusive der Simulator-Entwickler-Trigger.
- **FR-011**: Das Backend bleibt unverändert; die UID MUSS im Web sowohl über den QR-Code (`?uid=`) als auch durch Eintippen auf der Startseite nutzbar sein (bestehend).
- **FR-012**: `Source/pdxinfo` buildNumber MUSS 45 sein; `STEUERUNG.md` MUSS dieselbe Zahl und „bis Spec 014“ nennen.
- **FR-013**: Sync-Jobs (Upload, Liste, Download, Abgleich) DÜRFEN KEIN modales Warte-Overlay zeigen und DÜRFEN Tasten, Kurbel und Raumwechsel NICHT sperren; sie MÜSSEN auch außerhalb des Auswahlscreens weiterlaufen. Jobs laufen nacheinander (Queue); ein Upload desselben Bildes DARF NICHT doppelt eingereiht werden.
- **FR-014**: Während ein Job läuft, MUSS der Auswahlscreen eine dezente Fortschrittszeile (Spinner + Beschreibung + Anzahl wartender Jobs) zeigen.
- **FR-015**: Erfolge und Fehler MÜSSEN als kurzer Hinweis in der Statuszeile erscheinen; die Anzeigedauer MUSS erst beim ersten Anzeigen beginnen. Ein Vollbild nach einem Upload DARF NUR erscheinen, wenn dieser Upload das Gerät erstmals verknüpft hat und der Auswahlscreen aktiv ist. Nach einem Download DARF KEIN Ergebnis-Screen erscheinen.
- **FR-016**: Die Download-Liste (Kurbel rückwärts) MUSS sich nach dem Laden nur öffnen, wenn der Auswahlscreen aktiv und nichts anderes modal ist; sonst MUSS ein Hinweis `N new on server - crank back` erscheinen.
- **FR-017**: Ist das Gerät verknüpft, MUSS die Server-Liste im Hintergrund geladen werden: beim ersten Betreten des Auswahlscreens, bei jedem weiteren Betreten frühestens 60 s nach dem letzten Abgleich, und nach jedem erfolgreichen Upload/Download. Netzwerkfehler des Abgleichs MÜSSEN still bleiben; die letzte Liste bleibt gültig.
- **FR-018**: Server-Projekte ohne lokales Gegenstück MÜSSEN im Raster zwischen den lokalen Bildern und „+ New Image“ ausgegraut mit Download-Symbol erscheinen; A MUSS ihren Download im Hintergrund starten; Upload-Geste, Kopieren und Löschen DÜRFEN dort NICHT wirken. Beim Neuaufbau des Rasters MUSS die Selektion erhalten bleiben.
- **FR-019**: Lokale Bilder MÜSSEN bei Verknüpfung eine Kennzeichnung tragen: „nur lokal“ (kein Sync-Record und nicht auf dem Server), „geändert“ (`lastEdited` ≠ Sync-Record), „Server neuer“ (Server-Hash ≠ Sync-Record); synchron und unverknüpft: keine.
- **FR-020**: Ein Download DARF ein im Editor geöffnetes Bild NICHT ersetzen (dann Kopie).

### Key Entities

- **Verknüpfungszustand**: abgeleitet aus `sync/state` (Spec 004): `uid`, `pin`, `paired`. Verknüpft ⇔ `paired == true` und `uid` gesetzt. Unverändert persistiert, kein neues Feld.
- **Code-Screen**: modales Vollbild in `SyncService` mit drei Ausprägungen: `upload` (nach Upload), `code` (über Menü), `unlinked` (Hinweis).
- **Sync-Job**: ein Hintergrund-Vorgang (Upload, Liste, Download, Abgleich) mit Beschreibung und Kennung; höchstens einer läuft, weitere warten.
- **Server-Liste**: Ergebnis von `GET /sync/images`, nur im Speicher, Grundlage für Server-Einträge und Kennzeichnung.
- **Sync-Kennzeichnung**: abgeleiteter Zustand eines lokalen Bildes (`localOnly`, `changed`, `serverNewer`, `synced`).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Auf einem verknüpften Gerät ist die UID im Auswahlscreen ohne jede Eingabe ablesbar (0 Tastendrücke).
- **SC-002**: QR-Code, ID und PIN sind aus dem Auswahlscreen mit höchstens 3 Eingaben erreichbar (⊞, Eintrag wählen, A) und mit einer Eingabe (B) wieder geschlossen.
- **SC-003**: Die im Auswahlscreen, im Code-Screen und im QR-Code genannte UID ist in 100 % der Fälle identisch.
- **SC-004**: In keinem Testlauf und in keinem Log erscheint die PIN (automatisch geprüft für alle Sync-Codepfade der Headless-Tests).
- **SC-005**: Ein nicht verknüpftes Gerät bleibt nach Öffnen und Schließen von „sync code“ unverändert (kein neuer Zustand, kein Netzwerkzugriff).
- **SC-006**: Während eines Uploads oder Downloads reagiert der Auswahlscreen auf jede Eingabe im selben Frame wie ohne Job (0 gesperrte Eingaben).
- **SC-007**: Ein auf dem Server importiertes Bild erscheint nach dem Start der App ohne Nutzeraktion im Raster (sobald der Abgleich durch ist).

## Assumptions

- „Verknüpft“ wird ausschließlich lokal bestimmt (`paired` in `sync/state`); es gibt keine Online-Prüfung beim Anzeigen. Wird ein Gerät serverseitig gelöscht, zeigt es weiter seine ID (bestehendes Verhalten der Statuszeile).
- Ein Zurücksetzen der Verknüpfung oder ein PIN-Wechsel ist weiterhin nicht vorgesehen (Spec 004 FR-013, YAGNI).
- Die UID passt in Systemschrift in die Statuszeile unten rechts (kürzer als der bisherige Text „linked to www.hans-dither.de“).
- Das Systemmenü der anderen Räume bleibt unverändert; „sync code“ gibt es nur im Auswahlscreen.
- UI-Texte bleiben Englisch und ASCII (Constitution, Spec 012 R14), Doku Deutsch.
- Kein neues Dateiformat, keine neue Abhängigkeit, kein neues Feld in `sync/state`.
- Jeder Job meldet sich wie bisher neu an (`/login`, kein Token-Cache): ein kleiner Request; der Abgleich ist gedrosselt, das Backend räumt abgelaufene Sessions auf.
- Kurze synchrone Datei-Schritte (Lesen vor Upload, Prüfladen/Schreiben nach Download) bleiben in einem Frame (siehe Befund).
- Ein Abgleich-Timer, der auch ohne Raumwechsel regelmäßig lädt, ist bewusst nicht vorgesehen (Akku, Serverlast); „regelmäßig“ = bei den drei genannten Anlässen.
