# ADR-064: Antwortende ohne Content-Length robust erkennen, Liste ohne keep-alive, Debug-Ansicht

## Status
✅ **Umgesetzt** (Spec 018) — `SyncService` (`requestOnce`, `decodeChunked`,
`httpAndWait`, `safeDecode`, `refreshRemote`, `waitForWifiPrewarm`,
`getDebugLines`, `drawDebugView`), `SelectionRoom:handleCrank`; Backend
`SyncApi::json`/`emitJson`. Gerätetest offen.

## Kontext
Nach Spec 017 (keep-alive) erschienen Server-Projekte nicht mehr im
Auswahlscreen. Apache antwortet auf keep-alive-Anfragen an PHP ohne Länge mit
`Transfer-Encoding: chunked`. Laut SDK kommt `requestComplete` nur mit
`Content-Length` sicher, sonst erst beim Timeout; ein Dekodieren von chunked
ist nicht dokumentiert. Body mit Chunk-Rahmen oder spätes Ende ließen
`json.decode` scheitern; der Abgleich brach still ab (ein ungültiger
Login-Body galt als Netzwerkfehler). Ein Request konnte ohne Zeitgrenze
hängen. Für eine Fehlersuche am Gerät fehlte jede Anzeige.

## Entscheidung
- `GET /sync/images` läuft immer ohne keep-alive (Server beendet die Antwort
  durch Schließen, wie bis Spec 014 bewährt).
- Antwortet der Server auf keep-alive ohne `Content-Length`, wird die
  Verbindung nicht wiederverwendet und keep-alive bis zum App-Neustart
  abgeschaltet. Mit Länge (Backend-Fix) bleibt keep-alive wirksam.
- Ende-Erkennung zusätzlich: Abschluss-Chunk im Rohstrom; bei keep-alive ohne
  Länge 300 ms Ruhe + vollständiges JSON; harte Grenze 20 s (`timeout`).
- Chunk-Rahmen werden exakt dekodiert, nur ohne `Content-Length`.
- `json.decode` geschützt; Parse-Fehler, unerwartete Status und Timeouts
  sind beim automatischen Abgleich sichtbar; offline bleibt still, steht aber
  im Debug-Zustand. Abgleich wartet auf ein laufendes WLAN-Vorwärmen (max.
  10 s), Drossel wird nach Fehlern zurückgesetzt.
- Debug-Ansicht per **A im Code-Screen** (Systemmenü „sync code“): kein
  vierter Menüeintrag möglich, Raster-Tasten und Kurbel sind belegt.
- Backend setzt `Content-Length` an JSON-Antworten (nicht bei
  `zlib.output_compression`).

## Alternativen
- keep-alive ganz aus: einfacher, verliert aber auch nach dem Backend-Fix
  den Gewinn aus Spec 017.
- Eigener HTTP-Client über `playdate.network.tcp`: zu groß, TLS selbst.
- Nur Backend-Fix: Gerät hinge vom Deploy ab.

## Konsequenzen
- Gerät funktioniert ohne Deploy (dann ohne keep-alive, Verhalten wie
  Spec 014 plus Token-Cache); mit `backend/deploy.sh` wieder mit keep-alive.
- R-50 aktualisiert (Kap. 11).
