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
| GitHub Actions | `.github/workflows/ci.yml`: Tests bei Push/PR; `.github/workflows/deploy-backend.yml`: Backend-Deployment nach Merge auf `main` und Freigabe des production-Environments |

### Verbindungskanaele
- Client <-> Display/Input/Sensor: Playdate SDK API
- Client <-> Datastore/Dateisystem: `playdate.datastore` und `playdate.file`
- Client <-> Sync-Backend: HTTPS (`playdate.network.http`, Port 443) — nur bei der Kurbel-Sync-Geste (POST fuer Upload, GET `/sync/*` fuer Download)
- Browser <-> Sync-Backend: HTTPS, Import-Seite + `POST /import` (geditherte PNG, ≤ 300 KB)

## 7.2 Umgebungen

| Umgebung | Zweck |
|---|---|
| Entwicklungsumgebung (VS Code + Playdate SDK) | Codierung, `pdc`-Build, `lua tests/headless_tests.lua` |
| CI (GitHub Actions, seit Spec 012) | Automatischer Testlauf je Push: Headless-Tests, `php -l` + `backend/tests/run_tests.php`, `node --check` + `backend/tests/dither_test.js`. Seit Spec 016 zusaetzlich `pdc`-Build je Push/PR (`pdx-build.yml`, AD-061) |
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
| `backend/deploy.sh` (+ `.deploy.env`, nicht im Repo) | FTPS- oder SSH-Deployment nach all-inkl.com. Erzeugt Rewrite-Regeln (und MIME fuer `.js`/`.css`), spiegelt `backend/` inkl. `assets/vendor/` und bricht vorher ab, wenn eine referenzierte Asset-Datei fehlt (Spec 019, ADR-065); lokal oder im freigegebenen GitHub-Deployment ausfuehrbar |
| `backend/assets/vendor/cropperjs-1.6.2/` | Drittbibliothek (MIT), lokal ausgeliefert, weil die CSP `script-src 'self'` erzwingt |
| `.github/workflows/ci.yml` | CI auf GitHub-Runnern (ubuntu-latest) |
| `.github/workflows/pdx-build.yml` | `pdc`-Build auf ubuntu-latest; SDK je Lauf von download.panic.com (gepinnt, SHA-256), Artefakt `HansDither-<sha7>.pdx.zip`, bei Tag `v*` Release-Anhang (Spec 016) |
| `.github/workflows/deploy-backend.yml` | FTPS-Deployment nach Merge auf `main`, mit Freigabe und Secrets im GitHub-Environment `production` |

## 7.4 Qualitaets-/Leistungsmerkmale der Verteilung

- **Offline-Kern:** der gesamte Editier-/Speicher-Flow braucht keine Netzverbindung; nur die explizite Sync-Geste kontaktiert das Backend.
- **Eine Koordinatenebene:** Client-Anzeige und Persistenz arbeiten beide nativ auf 400x240 mit 16x16-Tiles (AD-016) — keine getrennten Darstellungsebenen mehr.
- **Backend bewusst schlank:** kein Framework, PNG/GIF on-demand statt bei jedem Upload, Rate-Limiting und feste Groessenlimits (Spec 007) fuer den Shared-Hosting-Betrieb.
- **Secrets-Trennung:** Zugangsdaten liegen lokal in der nicht versionierten `backend/.deploy.env` bzw. als GitHub-Environment-Secrets; das Repo enthaelt nur das `*.example`.
- Hardwaregrenzen des Clients (CPU/RAM) erzwingen einfache Datenstrukturen und gezielte Redraw-Strategien.

## Spec 010 8./9. Runde — keine Aenderung an dieser Sicht

Die Frame-Room-/Overlay-Konsolidierung (AD-048/AD-049) ist eine reine
Client-UI-/Room-Umstrukturierung: keine Aenderung an Build (`pdc`),
Paketierung (`Hans Dither.pdx`), Backend oder Deployment. **N/A.**
Re-Evaluations-Trigger: falls Frame-Room- oder Overlay-Zustand je persistiert
oder extern konfiguriert wuerde.

## Spec 012 — Sync in beide Richtungen, Import, CI

- Neue Routen werden **nur** ueber die von `deploy.sh` generierte `.htaccess` aktiv. Das Deployment nach Merge erfordert eine Freigabe im GitHub-Environment; alternativ kann das Skript lokal ausgefuehrt werden.
- Die CI ist der Testlauf des Bau-Servers (dort gibt es weder Lua noch PHP noch das Playdate-SDK). Der `pdc`-Build bleibt ein lokaler Schritt (Constitution V Gate 2).
- Das separate FTPS-Deployment provisioniert die Datenbank nicht automatisch; gegebenenfalls muessen Migrationen vorab manuell eingespielt werden (siehe `backend/TESTING.md`).

## Spec 016 — `pdc`-Build in der CI

- Neuer Auslieferungsweg: Jeder Push und jeder PR aus dem Repo erzeugt ein sideload-faehiges ZIP (`HansDither-<sha7>.pdx.zip`, 30 Tage). Tags `v*` haengen es an ein GitHub Release. Der Nutzer braucht fuer Geraetetests kein lokales SDK mehr.
- Externe Abhaengigkeit der CI: `download.panic.com` (offizielles Linux-SDK, Version 3.1.2, SHA-256 geprueft). Das SDK liegt nur im temporaeren Verzeichnis des Runners; kein Cache, kein Artefakt, kein Commit (SDK-Lizenz, ADR-061).
- Die Aussage aus Spec 012 „der `pdc`-Build bleibt ein lokaler Schritt“ gilt nur noch fuer Agenten/Rechner ohne SDK: Gate 2 laeuft jetzt zusaetzlich automatisch. Die `buildNumber`-Erhoehung bleibt Pflicht der Code-Aenderung (Constitution V), die CI aendert `Source/` nicht.
