# Implementation Plan: Cropper.js auf /import ausliefern

**Branch**: `019-import-cropper-vendor` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/019-import-cropper-vendor/spec.md`

## Summary

Cropper.js 1.6.2 (MIT) wird unverändert aus dem geprüften npm-Tarball nach `backend/assets/vendor/cropperjs-1.6.2/` eingecheckt; `.gitignore` bekommt die Ausnahme `!backend/assets/vendor/`. `deploy.sh` führt die Asset-Ordner in `ASSET_DIRS` (inkl. `assets/vendor`), bricht vor dem Upload ab, wenn eine referenzierte Asset-Datei lokal fehlt, setzt in der `.htaccess` die MIME-Typen für `.js`/`.css` und prüft nach dem Upload die Cropper-URLs. Ein neuer Abschnitt in `backend/tests/run_tests.php` sichert ab, dass jede referenzierte Datei unter `assets/` im Repo liegt und von deploy.sh abgedeckt ist.

## Technical Context

**Language/Version**: PHP 8.1/8.3 (Backend, Tests), Bash (deploy.sh)

**Primary Dependencies**: Cropper.js 1.6.2 (bereits seit Spec 012 vorgesehen, keine neue Abhängigkeit)

**Storage**: unverändert

**Testing**: `backend/tests/run_tests.php` im CI-Job `php-backend`

**Constraints**: kein CDN; `backend/.deploy.env` nie anlegen; deploy.sh wird hier nicht ausgeführt

**Scale/Scope**: `.gitignore`, `backend/assets/vendor/`, `backend/deploy.sh`, `backend/tests/run_tests.php`, Doku

## Constitution Check

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | ✅ Gerät unberührt |
| II. Native Formate | ✅ unverändert |
| III. arc42 | ✅ ADR-065, Kap. 7/9/11, README |
| IV. Einfachheit | ✅ keine neue Abhängigkeit, ein Test-Abschnitt ohne Framework |
| V. Testpflicht | ✅ Regressionstest, Gegenprobe rot/grün in der CI; buildNumber unverändert (nur Backend) |

**Post-Design-Re-Check**: ✅

## Architektur-Arbeitsprodukte (iSAQB-Preset)

| Checkpoint | Stand |
|---|---|
| Verteilungssicht (Kap. 7) | Asset-Ordner und Vorabprüfung im Deploy |
| Entscheidungen (Kap. 9) | ADR-065 |
| Risiken (Kap. 11) | R-39 präzisiert (Datei jetzt im Repo, Prüfung in CI) |
| Sicherheit | CSP unverändert `'self'`; MIME explizit; nosniff bleibt |

## Phasen

- **Phase A**: Test zuerst (Gegenprobe rot in der CI)
- **Phase B**: Vendor-Dateien + `.gitignore`
- **Phase C**: deploy.sh (`ASSET_DIRS`, Vorabprüfung, MIME, Nachprüfung)
- **Phase D**: Doku
