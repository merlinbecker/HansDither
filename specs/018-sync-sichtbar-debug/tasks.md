# Tasks: Sync sichtbar machen und Debug-Ansicht

**Input**: Design documents from `specs/018-sync-sichtbar-debug/`

**Tests**: verlangt (Constitution V, Auftrag) — Headless-Lua, PHP in der CI.

## Phase 1: Setup

- [ ] T001 Branch `018-sync-sichtbar-debug` von `origin/main`; `.specify/feature.json`, Agent-Kontext auf Spec 018
- [ ] T002 `Source/pdxinfo` buildNumber 46 → 47

## Phase 2: US1 — Transport (P1)

- [ ] T003 [US1] `Source/SyncService.lua`: `decodeChunked`, Header-Auswertung (`getResponseHeaders`), Ende-Erkennung (Abschluss-Chunk, Ruhe + JSON), Grenze `REQUEST_TIMEOUT_MS` in `requestOnce`
- [ ] T004 [US1] `Source/SyncService.lua`: `GET /sync/images` ohne keep-alive; keep-alive-Antwort ohne `Content-Length` → Verbindung nicht wiederverwenden, keep-alive für die Sitzung aus
- [ ] T005 [US1] `Source/SyncService.lua`: `safeDecode` für alle `json.decode`; Login-Body ungültig → `invalid_data`

## Phase 3: US2 — Abgleich sichtbar (P1)

- [ ] T006 [US2] `Source/SyncService.lua`: automatischer Abgleich wartet auf laufendes Vorwärmen (max. 10 s); Drossel nach Fehler zurück; Hinweise für Parse/Status/Timeout/Anmeldung, offline still; Debug-Zustand je Job

## Phase 4: US3 — Debug-Ansicht (P2)

- [ ] T007 [US3] `Source/SyncService.lua`: Ringpuffer (20) aus `logHttp`/`finishTiming`, `getDebugLines()`, Debug-Ansicht (A im Code-Screen, Up/Down, B), `drawDebugView`
- [ ] T008 [US3] `Source/SelectionRoom.lua`: Kurbel scrollt die Debug-Ansicht statt Geste

## Phase 5: Backend

- [ ] T009 `backend/includes/sync_api.php`, `backend/public/sync.php`, `index.php`, `upload.php`: `Content-Length` an JSON (nicht bei `zlib.output_compression`); Test in `backend/tests/run_tests.php`

## Phase 6: Tests und Doku

- [ ] T010 `tests/headless_tests.lua`: Mock `getResponseHeaders`; Regressionstest (chunked, kein `Content-Length`, keep-alive, 3 Einträge, snake_case → Server-Eintrag im Auswahlscreen-Modell); SDK-dekodiert + spätes Ende; Timeout; keep-alive-Abschaltung; Vorwärmen abwarten; sichtbare Fehler / offline still; Drossel; Debug-Ansicht (Öffnen, Scrollen, B, keine Geheimnisse)
- [ ] T011 Doku: STEUERUNG.md (Stand-Zeile, Debug-Ansicht), README, arc42 (ADR-064, R-50, Kap. 6/8/9), quickstart.md mit Gerätetest
- [ ] T012 Push, CI (`CI`, `Playdate build`) grün

## Dependencies

T003–T005 vor T006; T007 vor T008; T010 nach T003–T008.
