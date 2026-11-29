# Contract-Entwurf: Bündel-Download und ETag (Spec 017, User Story 2)

**Status**: Entwurf, **nicht gebaut**. Kein Code, keine Backend-Änderung in Spec 017.

**Bedingung für den Bau**: SYNC-TIMING-Zeilen vom Gerät (mit `login=cached` und überwiegend `conn=reused`) zeigen für `download` oder `refresh` weiterhin mehr als ca. 1 s `total`. Der Bau braucht ein `deploy.sh` beim Nutzer und eine eigene Spec bzw. Phase.

## SB-01 `GET /sync/bundle/{id}`

- Auth wie `/sync/sheet/{id}`: Header `X-Session-Token`; 401 ohne/abgelaufenes Token, 404 bei fremdem/unbekanntem Projekt.
- Antwort `200`, `Content-Type: application/octet-stream`, `Content-Length` gesetzt, Body:

```
"HDB1"                       4 Byte Magic
<uint32 LE sheetLength>      4 Byte
<sheet bytes>                sheetLength Byte (PDI wie /sync/sheet)
<frames JSON>                Rest (wie /sync/frames)
```

- Header `ETag: "<hash>"` (Hash wie in `/sync/images`).
- Gerät: Plausibilität wie bisher (Sheet beginnt mit `Playdate IMG`, Frames-JSON mit `frames`), dann `installDownloadedProject` unverändert.
- Rückfall: 404 auf `/sync/bundle` (altes Backend) → Sheet + Frames einzeln wie bisher.

**Alternative**: JSON mit Base64-Sheet (einfacher, aber 33 % größer und Base64-Decode in Lua) — verworfen.

## SB-02 ETag an `GET /sync/images`

- Server berechnet `ETag: "<sha1 über id:hash aller Einträge, sortiert>"`.
- Gerät sendet beim Abgleich `If-None-Match: "<letzter ETag>"` (nur im Speicher).
- Unverändert → `304 Not Modified`, kein Body; Gerät behält `remoteList`.
- Verändert → `200` wie bisher mit neuem `ETag`.

## Erwarteter Gewinn (Schätzung aus der Messung)

| Vorgang | nach US1 | mit US2 |
|---|---|---|
| download | 2 Requests (sheet, frames) auf einer Verbindung, ca. +0,02 s | 1 Request |
| refresh | 1 Request, Liste ca. 1–2 KB | 1 Request, 304 ohne Body |

Der Gewinn ist klein, solange US1 auf dem Gerät greift; deshalb zurückgestellt.
