# Tasks: Playdate-Build in der CI (Spec 016)

**Input**: spec.md, plan.md, research.md, contracts/artifact.md, quickstart.md
**Tests**: Workflow-Lauf auf dem PR (Job `verify` prüft das Artefakt); lokal Testbau mit SDK 3.1.2. Keine Headless-Test-Änderung (Source/ unverändert).

## Phase 1: Setup

- [x] T001 SDK-Version 3.1.2 und SHA-256 aus research.md R2 als `env` in `.github/workflows/pdx-build.yml` festlegen; Action-SHAs aus plan.md übernehmen

## Phase 2: User Story 1 - Build eines Pushs herunterladen (P1)

- [x] T002 [US1] Job `build` in `.github/workflows/pdx-build.yml`: Trigger, Rechte, Concurrency, Checkout, SDK-Download mit Prüfsumme nach `$RUNNER_TEMP`, `pdc Source "Hans Dither.pdx"`, ZIP, Upload (`archive: false`, 30 Tage)
- [x] T003 [US1] Job `verify` in `.github/workflows/pdx-build.yml`: Artefakt laden, Inhalt gegen contracts/artifact.md prüfen
- [x] T004 [US1] Lokale Probe: Download-/Build-/ZIP-Schritte des Workflows als Skript im Scratchpad ausführen, ZIP-Inhalt prüfen; YAML parsen

## Phase 3: User Story 2 - Build eines Pull Requests (P2)

- [x] T005 [US2] `if`-Bedingung gegen Fork-PRs im Job `build`

## Phase 4: User Story 3 - Release bei Tag (P3)

- [x] T006 [US3] Job `release` (`contents: write`, nur `refs/tags/v*`): Release anlegen falls fehlend, ZIP mit `--clobber` anhängen

## Phase 5: Doku und Abschluss

- [x] T007 [P] Abschnitt „Build aus der CI laden“ in `README.md`
- [x] T008 [P] Abschnitt „Build aus der CI laden“ in `STEUERUNG.md`
- [x] T009 [P] `docs/arc42/adr/ADR-061-pdx-Build-in-der-CI.md` + AD-061 in `docs/arc42/09-architekturentscheidungen.md`
- [x] T010 [P] `docs/arc42/07-verteilungssicht.md` (CI baut pdx) und `docs/arc42/11-risiken-und-technische-schulden.md` (T-B5 erledigt, neues Risiko SDK-Quelle/Lizenz)
- [x] T011 Kopfkommentar von `.github/workflows/ci.yml` auf pdx-build.yml verweisen lassen (Jobs unverändert, FR-009)
- [ ] T012 Commit, Push, PR gegen `main`; Lauf beobachten, Fehler beheben bis Artefakt vorhanden (SC-001, Q1)
  - Push-Lauf 46266010006 grün (build + verify), Artefakt `HansDither-9af7818.pdx.zip`, 183 KB, nur `Hans Dither.pdx/`. Erster Lauf scheiterte im verify-Job (download-artifact entpackte das ZIP), behoben mit `skip-decompress: true`.
  - **Offen (Nutzer)**: PR anlegen. Das PAT des Bau-Servers darf keine Pull Requests erstellen (`createPullRequest` verweigert). Owner: Nutzer; Trigger: PAT-Freigabe „Pull requests: write“ oder PR per Hand.

## Abhängigkeiten

T001 → T002 → T003 → T005 → T006; T004 nach T002; T007–T010 parallel; T012 zuletzt.
