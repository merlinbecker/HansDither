# Tasks: Import-Ausschnitt einpassen, füllen, zurücksetzen

**Input**: Design documents from `specs/020-import-einpassen/`

**Tests**: verlangt (Auftrag, Constitution V) — node lokal und in der CI, PHP nur in der CI (lokal kein PHP).

## Phase 1: Setup

- [x] T001 Branch `020-import-einpassen` von `origin/main` (67a53f4); `.specify/feature.json`, Agent-Kontext auf Spec 020

## Phase 2: Kern und Tests (US1–US3)

- [x] T002 [US1] [US2] `backend/assets/js/dither.js`: `normalizeFill`, `fillBit`, `fitCrop`, `placement`, `applyFill` (contracts/hansdither-js.md)
- [x] T003 [US1] [US2] `backend/tests/dither_test.js`: fitCrop contain/cover (Hoch-, Querformat, 5:3), placement mit negativen x/y und Breite > Bild, ganz außerhalb, Füllmaske rein für alle Verfahren × weiß/schwarz × Regler/invertieren
- [x] T004 [US3] `dither_test.js --parity`: JSON-Ausgabe fester Fälle
- [x] T005 [US3] `backend/tests/run_tests.php`: Abschnitt „Spec 020“: Paritätstest über node (CI: Pflicht), GD-Test eingepasstes Bild weiß/schwarz → Seiten-Tiles = Basistile

## Phase 3: Oberfläche (US1, US2)

- [x] T006 [US1] `backend/public/import.php`: Knopfleiste Einpassen/Füllen/Zurücksetzen, Füllfarbe Weiß/Schwarz; Hinweistext
- [x] T007 [US1] `backend/assets/css/style.css`: Arbeitsfläche 5:3 (max. 60vh), Knopfleiste
- [x] T008 [US1] [US2] `backend/assets/js/import.js`: viewMode 0, fester Rahmen 90 %, Zoom-Grenze über Event `zoom`, Knöpfe, eigene Zeichnung + `applyFill`
- [x] T009 node-Tests grün, `node --check`; Push, CI-Jobs (CI, Playdate build) grün (Lauf 46302512270 bzw. 46302512277; PHP-Paritätstest 6/6 in PHP 8.1 und 8.3)

## Phase 4: Doku

- [x] T010 [P] `docs/arc42/adr/ADR-066-…`, Kap. 8 (Import), 9 (AD-066), 11 (R-53)
- [x] T011 [P] `STEUERUNG.md` (Import-Abschnitt), `backend/TESTING.md`, Spec-Status

## Phase 5: Offen (Nutzer)

- [ ] T012 Merge, Freigabe „Backend deployment“, Browser-Prüfung nach quickstart.md Abschnitt 3
