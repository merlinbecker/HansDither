# Implementation Plan: Import-Ausschnitt einpassen, füllen, zurücksetzen

**Branch**: `020-import-einpassen` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/020-import-einpassen/spec.md`

## Summary

Cropper.js läuft auf `/import` künftig mit `viewMode: 0` und festem, mittigem 5:3-Rahmen; das Bild wird dahinter verschoben und gezoomt und darf kleiner als der Rahmen werden. Ein Handler am Event `zoom` begrenzt das Herauszoomen auf 50 % der Einpassen-Größe. Neue Knöpfe „Einpassen“, „Füllen“, „Zurücksetzen“ und eine Auswahl Füllfarbe Weiß/Schwarz. Der Ausschnitt wird selbst auf ein 400×240-Canvas gezeichnet; die Geometrie (`HansDither.placement`) und die harte Füllmaske nach dem Dithern (`HansDither.applyFill`) liegen in `dither.js` und sind unter node getestet. Der Server bleibt unverändert (er bekommt weiterhin die fertige Vorschau als PNG); ein Paritätstest in `run_tests.php` prüft, dass er dieselben Pixel und Tiles liest, die `dither.js` erzeugt.

## Technical Context

**Language/Version**: JavaScript ES5 im Browser (wie `dither.js`/`import.js`), node 22 für Tests; PHP 8.1/8.3 (Tests)

**Primary Dependencies**: Cropper.js 1.6.2 (vorhanden), GD (vorhanden). Keine neue Abhängigkeit.

**Storage**: unverändert

**Testing**: `node backend/tests/dither_test.js` (Job `web-tools`), `php backend/tests/run_tests.php` (Job `php-backend`, ruft node für den Paritätstest)

**Target Platform**: aktuelle Desktop- und Mobilbrowser

**Constraints**: CSP `'self'`, kein CDN, keine neue Asset-Datei (Asset-Test Spec 019); `POST /import` unverändert

**Scale/Scope**: `backend/assets/js/dither.js`, `backend/assets/js/import.js`, `backend/public/import.php`, `backend/assets/css/style.css`, beide Testdateien, Doku. Lokal fehlt PHP: PHP-Tests laufen nur in der CI.

## Constitution Check

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | ✅ N/A: Gerätecode unberührt |
| II. Native Formate | ✅ unverändert 400×240, 1 Bit, 16×16-Tiles |
| III. arc42 | ✅ ADR-066, Kap. 8 (Import-Konzept), 9, 11 |
| IV. Einfachheit | ✅ vorhandene Cropper-Optionen; zwei kleine reine Funktionen; kein Server-Umbau |
| V. Testpflicht | ✅ node- und PHP-Tests, Paritätstest; Gates 1/2 (Lua, pdc) betreffen keine Änderung an `Source/*.lua`, laufen in der CI trotzdem mit. buildNumber unverändert (reine Backend/Web-Änderung) |

**Post-Design-Re-Check**: ✅ keine Verletzung.

## Architektur-Arbeitsprodukte (iSAQB-Preset)

Das Repo führt Architektur unter `docs/arc42/` (nicht `docs/architecture/`).

| Checkpoint | Stand |
|---|---|
| Bausteinsicht (Kap. 5) | N/A: keine neuen Bausteine, nur Funktionen in `dither.js` |
| Laufzeitsicht (Kap. 6) | N/A: Ablauf Foto → Ausschnitt → Dithering → PNG → Server unverändert; Detail in Kap. 8/ADR-066 |
| Querschnitt (Kap. 8) | Import-Konzept ergänzen: Ausschnitt größer als Bild, Füllmaske |
| Entscheidungen (Kap. 9) | AD-066 + ADR-066 |
| Risiken (Kap. 11) | neues R-53: Glättung beim Zeichnen ist browserabhängig (nur Bildpixel, Parität bleibt, weil die Vorschau gesendet wird) — Akzeptiert |
| Schnittstellen / Verteilung | N/A: `POST /import`, deploy.sh unverändert |
| Sicherheit | N/A: keine neue Server-Eingabe; Secure-Architecture-Preset nicht nötig |

## Phasen

- **Phase A**: `dither.js` – `normalizeFill`, `fitCrop`, `placement`, `applyFill` + node-Tests (Rand außerhalb, weiß/schwarz, alle Verfahren, Regler) + `--parity`-Ausgabe
- **Phase B**: PHP-Paritätstest und GD-Test (Ausschnitt außerhalb des Bildes, weiß/schwarz) in `run_tests.php`
- **Phase C**: `import.php`/`import.js`/`style.css`: viewMode 0, fester Rahmen, Zoom-Grenze, Knöpfe, Füllfarbe, eigene Zeichnung
- **Phase D**: Doku (STEUERUNG, TESTING, arc42, ADR-066, quickstart), Push, CI

## Project Structure

```text
specs/020-import-einpassen/   spec, plan, research, data-model, contracts/, quickstart, tasks
backend/assets/js/dither.js   + Geometrie und Füllmaske
backend/assets/js/import.js   Cropper-Konfiguration, Knöpfe, Zeichnen
backend/public/import.php     Knöpfe, Füllfarbe
backend/assets/css/style.css  Arbeitsfläche 5:3, Knopfleiste
backend/tests/dither_test.js  Tests + --parity
backend/tests/run_tests.php   Paritätstest, GD-Test
```
