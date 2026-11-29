# Tasks: Geräte-ID, Sync-Code und Sync im Hintergrund

**Input**: Design documents from `/specs/014-sync-code-anzeige/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/

**Tests**: verlangt (Constitution V, SC-001…SC-007) — Headless-Lua in der CI.

## Format: `[ID] [P?] [Story] Description`

## Phase 1: Setup

- [x] T001 Branch `014-sync-code-anzeige` von `origin/main`; `.specify/feature.json` auf Spec 014; Agent-Kontext (`.github/copilot-instructions.md`) auf `specs/014-…/plan.md`
- [x] T002 `Source/pdxinfo` buildNumber 44 → 45

## Phase 2: Foundational — Hintergrund-Jobs (blockiert US5/US6)

- [x] T003 [US5] `Source/SyncService.lua`: stilles Overlay statt `loadingBar`, Job-Queue (`runOperation` mit `label`/`key`, `startNextJob`, `hasJob`), `tick()` startet Folgejobs, `isModal()` ohne Jobs, `getJobStatusText()`, Hinweis-Dauer ab erster Anzeige
- [x] T004 [US5] `Source/main.lua`: `SyncService:tick()` außerhalb des Auswahlscreens; Hooks `isSelectionActive`, `isImageOpen`
- [x] T005 [US5] `Source/SelectionRoom.lua`: `isBusy()` sperrt weder Tasten noch Kurbel; Fortschrittszeile über der Statuszeile

## Phase 3: US1 + US2 + US3 + US4 — ID, Sync-Code, PIN (P1)

- [x] T006 [US1] `SyncService:isLinked()`, `getStatusText()` → `ID <UID>` / `not linked yet`
- [x] T007 [US2] `SyncService:openSyncCode()`, `getCodeScreenKind()`, `drawResultModal` mit Arten `upload`/`code`/`unlinked` und ID-Zeile (US3)
- [x] T008 [US2] `SelectionRoom`: Menü `sync code` statt `new image`, `handleSyncCode()`
- [x] T009 [US4] `devDumpState` ohne PIN; kein weiterer PIN-Log-Pfad (Review aller `logSync`)
- [x] T010 [US1–US4] Headless-Tests: Statuszeile (3 Zustände, Zeichnen), Menü, Code-Screen (Texte, A/D-Pad/Kurbel wirkungslos, B, doppelt), Hinweis ohne Verknüpfung (kein Zustand erzeugt, fehlende PIN), FR-007, Upload-Screen beim ersten Verknüpfen, `print`-Abfang über alle Sync-Pfade

## Phase 4: US5 — Upload/Download im Hintergrund (P1)

- [x] T011 [US5] Upload: Dateien beim Start lesen (`snapshot`), Duplikat-Schutz, Code-Screen nur beim ersten Verknüpfen, sonst Hinweis; nach Erfolg Abgleich
- [x] T012 [US5] Download: Liste im Hintergrund, Picker nur wenn sichtbar (sonst Hinweis), Download als Job ohne Ergebnis-Screen, Hinweis `Downloaded: …`
- [x] T013 [US5] Headless-Tests: Navigation/Editor während Upload, Queue `(+1)`, Duplikat, Folgejob startet; Alt-Tests (Spec 004/012) auf Hinweis statt Ergebnis-Screen angepasst

## Phase 5: US6 — Abgleich, Server-Einträge, Kennzeichnung (P1)

- [x] T014 [US6] `SyncService:refreshRemote(force)` (Drossel 60 s, still bei Netzwerkfehler), `getRemoteOnlyProjects()`, `localSyncStatus()`, `downloadRemoteProject()`, `getStateVersion()`, `clearRemoteCache()`; `resolveTarget` legt bei im Editor offenem Bild eine Kopie an
- [x] T015 [US6] `SelectionRoom`: Abgleich in `entered()`, Server-Einträge vor „+ New Image“, `drawRemoteCell`, `drawSyncBadge`, `entryLabel`, `rebuildKeepingSelection` bei neuer `stateVersion`, A auf Server-Eintrag
- [x] T016 [US6] Headless-Tests: Abgleich beim Betreten, Drossel, Offline behält Liste, Server-Eintrag im Raster, A lädt im Hintergrund + Abgleich danach, Kennzeichnung, Labels, Editor-Schutz, Picker außerhalb des Auswahlscreens

## Phase 6: Verifikation

- [x] T017 Lokal: Lua-Syntax aller Dateien, `node --check`, Dither-Tests (Lua/PHP laufen nur in der CI)
- [x] T018 Push, CI grün (`gh run list --branch 014-sync-code-anzeige`); Fehler beheben
- [x] T019 `pdc`-Gate: in der CI (Workflow „Playdate build“, Spec 016) grün, Artefakt `HansDither-<sha>.pdx.zip`; lokaler Build beim Nutzer optional
- [ ] T020 Gerätetest nach quickstart.md — OFFEN beim Nutzer

## Phase 7: Doku

- [x] T021 [P] arc42: Kap. 5, 6, 8, 9 + ADR-059 (Sync-Code + ID), ADR-060 (Sync im Hintergrund + Abgleich), 10, 11, 12
- [x] T022 [P] `STEUERUNG.md`: Stand-Zeile (buildNumber 45, bis Spec 014), Auswahlscreen (Statuszeile, Menü, Code-Screen, Server-Einträge, Plaketten, Hintergrund)
- [x] T023 [P] `README.md`: Feature-Liste
- [x] T024 spec.md Status, tasks.md abhaken

## Dependencies

T003 → T004/T005 → T011/T012/T014 → T015; T006–T009 unabhängig; Tests je Phase nach dem Code; T018 nach allen Code-Tasks; Doku parallel.
