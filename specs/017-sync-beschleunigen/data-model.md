# Data Model: Spec 017

Kein neues Persistenzformat. `sync/state` (Spec 004/012/014) bleibt feldgleich. Alles Neue liegt nur im Speicher von `SyncService`.

## 1. Session-Cache

| Feld | Inhalt |
|---|---|
| `token` | Session-Token aus `/login` (nie geloggt, nie gespeichert) |
| `uid` | UID, für die das Token gilt |
| `receivedMs` | `getCurrentTimeMilliseconds()` beim Empfang |
| `receivedEpoch` | `getSecondsSinceEpoch()` beim Empfang |

Gültig ⇔ `TOKEN_CACHE` an, `uid` gleich, `now - receivedMs < TOKEN_TTL_MS` und `epochNow - receivedEpoch < TOKEN_TTL_MS / 1000` (und beide ≥ 0). Verworfen bei 401, bei `devResetPairing`, bei UID-Wechsel (implizit) und nach Ablauf.

## 2. Job-Verbindung

| Feld | Inhalt |
|---|---|
| `conn` | offenes `playdate.network.http`-Objekt zum Backend |
| `closed` | true, sobald der Server geschlossen hat oder ein Fehler auftrat |

Übergänge: kein Objekt → `new` (connects + 1) → Request → (wiederverwendbar | `closed`) → … → Queue leer oder Absturz → `close()`, verworfen.

## 3. Vorgangs-Messung (je Job)

| Feld | Inhalt |
|---|---|
| `name` | `upload` \| `list` \| `refresh` \| `download` \| `dev` |
| `startMs` | Start des Jobs |
| `requests` | Zahl der HTTP-Requests |
| `connects` | Zahl neu aufgebauter Verbindungen |
| `login` | `none` (kein Token nötig), `cached`, `fresh` (mindestens ein `/login`) |
| `relogin` | 1, wenn nach 401 neu angemeldet wurde |
| `wifi` | Text aus dem WLAN-Vorwärmen beim Job-Start |

## 4. WLAN-Vorwärmen

| Feld | Inhalt |
|---|---|
| `wanted` | gesetzt in `prewarmWifi()`, abgearbeitet im nächsten `tick()` |
| `startedMs` / `doneMs` | Start und Callback |
| `error` | Fehlertext aus dem Callback oder nil |

Anzeige in SYNC-TIMING: `wifi=<doneMs-startedMs>ms` | `pending` | `error` | `off`.
