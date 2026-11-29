# Tasks: Sync beschleunigen

**Input**: Design documents from `/specs/017-sync-beschleunigen/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/

**Tests**: verlangt (Constitution V, Auftrag) — Headless-Lua in der CI.

## Format: `[ID] [P?] [Story] Description`

## Phase 1: Setup

- [x] T001 Branch `017-sync-beschleunigen` von `origin/main`; `.specify/feature.json` auf Spec 017; Agent-Kontext (`.github/copilot-instructions.md`) auf `specs/017-…/plan.md`
- [x] T002 `Source/pdxinfo` buildNumber 45 → 46

## Phase 2: Foundational — Messung und Maskierung (blockiert US1/US3)

- [x] T003 `Source/SyncService.lua`: `maskUid`, `shortPath`, Vorgangs-Messung je Job (`name`, `startMs`, `requests`, `connects`, `login`, `relogin`, `wifi`), `SYNC-TIMING` im Job-Runner (auch bei Absturz), `runOperation` mit Vorgangsname
- [x] T004 `Source/SyncService.lua`: `httpAndWait` mit `SYNC-HTTP`-Zeile (ersetzt `HTTP: …`-Zeilen), Chunks per `table.concat`

## Phase 3: US1 — Sync schneller (P1)

- [x] T005 [US1] `Source/SyncService.lua`: Session-Cache (`TOKEN_CACHE`, `TOKEN_TTL_MS`, `acquireToken(uid, pin, forceFresh)`, `invalidateSession`, `withSession`), `devResetPairing` verwirft das Token
- [x] T006 [US1] `Source/SyncService.lua`: Upload (`attemptUpload` mit `acquireToken`, zweiter Versuch `forceFresh`, T022), Liste (`loginAndFetchList` → `withSession`), Download (`startProjectDownload` → `withSession`, Picker-Token entfällt)
- [x] T007 [US1] `Source/SyncService.lua`: Job-Verbindung (`KEEP_ALIVE`, `setKeepAlive(true)`, Weitergabe an Folgejob, Schließen bei leerer Queue/Absturz, `connectionClosed` → neu, einmalige Wiederholung auf neuer Verbindung, Ende über `getProgress`)
- [x] T008 [US1] `Source/SyncService.lua` + `Source/SelectionRoom.lua`: `prewarmWifi()` (nur verknüpft, Drossel 20 s, Aufruf im `tick()`), `entered()` ruft es
- [x] T009 [US1] `tests/headless_tests.lua`: Mocks (`setKeepAlive`, `getProgress` an der Verbindung; `network.setEnabled`), Alt-Abschnitte mit `TOKEN_CACHE = false`/`KEEP_ALIVE = false`
- [x] T010 [US1] `tests/headless_tests.lua`: Tests Token-Cache (kein zweiter Login, Ablauf Spielzeit/Wanduhr, UID-Wechsel, Reset), 401-Retry (Upload genau ein Retry, Liste, Download; zweites 401 = Fehler), Wiederverwendung (ein `http.new` je Kette, `setKeepAlive`, Weitergabe an Abgleich, Schließen am Ende), Neuaufbau nach `connectionClosed`, Wiederholung nach Fehler auf wiederverwendeter Verbindung, Rückfall ohne keep-alive, Vorwärmen (verknüpft/unverknüpft/Drossel)

## Phase 4: US3 — Messbar ohne Geheimnisse (P1)

- [x] T011 [US3] `Source/SyncService.lua`: alle `uid=%s`-Logs über `maskUid` (QR, Pair, Auth, startSync, startDownload, Dev 1/2/4)
- [x] T012 [US3] `tests/headless_tests.lua`: Timing-Zeilen (Format SYNC-HTTP/SYNC-TIMING, gekürzte Pfade, `login=cached|fresh`, `connects`, `wifi`), `print`-Abfang über alle Pfade: keine PIN, kein Token, keine volle UID

## Phase 5: US2 — Bündel und ETag (P3, ZURÜCKGESTELLT)

- [ ] T013 [US2] (zurückgestellt) Backend `GET /sync/bundle/{id}` nach `contracts/sync-bundle.md` SB-01 in `backend/includes/sync_api.php` + PHP-Tests
- [ ] T014 [US2] (zurückgestellt) ETag/`If-None-Match` an `GET /sync/images` (SB-02) + Gerät `Source/SyncService.lua`
- [ ] T015 [US2] (zurückgestellt) Deploy beim Nutzer (`backend/deploy.sh`)

Bedingung: SYNC-TIMING vom Gerät > 1 s für `download`/`refresh` bei `login=cached`. Verantwortlich: Projektinhaber.

## Phase 6: Verifikation

- [x] T016 Lokal: `node --check`, Dither-Tests (Lua/PHP nur in der CI; lokaler Lua-Interpreter nicht verfuegbar)
- [x] T017 Push, CI grün (`gh run list --branch 017-sync-beschleunigen`), Workflow „Playdate build“ grün (Artefakt); Fehler beheben
  - Ergebnis: Commit des Feature-Codes: CI (Lua headless, PHP 8.1/8.3, JS) und „Playdate build“ beim ersten Lauf gruen; Stand nach Doku-Commit siehe `gh run list --branch 017-sync-beschleunigen`.
- [ ] T018 Gerätetest nach quickstart.md — OFFEN beim Nutzer

## Phase 7: Doku und Architektur-Nachweise

- [x] T019 [P] arc42: Kap. 6 (Laufzeit), 8 (Sitzung, Logging, Messung), 9 + ADR-062 (Token-Cache, Verbindung je Job), ADR-063 (WLAN vorwärmen, Messausgabe), 10 (Effizienz-Szenario), 11 (Risiken R-49 ff.); Kap. 5/7: N/A (kein neuer Baustein, kein Deploy)
- [x] T020 [P] `STEUERUNG.md`: Stand-Zeile (buildNumber 46, bis Spec 017), Abschnitt Messzeilen
- [x] T021 [P] `README.md`: Feature-Liste
- [x] T022 spec.md Status, tasks.md abhaken

## Dependencies

T001/T002 → T003/T004 → T005 → T006 → T007 → T008; T009 vor T010/T012; T011 unabhängig nach T003; T017 nach allen Code-Tasks; Doku parallel. US2 unabhängig und zurückgestellt.

## Parallel

T019–T021 parallel zur Code-Arbeit; T011 parallel zu T005–T008 (andere Stellen derselben Datei, daher nacheinander committen).

## Implementation Strategy

MVP = US1 + US3 (Phase 2–4) in einem Schnitt, da die Messung den Nutzen von US1 belegt. US2 erst nach Gerätezahlen.
