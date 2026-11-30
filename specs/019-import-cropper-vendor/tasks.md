# Tasks: Cropper.js auf /import ausliefern

**Input**: Design documents from `specs/019-import-cropper-vendor/`

**Tests**: verlangt (Constitution V, Auftrag) — PHP in der CI (lokal kein PHP).

## Phase 1: Setup

- [x] T001 Branch `019-import-cropper-vendor` von `origin/main` (97619a8); `.specify/feature.json`, Agent-Kontext auf Spec 019

## Phase 2: Test zuerst (US2, P1)

- [x] T002 [US2] `backend/tests/run_tests.php`: Abschnitt „Assets“: alle `src=`/`href=` mit `assets/` (PHP/HTML/JS unter `public/`, `includes/`, `assets/js/`) und CSS-`url()` unter `assets/` existieren; jeder referenzierte `assets/<ordner>` steht in `ASSET_DIRS` von `backend/deploy.sh`; Upload schließt `assets` nicht aus
- [x] T003 [US2] Gegenprobe: nur T002 pushen, CI-Job `php-backend` rot (Lauf 46294996643, 7 FAIL: Cropper-Dateien fehlen, `ASSET_DIRS` fehlt)
- [x] T003b [US2] Test um `.github/workflows/deploy-backend.yml` erweitert (voller Checkout, Aufruf `deploy.sh`, kein Exclude auf `assets`/`vendor`)

## Phase 3: Fix (US1, P1)

- [x] T004 [US1] `.gitignore`: `!backend/assets/vendor/`
- [x] T005 [US1] `backend/assets/vendor/cropperjs-1.6.2/`: `cropper.min.js`, `cropper.min.css`, `LICENSE` aus npm-Tarball (Integrität geprüft), `SOURCE.txt` mit sha256
- [x] T006 [US1] `backend/deploy.sh`: `ASSET_DIRS` inkl. `assets/vendor` für `mkdir`; Vorabprüfung referenzierter Assets; `.htaccess` mit `AddType` für `.js`/`.css`; HTTP-Nachprüfung der Cropper-URLs
- [x] T007 CI grün (Gegenprobe Teil 2, Lauf 46295128142)

## Phase 4: Doku

- [x] T008 [P] Erratum in `specs/012-cloud-sync-bidirectional-import/quickstart.md` und `research.md`
- [x] T009 [P] `docs/arc42/adr/ADR-065-Vendor-Assets-im-Repo-und-Deploy-Pruefung.md`, Kap. 7, 9, 11
- [x] T010 [P] README (Drittanbieter), `backend/TESTING.md` (Abschnitt 12), quickstart.md

## Phase 5: Offen (Nutzer)

- [ ] T011 PR mergen, Lauf „Backend deployment“ im Environment `production` freigeben, danach Prüfung laut quickstart.md
