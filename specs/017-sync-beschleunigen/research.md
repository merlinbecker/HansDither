# Research: Spec 017 — Sync beschleunigen

Quelle der SDK-Aussagen: lokale Kopie der offiziellen Doku `inside_playdate/Inside Playdate.md`, Kapitel 7.24 „Networking“ (Zeilen ca. 5577–5730), entspricht https://sdk.play.date/inside-playdate/#M-network. Zitate wörtlich.

## R1 — Wo geht die Zeit hin?

- **Befund**: Messung vom Server (curl, Ablauf wie Gerät): Login 0,34–0,46 s (0,25 s bcrypt), Upload 0,39 s, Liste/Sheet/Frames je ca. 0,12–0,13 s; davon je ca. 0,1 s TLS-Aufbau. Auf derselben Verbindung (keep-alive) 0,02 s je Anfrage.
- **Code**: `httpAndWait` erzeugt je Request `playdate.network.http.new(...)` und ruft danach `connection:close()`; jede Kette beginnt mit `ensurePairedAndLoggedIn` → `/login`.
- **Decision**: Logins einsparen (Token-Cache) und Verbindungen wiederverwenden. Beides auf dem Gerät, kein Backend.

## R2 — Kann `playdate.network.http` eine Verbindung wiederverwenden? (Beleg)

- `playdate.network.http:setKeepAlive(flag)`: „If `flag` is true, this causes the HTTP request to include a *Connection: keep-alive* header.“ → **Die Funktion existiert.**
- `playdate.network.http:get(path, [headers])`: „Opens the connection to the server if it’s not already open (e.g. from a previous request with the given path …“; `query(path, [headers], data)`: „Opens the connection to the server if it’s not already open (e.g. from a previous request with keep-alive enabled) and sends the given request …“; `post` ist „Equivalent to calling `query()` with *method* equal to `POST`.“ → **Ein weiterer get/post auf demselben Objekt ist vorgesehen**, und die offene Verbindung wird dann genutzt.
- `setHeadersReadCallback`: „… and `get()`/`post()` can queue another request if `connection:setKeepAlive(true)` was set.“ → Ein Folge-Request ist schon ab dem Header-Callback erlaubt, also erst recht nach `requestComplete`.
- `playdate.network.http:close()`: „Closes the HTTP connection. The connection may be used again for another request.“ → Selbst nach `close()` darf das Objekt erneut `get`/`post` aufrufen (dann mit neuem Aufbau).
- `setConnectionClosedCallback`: „Sets a function to be called when the server has closed the connection.“ → Erkennung, wenn der Server die keep-alive-Verbindung beendet.
- Kapitel-Einleitung: „Up to four simultaneous connections are possible.“ → Eine offene Verbindung je Job ist unkritisch.
- **Decision**: Eine Verbindung je Job (`jobConn`), `setKeepAlive(true)`, Callbacks je Request neu setzen, `connectionClosed` markiert die Verbindung als unbrauchbar. Weitergabe an den direkt folgenden Job; Schließen, wenn die Queue leer ist.
- **Rückfall**: Schalter `SyncService.KEEP_ALIVE` (Standard an). Fehlt `setKeepAlive` zur Laufzeit (`type(...) ~= "function"`), oder scheitert ein Request auf einer wiederverwendeten Verbindung ohne Antwort, wird die Verbindung verworfen und der Request einmal auf einer neuen wiederholt. Bei aus: Verhalten Spec 014.
- **Unbestätigt**: Ob das Gerät die Verbindung tatsächlich offen hält, zeigt erst `conn=reused` mit kleiner Dauer in den SYNC-HTTP-Zeilen (quickstart.md). Die Doku sagt nichts über Chunked-Antworten.
- **Alternatives considered**: mehrere parallele Verbindungen (nichts gewonnen, Jobs laufen nacheinander); Verbindung im Leerlauf offen halten (Strom, Server-Leerlauf-Timeout, Fehlerfälle) — verworfen.

## R3 — Ende einer Antwort auf einer keep-alive-Verbindung

- Doku `setRequestCompleteCallback`: „called when all data for the request has been received (if the response contained a Content-Length header and the size is known) or the request times out.“ Ohne `Content-Length` kann das Ende auf einer offen gehaltenen Verbindung erst mit dem Timeout kommen.
- `getProgress()`: „Returns two values: the number of bytes already read from the connection and the total bytes the server plans to send.“
- Backend: Download-Endpunkte setzen `Content-Length` (`backend/includes/sync_api.php`, `download.php`); JSON-Antworten (Login, Liste, Upload) sind klein und laufen unter PHP-Output-Buffering, Apache setzt dann in der Regel `Content-Length` (curl-Messung bestätigt keep-alive).
- **Decision**: Zusätzlich zum Callback gilt eine Antwort als vollständig, wenn `getProgress()` eine bekannte Gesamtgröße > 0 meldet und so viele Bytes gelesen sind. Bleibt beides aus, greift wie bisher der SDK-Timeout bzw. `connectionClosed`. Risiko R-50 in arc42 Kap. 11; Notbremse `KEEP_ALIVE = false`.

## R4 — `playdate.network.setEnabled` (Beleg)

- Doku: „Playdate will connect to the configured access point automatically as needed and turn off the wifi radio after a 30 second idle timeout. This function allows a game to start connecting to the access point sooner, since that can take upwards of 10 seconds, or turn off wifi as soon as it’s no longer needed instead of waiting 30 seconds. If `flag` is true, a callback function can be provided to check for an error connecting to the access point; the argument passed to the callback is a string describing the error, or nil if no error occurred.“ → **Existiert**, nicht blockierend (Callback), meldet Fehler als String.
- **Erlaubnis-Dialog**: Die Doku nennt den Dialog nur bei `http.new` („If the user has not yet given permission … the game is paused while the system asks …“) und `requestAccess`, nicht bei `setEnabled`. Annahme: kein Dialog beim Vorwärmen. Der Dialog bleibt beim ersten Request je Server (wie seit Spec 004).
- **Aufrufkontext**: Für `http.new` gilt „cannot be called at load time or from an input handler“. Für `setEnabled` steht das nicht; vorsichtshalber wird es nicht in `entered()` (kann aus einem Eingabe-Handler kommen), sondern im nächsten `tick()` aus `playdate.update` aufgerufen.
- **Strom**: Das Radio geht nach 30 s Leerlauf von selbst aus. Vorwärmen nur bei verknüpftem Gerät, höchstens alle 20 s; der Abgleich beim Betreten nutzt das WLAN ohnehin. Kein `setEnabled(false)`: würde den direkt folgenden Abgleich bzw. einen Upload kurz danach wieder verlangsamen.
- `getStatus()` (kStatusConnected …) wird nicht gebraucht; die Messung nutzt die Callback-Dauer.

## R5 — Token-Lebensdauer

- Backend: `Auth::login` setzt `expires_at = date('Y-m-d H:i:s', time() + SESSION_TIMEOUT)`, `SESSION_TIMEOUT = 1800` (`backend/deploy.sh`), Prüfung `expires_at > NOW()` in der Datenbank. Der Wert hat **keine Zeitzone** (Serverzeit).
- **Decision**: relative Gültigkeit `TOKEN_TTL_MS = 25 min` (30 min minus 5 min Sicherheitsabstand), geprüft über Spielzeit **und** Wanduhr (`getCurrentTimeMilliseconds` läuft laut SDK nur, während das Spiel aktiv ist; `getSecondsSinceEpoch` deckt Ruhezustand ab). `expires_at` wird nicht ausgewertet.
- **Rationale**: Vergleich mit der Geräteuhr scheitert an Zeitzone/Uhrabweichung; 401 fängt jede Fehleinschätzung mit genau einem Re-Login ab.
- **Alternatives considered**: `expires_at` gegen den `Date`-Header der Antwort rechnen (Zeitzone weiterhin unbekannt); Token persistieren (unnötiges Risiko, Neustart ist selten) — verworfen.

## R6 — 401-Behandlung

- **Decision**: `withSession(uid, pin, fn)`: Token holen (Cache oder Login), `fn(token)`; liefert `fn` `token_expired`, Token verwerfen, frisch anmelden, `fn` genau einmal wiederholen. Liste und Download nutzen das; der Upload behält `uploadWithRetry` (T022) und holt im zweiten Versuch ein frisches Token (`forceFresh`).
- Picker-Token aus Spec 012 entfällt: der Download holt sich das Token aus dem Cache.

## R7 — Messausgabe und Geheimnisse

- **Decision**: `SYNC-HTTP` je Request (ersetzt die bisherigen Zeilen `HTTP: … ...` und `HTTP: … -> …`), `SYNC-TIMING` je Job aus dem Job-Runner (auch bei Absturz). Präfix ohne `[Sync] `, damit `grep '^SYNC-'` reicht. Pfade: Segmente > 8 Zeichen → erste 4 + `..` + letzte 4.
- Geheimnisse: `maskUid(uid)` → `..` + letzte 4 Zeichen; alle bisherigen `uid=%s`-Logs (QR, Pair, Auth, startSync, startDownload, Dev 1/2/4) umgestellt. Token wurde schon bisher nicht geloggt; der Multipart-Body (enthält Token) wird nie geloggt. Test fängt `print` über alle Pfade ab und sucht PIN, Token, volle UID und die 16 Hex-Zeichen der UID.

## R8 — Kleinkram

- Chunks in `chunks[#chunks + 1]`, am Ende `table.concat(chunks)`. Bytes für die Messzeile ergeben sich daraus.

## R9 — US2 vorbereitet, nicht gebaut

- Nach US1 kostet ein zusätzlicher Request auf der offenen Verbindung ca. 0,02 s (Messung). Ein Bündel spart beim Download einen Request (≈ 0,02 s), ETag beim Abgleich die Liste (≈ 1–2 KB). Beides braucht ein Backend-Deploy (`deploy.sh` beim Nutzer).
- **Decision**: Contract-Entwurf `contracts/sync-bundle.md`; Bau erst, wenn SYNC-TIMING vom Gerät mit `login=cached` und `conn=reused` noch > 1 s für `download` oder `refresh` zeigt.
