# 7. Verteilungssicht

## 7.1 Infrastruktur Ebene 1

Hans Dither besteht aus zwei unabhaengig deploybaren Teilen: dem
**Playdate-Client** (Kern, laeuft vollstaendig offline) und einem
**optionalen Sync-Backend** (PHP/MySQL), das nur bei der Kurbel-Sync-Geste
(Upload vorwaerts, Download rueckwaerts, Spec 012) kontaktiert wird.

| Infrastrukturelement | Rolle |
|---|---|
| Playdate Device / Simulator | Ausfuehrung des Lua-Codes, Rendering nativ 400x240, Input, Menues |
| `.pdx` Bundle | Lua-Quellen (`Source/`), Bildassets (`images/`), `pdxinfo` |
| Lokaler Datastore | Persistente Bilder + Previews unter `saves/` |
| Sync-Backend (`www.hans-dither.de`) | Shared Hosting (all-inkl.com): PHP + MySQL; nimmt Pairing/Login/Upload entgegen, rendert PNG/GIF on-demand, liefert eine Ansichts-Webseite je UID |
| Browser (Import-Seite) | Laedt `/import` vom Sync-Backend (Cropper.js 1.6.2 lokal unter `assets/vendor/`, `dither.js`); ersetzt das entfernte `Tools/Importer/` (Spec 012) |
| GitHub Actions (CI, Spec 012) | `.github/workflows/ci.yml`: Lua 5.4 Headless-Tests, PHP 8.1/8.3 Lint + datenbankfreie Tests, node-Syntax + Dither-Tests bei jedem Push — **kein Deployment** (ADR-055) |

### Verbindungskanaele
- Client <-> Display/Input/Sensor: Playdate SDK API
- Client <-> Datastore/Dateisystem: `playdate.datastore` und `playdate.file`
- Client <-> Sync-Backend: HTTPS (`playdate.network.http`, Port 443) — nur bei der Kurbel-Sync-Geste (POST fuer Upload, GET `/sync/*` fuer Download)
- Browser <-> Sync-Backend: HTTPS, Import-Seite + `POST /import` (geditherte PNG, ≤ 300 KB)

## 7.2 Umgebungen

| Umgebung | Zweck |
|---|---|
| Entwicklungsumgebung (VS Code + Playdate SDK) | Codierung, `pdc`-Build, `lua tests/headless_tests.lua` |
| CI (GitHub Actions, seit Spec 012) | Automatischer Testlauf je Push: Headless-Tests, `php -l` + `backend/tests/run_tests.php`, `node --check` + `backend/tests/dither_test.js`; kein `pdc` (SDK nicht auf Runnern) |
| Playdate Simulator | Schneller Funktions- und UI-Test ohne Hardwaretransfer |
| Physische Playdate | Zielplattform fuer reale Bedienung mit Crank, Buttons und Schuettelgeste |
| Backend: lokal / Staging | PHP-Built-in-Server bzw. Test-Vhost (siehe `backend/TESTING.md`) |
| Backend: Produktion | all-inkl.com Webroot der Domain `hans-dither.de` |

## 7.3 Zuordnung von Bausteinen

| Baustein | Infrastrukturzuordnung |
|---|---|
| `main.lua` + Rooms (`Source/*.lua`) | Laufzeit im Lua-Kontext auf Playdate |
| `ImageStore` / `ImageStoreCodec` | Laufzeit-Client; Save/Load-Coroutinen gegen den Datastore |
| `SyncService` | Laufzeit-Client; HTTPS-Aufrufe an das Sync-Backend |
| `images/*` | Bundle-Asset, zur Laufzeit als imagetable/image geladen |
| `saves/*` | Laufzeitpersistenz im Datastore |
| `backend/` (index.php, `includes/`, `public/`, `sql/migrations/`) | PHP-Anwendung auf dem Shared Hosting; Schema-Migrationen unter `backend/sql/migrations/` |
| `backend/deploy.sh` (+ `.deploy.env`, nicht im Repo) | SFTP-Deployment des Backends nach all-inkl.com; Secrets ausschliesslich lokal (`.deploy.env.example` als Vorlage). Erzeugt seit Spec 012 zusaetzlich die Rewrite-Regeln `^sync/images$`, `^sync/(sheet|frames)/…$` -> `public/sync.php` und `^import$` -> `public/import.php`; `assets/vendor/` wird mit hochgeladen. Manuell vom Nutzer ausgefuehrt |
| `backend/assets/vendor/cropperjs-1.6.2/` | Drittbibliothek (MIT), lokal ausgeliefert, weil die CSP `script-src 'self'` erzwingt |
| `.github/workflows/ci.yml` | CI auf GitHub-Runnern (ubuntu-latest) |

## 7.4 Qualitaets-/Leistungsmerkmale der Verteilung

- **Offline-Kern:** der gesamte Editier-/Speicher-Flow braucht keine Netzverbindung; nur die explizite Sync-Geste kontaktiert das Backend.
- **Eine Koordinatenebene:** Client-Anzeige und Persistenz arbeiten beide nativ auf 400x240 mit 16x16-Tiles (AD-016) — keine getrennten Darstellungsebenen mehr.
- **Backend bewusst schlank:** kein Framework, PNG/GIF on-demand statt bei jedem Upload, Rate-Limiting und feste Groessenlimits (Spec 007) fuer den Shared-Hosting-Betrieb.
- **Secrets-Trennung:** Deployment-Zugangsdaten liegen nur in der nicht versionierten `backend/.deploy.env`; das Repo enthaelt nur das `*.example`.
- Hardwaregrenzen des Clients (CPU/RAM) erzwingen einfache Datenstrukturen und gezielte Redraw-Strategien.

## Spec 010 8./9. Runde — keine Aenderung an dieser Sicht

Die Frame-Room-/Overlay-Konsolidierung (AD-048/AD-049) ist eine reine
Client-UI-/Room-Umstrukturierung: keine Aenderung an Build (`pdc`),
Paketierung (`Hans Dither.pdx`), Backend oder Deployment. **N/A.**
Re-Evaluations-Trigger: falls Frame-Room- oder Overlay-Zustand je persistiert
oder extern konfiguriert wuerde.

## Spec 012 — Sync in beide Richtungen, Import, CI

- Neue Routen werden **nur** ueber die von `deploy.sh` generierte `.htaccess` aktiv; nach dem Merge muss der Nutzer `./deploy.sh` ausfuehren. Keine DB-Migration (Hash und Name werden aus den Dateien abgeleitet).
- Die CI ist der Testlauf des Bau-Servers (dort gibt es weder Lua noch PHP noch das Playdate-SDK). Der `pdc`-Build bleibt ein lokaler Schritt (Constitution V Gate 2).
- **Idee (nicht umgesetzt):** ein spaeteres Deployment per CI (z. B. manuell ausgeloester Workflow mit Secrets im GitHub-Environment) — siehe Kap. 11, T-B4. Bewusst nicht Teil von Spec 012: das Deployment schreibt auf Produktion und braucht Zugangsdaten.

