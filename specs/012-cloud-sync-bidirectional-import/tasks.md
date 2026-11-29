# Tasks: Cloud-Sync in beide Richtungen und Bild-Import im Backend

**Input**: Design documents from `/specs/012-cloud-sync-bidirectional-import/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/

**Tests**: verlangt (Spec SC-002…SC-006, Constitution V) — Headless-Lua, PHP ohne DB, node.

## Format: `[ID] [P?] [Story] Description`

## Phase 1: Setup

- [x] T001 CI-Workflow `.github/workflows/ci.yml` (Lua 5.4, PHP 8.1/8.3 Lint, JS-Syntax) — eigener Commit vor dem Feature
- [x] T002 `.specify/feature.json` auf Spec 012 setzen

## Phase 2: Foundational — Backend-Kern (blockiert US1 und US3)

- [x] T003 [P] `backend/includes/pdi_encoder.php`: `PdiEncoder::encode(rows, alphaRows, compress)` nach research.md R3 (Stride %4, zlib, Alpha-Flag 0x3)
- [x] T004 [P] `backend/includes/pdi_parser.php`: zusätzlich `alpha`-Zeilen liefern (rückwärtskompatibel)
- [x] T005 [P] `backend/includes/tile_slicer.php`: `TileSlicer::slice(rows)` (FNV-1a + Inhaltsvergleich, Tile 1/2), `sheetRows(tiles)`, `framesJson(name, positions, tileCount)` (v1.1)
- [x] T006 [P] `backend/includes/frame_composer.php`: Ebenen-Komposition v1.0/v1.1 mit Alpha
- [x] T007 `backend/includes/renderer.php` auf `FrameComposer` umstellen (PNG/GIF)
- [x] T008 `backend/includes/validation.php`: `frames.json` v1.1 annehmen (1–3 Ebenen, Position 0 auf Ebene ≥ 2)
- [x] T009 `backend/tests/run_tests.php`: Round-Trip Encoder↔Parser, Stride, Slicer-Dedup, Composer, Validierung v1.0/v1.1 — in CI

## Phase 3: User Story 1 + 4 — Download aufs Gerät, nichts geht verloren (P1)

### Backend

- [x] T010 [US1] `backend/includes/sync_api.php`: `SyncApi::projectHash`, `listEntry`, `handle(method, path, token, deps)` (S-01…S-03, testbar mit Fakes)
- [x] T011 [US1] `backend/public/sync.php` Front-Controller + Rewrite-Regel in `backend/deploy.sh`
- [x] T012 [US1] `backend/includes/upload_handler.php`: `hash` in der Upload-Antwort (S-04)
- [x] T013 [P] [US1] PHP-Tests für SyncApi (401, 404, 400, Liste, Sheet/Frames-Auslieferung)

### Gerät

- [x] T014 [US1] `Source/SyncService.lua`: `httpAndWait` mit GET-Headern, `fetchRemoteList`, `classifyRemote`, `resolveTarget`, `hasUnsyncedChanges`, Sync-Record (`recordSync`)
- [x] T015 [US1] `Source/SyncService.lua`: Download-Kette (`startDownload`, Liste, `downloadSelected`, Schreiben, Validierung über `ImageStoreCodec.newLoadOperation`, Vorschau, Index, Aufräumen bei Fehler), Ergebnis-Screen, `handleButton`, `isModal`, `consumeLibraryChange`
- [x] T016 [US1] Upload-Kette: Hash aus der Antwort als Sync-Record speichern
- [x] T017 [US1] `tests/headless_tests.lua`: HTTP-GET-Mock, Datei-Schreib-Mock, rekursiver JSON-Decoder; Tests Download-Ablauf (Liste → Auswahl → Dateien → Index), „up to date“, Netzwerkfehler, ungültige Daten räumen auf
- [x] T018 [US4] Headless-Tests Konflikt-/Kopierregel (Kopie bei ungesicherten Änderungen, Ersetzen ohne), Sync-Record nach Upload/Download

## Phase 4: User Story 2 — Kurbelrichtung verstehen (P1)

- [x] T019 [US2] `Source/SelectionRoom.lua`: vorzeichenbehafteter Akkumulator (G-01), Upload nur bei Bild, Weiterleitung der Tasten an SyncService, Reload nach Download
- [x] T020 [US2] `Source/SyncService.lua`: `gestureFromDegrees`, `drawGesture` (Ring, Pfeil, Text), Hinweistext beide Richtungen
- [x] T021 [US2] Headless-Tests Richtungserkennung (±720, Klemmen auf „+ New Image“, Richtungswechsel durch 0, Anzeige-Schwelle 15°)
- [x] T022 [US2] `Source/pdxinfo` buildNumber 42 → 43

## Phase 5: User Story 3 — Web-Import (P2)

- [x] T023 [US3] `backend/includes/image_import.php`: `sanitizeName`, `validatePngUpload`, `decodeToRows` (GD, 1-Bit), `buildProject`
- [x] T024 [US3] `UploadHandler::persistProject` (gemeinsamer Speicherpfad Upload/Import, Row-Lock, Limit, Auto-Suffix)
- [x] T025 [US3] `backend/public/import.php` (I-01/I-02) + Rewrite-Regel; Link „Bild importieren“ und Projektname in `/images`
- [x] T026 [P] [US3] Cropper.js 1.6.2 nach `backend/assets/vendor/cropperjs-1.6.2/` (min.js, min.css, LICENSE; SHA-512 geprüft) — **Erratum:** wegen `.gitignore` (`vendor/`) nie eingecheckt, nachgeholt in Spec 019
- [x] T027 [P] [US3] `backend/assets/js/dither.js` (Graustufen, Helligkeit/Kontrast, FS, Atkinson, Bayer 4/8, Schwelle, Unique-Tile-Zähler) + `backend/tests/dither_test.js` (node, in CI)
- [x] T028 [US3] `backend/assets/js/import.js` + Styles
- [x] T029 [US3] PHP-Tests Import (sanitizeName, PNG-Validierung, Quantisierung, Projektbau → Parser/Validierung)
- [x] T030 [US3] `Tools/Importer` ablösen (Code entfernen, README verweist auf `/import`)

## Phase 6: Polish & Doku

- [x] T031 arc42 Kap. 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 + ADR-050…055
- [x] T032 `STEUERUNG.md` (Kurbelrichtungen, Download-Liste), `README.md` (kurz), `backend/TESTING.md` (Abschnitte 10/11)
- [x] T033 CI grün (alle Jobs), quickstart.md-Checkliste für den Gerätetest
- [ ] T034 **Offen (Nutzer)**: `pdc`-Build und Gerätetest Q1–Q13 (quickstart.md), Backend einspielen (`deploy.sh`)

## Dependencies

Phase 2 → Phase 3 (Backend) → Phase 3 (Gerät) → Phase 4; Phase 5 hängt nur an Phase 2 + T024; Phase 6 zuletzt.
