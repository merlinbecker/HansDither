# Implementation Plan: Repo-Regel Doku – arc42 unter docs/arc42, Diagramme als PlantUML C4

**Branch**: `021-repo-regel-doku` | **Date**: 2026-11-30 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/021-repo-regel-doku/spec.md`

## Summary

arc42 zieht per `git mv` nach `docs/arc42/`, damit die Architektur-Seite es findet; alle Pfade und Links im Repo werden angepasst. Das PlantUML-Werkzeug aus Pocket Concierge kommt nach `Tools/plantuml/`, eine neue CI „Docs“ rendert alle ```` ```plantuml ````-Blöcke lokal und verbietet Mermaid. Die 12 Mermaid-Diagramme in Kap. 5 und 6 werden PlantUML (C4-Container bzw. Sequenz) und dabei auf das Warum verdichtet. Verfassung 1.4.0 mit neuem Prinzip VI, CLAUDE.md/AGENTS.md mit Abschnitt „Diagramme“, ADR-067.

## Technical Context

**Language/Version**: Markdown, PlantUML 1.2026.10 (MIT-Jar), C4-PlantUML v2.14.0 (lokale Kopie), Python 3.12 (pumldoc, nur Standardbibliothek; Tests mit pytest)

**Primary Dependencies**: in der CI Java (default-jre-headless), Graphviz, fonts-dejavu-core aus apt; Jar von Maven Central mit SHA-256 aus `plantuml.lock`

**Testing**: `PLANTUML_JAR=<jar> python3 Tools/plantuml/pumldoc.py check --require-render`, `python3 -m pytest -q Tools/plantuml`

**Constraints**: kein fremder Online-Renderer; Diagramme ≤ 800 × 1200 px; Includes nur `C4_*.puml` und `stil.puml`

**Scale/Scope**: 12 Diagramme, `git mv` von 13 Kapitel-/ADR-Ordnern, Pfadanpassung in rund 50 Dateien

## Constitution Check

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | ✅ N/A: kein Gerätecode |
| II. Native Formate | ✅ N/A |
| III. arc42 | ✅ Pfad auf `docs/arc42/` angepasst; ADR-067, AD-067, Kap. 2 |
| IV. Einfachheit | ✅ Werkzeug unverändert übernommen statt neu gebaut; Diagramme verdichtet |
| V. Testpflicht | ✅ Keine Änderung an `Source/*.lua`; Gates laufen in der CI trotzdem. buildNumber unverändert |
| VI. (neu) Diagramme | ✅ Ziel dieser Spec |

**Post-Design-Re-Check**: ✅ keine Verletzung.

## Architektur-Arbeitsprodukte (iSAQB-Preset)

| Checkpoint | Stand |
|---|---|
| Randbedingungen (Kap. 2) | 2.2 Dokumentation: arc42 unter `docs/arc42/`, Diagramme PlantUML C4; 2.4 Prinzip VI |
| Bausteinsicht (Kap. 5) | Diagramme 5.1 (Raumkette) und Backend als PlantUML |
| Laufzeitsicht (Kap. 6) | 10 Sequenzen als PlantUML, verdichtet |
| Entscheidungen (Kap. 9) | AD-067 + ADR-067 |
| Verteilung, Risiken | N/A |

## Entscheidungen im Entwurf

- **Ort Werkzeug**: `Tools/plantuml/` (siehe Spec, Befund 4).
- **Jar in der CI**: Schritt im Workflow liest `PLANTUML_URL` und `PLANTUML_SHA256` mit `grep` aus `plantuml.lock` (nie `source`), lädt mit `curl`, prüft mit `sha256sum -c`, Cache-Schlüssel = Hash der Lock-Datei.
- **Diagrammstil**: Sequenzen mit `!include stil.puml`, `autonumber` nur, wo der Text auf Schritte verweist; wenige Teilnehmer, Nachrichten in Fachsprache („prüft PIN, sperrt nach 3 Fehlversuchen“) statt SQL. Strukturen mit `C4_Container.puml` bzw. `C4_Component.puml`.
- **Links**: Perl-Ersetzung `(?<![\w/.-])arc42/` → `docs/arc42/` in allen getrackten Markdown-Dateien außer `.specify/presets/`; in `docs/arc42/adr/` `](../../` → `](../../../`.

## Phasen

- **A**: Verfassung, CLAUDE.md, AGENTS.md
- **B**: `Tools/plantuml/` + README, `.github/workflows/docs.yml`
- **C**: `git mv arc42 docs/arc42`, Pfade und Links
- **D**: Diagramme umstellen, lokal rendern und prüfen
- **E**: Kap. 2, AD-067, ADR-067, README; Push, PR, CI

## Project Structure

```text
specs/021-repo-regel-doku/     spec, plan, tasks
.specify/memory/constitution.md   Prinzip VI, 1.4.0
CLAUDE.md, AGENTS.md            Abschnitt „Diagramme“
Tools/plantuml/                 pumldoc.py, test_pumldoc.py, stil.puml, plantuml.lock, c4/, README.md
.github/workflows/docs.yml      CI „Docs“
docs/arc42/                     (vorher arc42/)
```
