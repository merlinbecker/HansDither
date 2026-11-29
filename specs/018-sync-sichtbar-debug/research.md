# Research: Spec 018

## R1 — Liefert das SDK chunked sauber über keep-alive?

- Doku `setRequestCompleteCallback`: „called when all data for the request has been received (if the response contained a Content-Length header and the size is known) or the request times out.“ → Ohne `Content-Length` kein sicheres Ende außer Timeout bzw. Schließen.
- Ein Dekodieren von `Transfer-Encoding: chunked` ist in der Doku nicht erwähnt; `getProgress()` nennt nur „total bytes the server plans to send“.
- `getResponseHeaders()`: „Returns a table containing the key/value pairs in the HTTP response headers, or nil“ → damit lässt sich `Content-Length`/`Transfer-Encoding` prüfen.
- Messung: Apache antwortet bei keep-alive mit chunked; bis Spec 014 (ohne keep-alive) lief die Liste auf dem Gerät.
- **Decision**: Liste ohne keep-alive; keep-alive-Antwort ohne `Content-Length` → keep-alive für die Sitzung aus; zusätzlich Dekodierer und Ende-Erkennung, falls doch chunked ankommt. Alternativen: keep-alive ganz aus (verliert den Gewinn aus Spec 017 auch nach Backend-Fix), eigener HTTP-Client über `playdate.network.tcp` (zu groß).

## R2 — Backend `Content-Length`

- PHP setzt bei `echo` ohne Header keine Länge; Apache wählt bei keep-alive chunked. Mit `header('Content-Length: …')` bleibt keep-alive wirksam. Bei `zlib.output_compression` wäre die Länge falsch → dann nicht setzen. `mod_deflate` entfernt die Länge beim Komprimieren selbst; das Gerät sendet kein `Accept-Encoding`.

## R3 — Zugang zur Debug-Ansicht

- SDK: höchstens 3 eigene Menüeinträge, belegt („sync code“, „copy image“, „delete image“).
- Optionen: Tastenkombination im Raster (kollidiert mit Navigation, schwer auffindbar), Kurbel-Geste (belegt durch Upload/Download), **A im Code-Screen** (A ist dort bisher ohne Funktion, Screen ist schon ein Sync-Ort). → Gewählt: A im Code-Screen.

## R4 — Uhrzeit

- `playdate.getTime()` liefert eine Tabelle mit `hour`, `minute`, `second` (lokale Zeit). Fehlt sie, zeigt die Ansicht „--:--:--“.
