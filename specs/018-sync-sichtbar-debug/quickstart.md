# Quickstart: Spec 018 prüfen

## Automatisch (CI)

- `lua5.4 tests/headless_tests.lua` → endet mit `ALLE TESTS BESTANDEN` (Abschnitte „Spec 018: …“, u. a. Regressionstest mit der gemessenen chunked-Antwort).
- `php backend/tests/run_tests.php` (Content-Length an JSON).
- Workflow „Playdate build“ → Artefakt mit `HansDither.pdx` (buildNumber 47).

## Gerätetest (Nutzer)

Vorbereitung: Build 47 per Sideload aus dem neuesten Artefakt. Gerät verknüpft, Server hat für die UID „pocket-tilemap“, „service-manager“, „csm-demo-1“. Backend zunächst **ohne** Deploy.

1. App starten, in den Auswahlscreen. Innerhalb weniger Sekunden erscheinen die Server-only-Projekte als graue Kreise mit Pfeil vor „+ New Image“ (Namenszeile `pocket-tilemap (on server, A: download)`).
2. Systemmenü → **sync code** → **A**: Debug-Ansicht. Erwartet: `linked: yes   id: ..xxxx`, `last: refresh HH:MM:SS ok`, `server 3  server-only …`, `keep-alive: off` (ohne Deploy), darunter `SYNC-HTTP GET /sync/images status=200 …`. Kein PIN, kein Token, keine volle ID. D-Pad/Kurbel scrollen, **B** schließt.
3. Auf „pocket-tilemap“ **A**: Download im Hintergrund, danach normales Bild.
4. WLAN am Router trennen, Auswahlscreen neu betreten: kein Hinweis; Debug-Ansicht zeigt `FAIL network`. WLAN wieder an, erneut betreten: Abgleich läuft sofort.
5. Optional nach `backend/deploy.sh`: App neu starten, Debug-Ansicht zeigt `keep-alive: on`; ein Upload mit Abgleich zeigt bei Login/Upload `conn=reused`.
6. Bei Problemen: Debug-Ansicht abfotografieren oder die `SYNC-`-Zeilen aus der Konsole schicken.
