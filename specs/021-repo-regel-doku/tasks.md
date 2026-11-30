# Tasks: Repo-Regel Doku (Spec 021)

**Input**: [spec.md](spec.md), [plan.md](plan.md)

## Phase A: Regeln

- [X] T001 Verfassung 1.4.0: Prinzip VI „Spec Kit, arc42 und Diagramme“, Prinzip III auf `docs/arc42/`, Workflow I–VI, Sync-Impact-Report (`.specify/memory/constitution.md`)
- [X] T002 [P] Abschnitt „Diagramme“ in `CLAUDE.md` und `AGENTS.md` außerhalb des Spec-Kit-Blocks

## Phase B: Werkzeug und CI

- [X] T003 `Tools/plantuml/` aus Pocket Concierge übernehmen, `README.md` mit Herkunft und Abgleich
- [X] T004 `.github/workflows/docs.yml` (CI „Docs“): apt Java/Graphviz/Schrift, Jar mit SHA-256 aus `plantuml.lock`, `pumldoc.py check --require-render`, pytest

## Phase C: arc42 nach docs/arc42

- [X] T005 `git mv arc42 docs/arc42`
- [X] T006 Pfade `arc42/…` → `docs/arc42/…` in allen Markdown-Dateien (ohne `.specify/presets/`), Links aus `adr/` nach `specs/` eine Ebene tiefer; Linkprüfung

## Phase D: Diagramme

- [X] T007 Kap. 5: Raumkette (C4-Komponente); Backend-Flussbild 5.4.2 entfaellt (doppelt zu C4 Ebene 3 in 5.4.1); vorhandene PlantUML auf lokale C4-Kopie, Klassendiagramm Undo (5.3.3) als C4-Komponente; Alias `title` (PlantUML-Schluesselwort) umbenannt
- [X] T008 Kap. 6: 10 Sequenzen als PlantUML, verdichtet
- [X] T009 Lokal: `pumldoc.py check --require-render` 0 Fehler, 0 Mermaid; `pytest -q Tools/plantuml`

## Phase E: Doku und Abschluss

- [X] T010 Kap. 2 (2.2, 2.4), AD-067 in Kap. 9, ADR-067; README-Hinweis
- [X] T011 Push, PR auf `main` (#10), CI, Playdate build und Docs grün
