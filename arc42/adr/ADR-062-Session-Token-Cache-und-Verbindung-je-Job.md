# ADR-062: Session-Token im Speicher, eine Verbindung je Sync-Job (keep-alive)

## Status
✅ **Umgesetzt** (Spec 017) — `Source/SyncService.lua` (`acquireToken`,
`withSession`, `httpAndWait`/`requestOnce`, `closeJobConnection`). Auf dem
Gerät noch unbestätigt (Gerätetest `specs/017-sync-beschleunigen/quickstart.md`).

## Kontext
Messung vom Bau-Server (curl, Ablauf wie Gerät): Login 0,34–0,46 s (davon
0,25 s bcrypt), sonstige Requests 0,12–0,39 s, davon je ca. 0,1 s für eine
neue TLS-Verbindung; auf einer offenen Verbindung 0,02 s je Anfrage. Das Gerät
meldete sich vor jedem Job neu an (R-43) und baute je Request eine neue
Verbindung auf. Ein Download kostete so drei Handshakes und einen bcrypt-Login.

## Entscheidung
- **Token-Cache**: Das Session-Token aus `/login` wird nur im Speicher
  gehalten, an die UID gebunden, 25 min ab Empfang (Backend `SESSION_TIMEOUT`
  1800 s minus 5 min). Geprüft über Spielzeit und Wanduhr. `expires_at` wird
  nicht ausgewertet (Serverzeit ohne Zeitzone). Bei 401 wird das Token
  verworfen, genau einmal frisch angemeldet und der Request genau einmal
  wiederholt (`withSession`; Upload weiter über `uploadWithRetry`, T022).
- **Verbindung je Job**: Mit `SyncService.KEEP_ALIVE` laufen alle
  Backend-Requests eines Jobs über ein `playdate.network.http`-Objekt mit
  `setKeepAlive(true)`. Folgt direkt ein Job (z. B. Abgleich nach Upload), wird
  die Verbindung übernommen; ist die Queue leer, wird sie geschlossen. Meldet
  `connectionClosed`, baut der nächste Request neu auf; scheitert ein Request
  auf einer wiederverwendeten Verbindung ohne Antwort, wird er genau einmal auf
  einer neuen wiederholt. Antwortende auch über `getProgress()`.
- **Schalter** `TOKEN_CACHE`, `KEEP_ALIVE` (Standard an) als Notbremse; aus =
  Verhalten von Spec 014.

## Begründung
SDK-Belege (Inside Playdate 7.24): `setKeepAlive` existiert; `get()`/`query()`
öffnen die Verbindung nur, „if it’s not already open (e.g. from a previous
request with keep-alive enabled)“; `close()`: „The connection may be used
again for another request.“ Beides spart die teuersten Anteile ohne
Backend-Änderung. Upload ist serverseitig idempotent (Update-in-place per
`image_id`), die Wiederholung ist sicher.

## Alternativen
- Token persistieren — unnötiges Risiko, App-Neustarts sind selten.
- `expires_at` gegen Geräte- oder `Date`-Zeit rechnen — Zeitzone unbekannt.
- Verbindung im Leerlauf offen halten oder Pool — Strom, Server-Timeout, mehr Fehlerfälle.
- Bündel-Endpunkt `/sync/bundle/{id}` und ETag (Spec 017 US2) — braucht Deploy,
  Gewinn nach dieser Entscheidung klein; zurückgestellt bis Gerätezahlen.

## Konsequenzen
- Download mit gültigem Token: 2 Requests / 1 Verbindung statt 3 / 3; Upload
  plus Abgleich: 2 / 1 statt 4 / 4.
- Ein Token liegt bis zu 25 min im RAM (nie in Datei oder Log).
- R-43 erledigt; neue Risiken R-49 (keep-alive auf dem Gerät unbestätigt),
  R-50 (Antwortende ohne Content-Length), R-51 (relative Token-Lebensdauer).
