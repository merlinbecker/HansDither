# Quickstart: Spec 012 — Einspielen und Gerätetest

Auf dem Bau-Server gibt es kein Playdate-SDK. Automatisch geprüft sind: Headless-Tests (Lua 5.4), PHP-Lint + PHP-Tests (8.1/8.3), JS-Syntax + Dither-Tests — alles in der GitHub-CI. Der Rest ist Handarbeit beim Nutzer.

## 0. Bauen und einspielen

1. `Source/pdxinfo` steht auf `buildNumber=43` (Constitution V Gate 2). `pdc Source "Hans Dither.pdx"` muss fehlerfrei laufen.
2. Backend: `cd backend && ./deploy.sh` (erzeugt die neue `.htaccess` mit den Routen `/sync/*` und `/import`, lädt `assets/vendor/cropperjs-1.6.2/` mit hoch). Keine DB-Migration nötig.
   > **Erratum (Spec 019):** Das galt nur für einen Arbeitsstand mit den Dateien. Die Root-`.gitignore` (`vendor/`) hat `backend/assets/vendor/` nie ins Repo gelassen; `/import` lieferte deshalb 404 für Cropper.js. Seit Spec 019 liegen die Dateien im Repo, deploy.sh führt `assets/vendor` in `ASSET_DIRS` und bricht bei fehlenden Assets ab. Prüfung: `specs/019-import-cropper-vendor/quickstart.md`.
3. Kurz prüfen: `curl -s -o /dev/null -w "%{http_code}\n" https://www.hans-dither.de/sync/images` → `401`.

## 1. Gerätetest-Checkliste (Simulator und Gerät)

| # | Schritt | Erwartung | OK |
|---|---|---|---|
| Q1 | Auswahlscreen, Bild selektiert, Kurbel langsam **vorwärts** | Box mit Ring, der sich im Uhrzeigersinn füllt, Pfeil hoch, `UPLOAD`, Prozent | ☐ |
| Q2 | Weiter bis 720° | bekannter Upload, Ergebnis-Screen mit QR + PIN (Spec 004) | ☐ |
| Q3 | Kurbel **rückwärts** 720° | Ring gegen den Uhrzeigersinn, Pfeil runter, `DOWNLOAD`; danach Spinner, dann `Everything up to date` (das eben hochgeladene Bild ist synchron) | ☐ |
| Q4 | Im Browser: anmelden, „Bild importieren“, Foto wählen, Ausschnitt verschieben/zoomen, Verfahren wechseln, speichern | Vorschau reagiert sofort; Liste zeigt das neue Projekt mit Vorschau-PNG | ☐ |
| Q5 | Gerät: rückwärts 720° | Liste zeigt das importierte Bild mit `NEW` | ☐ |
| Q6 | A | Spinner, dann `Downloaded: <name>`; B → Raster zeigt das Bild selektiert, Thumbnail korrekt | ☐ |
| Q7 | Bild öffnen | Editor zeigt das gedithertes Foto; Pipette/Zoom/Malen funktionieren; „save + exit“ klappt | ☐ |
| Q8 | Konflikt: Bild aus Q2 lokal weiterbemalen und speichern; dann per curl einen anderen Stand unter derselben `image_id` hochladen (`backend/TESTING.md` Abschnitt 10.3); rückwärts 720° | Liste zeigt `UPDATED -> copy`; nach A existieren das Original (unverändert) und `<name>-copy` (Server-Stand) | ☐ |
| Q9 | Unverändertes Bild, Server-Stand geändert | `UPDATED` ohne copy; nach A ist das lokale Bild ersetzt | ☐ |
| Q10 | Cursor auf „+ New Image“, vorwärts kurbeln | nichts passiert; rückwärts → Download | ☐ |
| Q11 | Hin und her wackeln (< 15°) | keine Box blitzt auf, nichts wird ausgelöst | ☐ |
| Q12 | Flugmodus/WLAN aus, rückwärts 720° | `Network error - try again later`, Bestand unverändert | ☐ |
| Q13 | Erststart nach `sync/state` löschen (Simulator-Taste 0) | Hinweis `crank fwd: upload / back: download` + Kurbel-Icon | ☐ |

## 2. Backend manuell (curl)

Siehe `backend/TESTING.md`, Abschnitte 10 (Sync-API) und 11 (Import).
