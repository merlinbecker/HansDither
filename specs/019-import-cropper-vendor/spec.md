# Feature Specification: Cropper.js auf /import ausliefern

**Feature Branch**: `019-import-cropper-vendor` (von `main` = 97619a8, Bugfix)

**Created**: 2026-11-29

**Status**: Implemented (Deploy und Browser-Prüfung durch den Nutzer ausstehend, siehe quickstart.md)

**Input**: Fehlermeldung des Nutzers (dringend): Die Seite `/import` lädt Cropper.js nicht. Browser-Konsole: 404 für `assets/vendor/cropperjs-1.6.2/cropper.min.js` und `cropper.min.css`, danach „Refused to execute … not a script MIME type“ (nosniff; die 404-Seite ist HTML). Auf `main` liegt keine Datei mit „cropper“ im Namen. `backend/deploy.sh` legt nur `includes`, `public`, `assets/css`, `assets/js`, `uploads`, `storage` an; Spec 012 behauptet, deploy.sh lade `assets/vendor/cropperjs-1.6.2/` hoch.

## Befund (Stand main 97619a8)

1. **Dateien nie eingecheckt.** `backend/public/import.php` bindet `/assets/vendor/cropperjs-1.6.2/cropper.min.css` (Z. 58) und `/assets/vendor/cropperjs-1.6.2/cropper.min.js` (Z. 109) ein. Die Dateien wurden in Spec 012 lokal abgelegt (T026), aber die Root-`.gitignore` enthält die Composer-Regel `vendor/` (Z. 27). Sie trifft jedes Verzeichnis namens `vendor`, also auch `backend/assets/vendor/`. `git status` zeigte die Dateien deshalb nie an; sie fehlen in jedem Klon.
2. **deploy.sh** lädt `backend/` als Ganzes hoch (`rsync -az --delete ./` bzw. `lftp mirror --reverse --delete . .`). Ein Unterordner `assets/vendor/` würde also mitgehen, wenn er lokal existiert. Im Klon des Nutzers fehlt er; `--delete` entfernt auf dem Server zudem alles, was lokal fehlt. Die `mkdir`-Zeile nennt `assets/vendor` nicht, und es gibt keine Vorabprüfung auf fehlende Assets. Die Aussage in Spec 012 („lädt `assets/vendor/cropperjs-1.6.2/` mit hoch“) stimmt nur für einen Arbeitsstand, der die Dateien hat.
3. **404 als HTML**: `ErrorDocument 404 /index.php` liefert eine HTML-Seite; mit `X-Content-Type-Options: nosniff` verweigert der Browser die Ausführung. Das ist Folge, nicht Ursache.
4. **MIME und CSP**: Statische Dateien liefert Apache direkt (keine Rewrite-Regel für `assets/`). Die generierte `.htaccess` setzt keine MIME-Typen; Apache nutzt seine `mime.types` (`.js`, `.css` sind dort Standard). Die CSP kommt aus `includes/config.php` (`script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'`) und erlaubt Dateien vom eigenen Origin. **Kein Fehler**, aber MIME wird zur Absicherung explizit gesetzt.
5. **Weitere Assets**: Referenziert werden sonst nur `/assets/css/style.css`, `/assets/js/dither.js`, `/assets/js/import.js`; alle eingecheckt. `assets/js/app.js` ist eingecheckt, aber von keiner Seite eingebunden (kein Fehler). `style.css` enthält kein `url()`.

## Clarifications

### Session 2026-11-29 (autonom getroffene Annahmen)

- Q: Wie kommt Cropper.js ins Repo? → A: Unverändert aus dem npm-Tarball `cropperjs@1.6.2` (`dist/cropper.min.js`, `dist/cropper.min.css`, `LICENSE`), Integrität gegen `dist.integrity` der Registry geprüft, sha256 je Datei in `SOURCE.txt` und `research.md`. Kein CDN (CSP `'self'`, Datenschutz).
- Q: `.gitignore`? → A: Ausnahme `!backend/assets/vendor/` direkt nach `vendor/`; die Composer-Regel bleibt für echte Composer-Ordner.
- Q: deploy.sh? → A: Asset-Ordner in einer Variable `ASSET_DIRS` (inkl. `assets/vendor`), daraus `mkdir`. Neue Vorabprüfung: Jede von `public/` und `includes/` referenzierte `/assets/…`-Datei muss lokal liegen, sonst Abbruch vor dem Upload (schützt wegen `--delete` auch den Server-Stand). Nach dem Upload prüft ein HTTP-Check, dass die Cropper-Dateien mit 200 und passendem `Content-Type` kommen (nur Warnung).
- Q: MIME? → A: `.htaccess` setzt `AddType text/javascript .js` und `AddType text/css .css` (in `<IfModule mod_mime.c>`).
- Q: Test? → A: In `backend/tests/run_tests.php` (läuft im CI-Job `php-backend`): alle `src=`/`href=` mit `assets/` in PHP/HTML/JS unter `public/`, `includes/` und `assets/js/` sowie `url()` in CSS unter `assets/` müssen als Datei existieren; jeder referenzierte `assets/<ordner>` steht in `ASSET_DIRS` von deploy.sh, und der Upload schließt ihn nicht aus. Zusätzlich: `.github/workflows/deploy-backend.yml` checkt vollständig aus (kein sparse-checkout/filter), ruft `backend/deploy.sh` auf und entfernt/schließt `assets`/`vendor` nicht aus.
- Q: Wie wird produktiv deployt? → A: Über `deploy-backend.yml` nach Merge auf `main` und Freigabe im Environment `production` (FTPS, `lftp mirror --reverse --delete . .`). Der Workflow bleibt unverändert: Sobald die Dateien im Repo liegen, sind sie im Checkout und werden mitgespiegelt. Der SSH-Pfad (`rsync -az --delete ./`) ist ebenso rekursiv; seine Excludes (`.deploy.env*`, `deploy.sh`, `*.md`, `.git*`, `.DS_Store`, `hansdither_schema.sql`, `uploads/`) treffen `assets/` nicht. `mkdir -p` für `assets/vendor` ist im Checkout nicht nötig (Ordner existiert), bleibt aber über `ASSET_DIRS` als einheitliche Liste.
- Q: buildNumber? → A: Unverändert (reine Backend-Änderung).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Import-Seite funktioniert (Priority: P1)

Als Nutzer öffne ich `/import`, wähle ein Foto und kann den 5:3-Ausschnitt mit Cropper.js verschieben und zoomen.

**Independent Test**: Nach `deploy.sh` liefern `/assets/vendor/cropperjs-1.6.2/cropper.min.js` und `.css` HTTP 200 mit `text/javascript` bzw. `text/css`; die Konsole auf `/import` bleibt ohne 404/MIME-Fehler.

**Acceptance Scenarios**:

1. **Given** ein gemergter PR, **When** der Nutzer den Lauf „Backend deployment“ im Environment `production` freigibt (oder lokal `backend/deploy.sh` ausführt), **Then** liegen die Cropper-Dateien auf dem Server.
2. **Given** eine referenzierte Asset-Datei fehlt lokal, **When** deploy.sh läuft, **Then** bricht es vor dem Upload mit Namen der Datei ab.

### User Story 2 - Regression wird in der CI erkannt (Priority: P1)

**Acceptance Scenarios**:

1. **Given** eine Seite referenziert eine Datei unter `assets/`, die nicht im Repo liegt, **Then** schlägt der Job `php-backend` fehl.
2. **Given** ein referenzierter `assets/`-Unterordner fehlt in `ASSET_DIRS` von deploy.sh, **Then** schlägt der Job fehl.

### Edge Cases

- Query-String oder Fragment an einer Referenz (`?v=1`) wird vor der Prüfung entfernt.
- `data:`-, `http(s):`- und `//`-URLs werden ignoriert (CSS von Cropper enthält `url(data:…)`).
- Relative `url()` in CSS wird relativ zur CSS-Datei aufgelöst.

## Requirements *(mandatory)*

- **FR-001**: `backend/assets/vendor/cropperjs-1.6.2/` enthält `cropper.min.js`, `cropper.min.css`, `LICENSE` (unverändert aus npm 1.6.2) und `SOURCE.txt` mit Herkunft, Tarball-Integrität und sha256 je Datei.
- **FR-002**: `.gitignore` schließt `backend/assets/vendor/` nicht mehr aus.
- **FR-003**: deploy.sh legt `assets/vendor` an, bricht bei fehlenden referenzierten Assets vor dem Upload ab und prüft die Cropper-URLs nach dem Upload.
- **FR-004**: Die generierte `.htaccess` setzt die MIME-Typen für `.js` und `.css`.
- **FR-005**: Ein Test (inkl. Prüfung von `deploy-backend.yml`) in `backend/tests/run_tests.php` prüft Existenz aller referenzierten Assets und deren Abdeckung durch deploy.sh; er schlägt auf main 97619a8 fehl und läuft mit dem Fix grün.
- **FR-006**: Doku: Erratum in Spec 012, ADR-065, arc42 (Kap. 7, 9, 11), README (Drittanbieter), `backend/TESTING.md`, quickstart.

## Success Criteria *(mandatory)*

- **SC-001**: `/import` lädt ohne Konsolenfehler; der Zuschnittrahmen erscheint nach Fotoauswahl.
- **SC-002**: CI-Lauf auf dem Branch grün; ein Lauf mit nur dem Test (ohne Fix) rot.

## Assumptions

- Webroot = `backend/` (REMOTE_ROOT), `/assets/…` wird direkt von Apache ausgeliefert.
- all-inkl erlaubt `AddType` in `.htaccess` (`AllowOverride FileInfo`, nötig ohnehin für `Header`/`RewriteRule`).
