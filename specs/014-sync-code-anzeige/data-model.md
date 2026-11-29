# Data Model: Spec 014

Kein neues Persistenzformat. `sync/state` (Spec 004/012) bleibt feldgleich.

## 1. `sync/state` (unverändert, gelesen)

| Feld | Bedeutung | Nutzung in Spec 014 |
|---|---|---|
| `uid` | Geräte-ID `pd-` + 16 Hex | Statuszeile, Code-Screen, QR |
| `pin` | 4 Ziffern | nur Code-Screen (nie Log) |
| `paired` | mind. ein erfolgreicher Login | „verknüpft“ (mit `uid`) |
| `images[id]` | `{ hash, lastEdited }` letzter Sync | Kennzeichnung |
| `crankUsed`, `pendingUpload` | unverändert | — |

## 2. Abgeleitet / nur im Speicher (`SyncService`)

| Name | Inhalt |
|---|---|
| `remoteList` | letzte Antwort von `GET /sync/images` (Array) oder nil |
| `lastRefreshMs` | Zeitpunkt des letzten Abgleich-Starts (Drossel 60 s) |
| `stateVersion` | Zähler; +1 bei geladener Liste und jedem `recordSync` |
| `jobQueue`, `operation`, `jobLabel`, `jobKey` | Hintergrund-Jobs |
| `resultModalKind` | `upload` \| `code` \| `unlinked` |

## 3. Kennzeichnung `localSyncStatus(id, lastEdited)`

```
nicht verknuepft                         -> nil
record == nil und kein Server-Eintrag    -> localOnly
Liste geladen, kein Server-Eintrag       -> localOnly
Server-Eintrag und (record == nil oder record.hash ~= remote.hash) -> serverNewer
record.lastEdited ~= lastEdited          -> changed
sonst                                    -> synced
```

Server-Eintrag eines lokalen Bildes = Eintrag, dessen `client_image_id` (sonst `name`) nach `sanitizeName` gleich der lokalen ID ist (wie Spec 012).

## 4. Raster-Eintrag (SelectionRoom)

| `kind` | Felder | Herkunft |
|---|---|---|
| `image` | id, name, frameCount, lastEdited, **syncStatus** | lokaler Index |
| `remote` | id (lokale Ziel-ID), name, remote | `getRemoteOnlyProjects()` |
| `new` | — | immer letzter Eintrag |
