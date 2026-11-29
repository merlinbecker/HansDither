# Quickstart / Validierung: Spec 017

## Automatisch (CI)

- Push auf `017-sync-beschleunigen` → `.github/workflows/ci.yml`: `lua5.4 tests/headless_tests.lua` endet mit „ALLE TESTS BESTANDEN“; PHP-Lint/-Tests und JS-Checks unverändert grün.
- `.github/workflows/pdx-build.yml` (Spec 016): `pdc`-Build mit buildNumber 46, Artefakt `HansDither-<sha>.pdx.zip`.
- Relevante Abschnitte: „Spec 017: …“ am Ende von `tests/headless_tests.lua`. Die älteren Abschnitte laufen mit `TOKEN_CACHE = false` und `KEEP_ALIVE = false` (Verhalten wie Spec 014).
- Lokal auf dem Bau-Server: kein Lua/PHP; `node --check` + `node backend/tests/dither_test.js`.

## Backend

Keine Änderung, kein Deploy.

## Konsolenzeilen holen (für den Nutzer)

Gesucht sind **alle Zeilen, die mit `SYNC-` beginnen** (`SYNC-HTTP` je Request, `SYNC-TIMING` je Vorgang, Format in `contracts/sync-timing.md`). Sie enthalten weder PIN noch Token noch die volle UID und dürfen weitergeschickt werden.

- **Simulator**: Menü *Window → Console*. Der Simulator kopiert die Ausgabe auch nach stdout; vom Terminal gestartet reicht `… | grep '^SYNC-'`.
- **Gerät**: Playdate per USB an den Rechner, entsperrt, Simulator offen. Laut Inside Playdate („print“): „Text output from `print()` will be displayed in the simulator’s console … in blue if it’s coming from a plugged-in Playdate device.“ Also: Spiel auf dem Gerät starten, Simulator-Konsole offen lassen, die blauen `SYNC-`-Zeilen kopieren.
- `pdutil` wird in der lokalen Doku nur erwähnt (`inside_playdate/4.3`), ein Mitlesen der Konsole damit ist dort nicht beschrieben. Belegt ist nur der Weg über die Simulator-Konsole; ihn bitte nutzen.

## Gerätetest-Checkliste

Vorbereitung: Build 46 (Titelbildschirm zeigt die Build-Zeile), Gerät verknüpft, WLAN konfiguriert, Simulator-Konsole offen (Gerät per USB) bzw. Simulator.

1. [ ] **Start, Abgleich**: App starten → Auswahlscreen. Konsole: `SYNC-HTTP POST /login … conn=new`, dann `SYNC-HTTP GET /sync/images … conn=reused`, dann `SYNC-TIMING refresh: … requests=2 connects=1 login=fresh …`. `wifi=` zeigt eine Zahl (oder `pending`).
2. [ ] **Upload**: Kurbel vorwärts auf einem Bild. `SYNC-TIMING upload: … requests=1 login=cached …`, direkt danach `SYNC-TIMING refresh: … requests=1 connects=0 login=cached …` (Verbindung übernommen).
3. [ ] **Download**: A auf einem grauen Server-Eintrag. `SYNC-TIMING download: … requests=2 connects≤1 login=cached …`; Bild erscheint wie bisher.
4. [ ] **Kurbel rückwärts**: Liste öffnet sich; `SYNC-TIMING list: … login=cached`; Auswahl lädt mit `download … login=cached`.
5. [ ] **Ruhezustand**: Gerät 30 min sperren, entsperren, Upload → `login=fresh` (Token abgelaufen), kein Fehler.
6. [ ] **Keine Geheimnisse**: In allen kopierten Zeilen kommt weder die PIN noch die volle ID (`pd-…`) vor; Entwickler-Taste „4“ im Simulator zeigt `uid=..xxxx pin=set`.
7. [ ] **Offline**: WLAN aus, Upload → Hinweis `Network error - try again later`, `SYNC-HTTP … status=ERR`, `SYNC-TIMING upload: … ok=false`; Bedienung frei.
8. [ ] **Vorwärmen**: verknüpft, App frisch starten: kein Dialog, keine Wartezeit; nicht verknüpft (Simulator-Taste „0“): `wifi=off` beim ersten Sync.
9. [ ] **Gefühlt**: Upload, Download und Abgleich sind spürbar schneller als Build 45; UI wie bisher (Fortschrittszeile, Hinweise, Code-Screen).
10. [ ] **Zurückschicken**: die `SYNC-`-Zeilen aus 1–4 und 7 kopieren und zurückmelden. Zeigt `conn=reused` keine Verbesserung (gleiche ms wie `new`) oder hängt ein Request lange, Rückmeldung — Notbremse `SyncService.KEEP_ALIVE = false`.
