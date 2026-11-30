# Feature Specification: Repo-Regel Doku – arc42 unter docs/arc42, Diagramme als PlantUML C4

**Feature Branch**: `021-repo-regel-doku` (von `main` = 69a5352)

**Created**: 2026-11-30

**Status**: Implemented (Review und Merge durch den Nutzer)

**Input**: Regel des Nutzers für alle Repos: Spec Kit; arc42 mit einer Markdown-Datei je Kapitel; alle Grafiken als PlantUML mit C4-PlantUML direkt im Markdown (```` ```plantuml ````-Blöcke), keine Bilder oder `.puml`-Dateien, kein Mermaid; DIN A4 hochkant (höchstens 800 × 1200 px), eher vertikal, wenige Elemente, Fokus auf das Warum; gerendert wird nur lokal (CI und Architektur-Seite), nie über fremde Online-Renderer. Vorbild ist das Repo Pocket Concierge (Verfassung Prinzip VIII, `tools/plantuml/`, CI „Docs“).

## Befund (Stand main 69a5352)

1. **Diagramme**: 12 Mermaid-Blöcke, alle in arc42: 2 in Kap. 5 (Raumkette, Backend-Bausteine), 10 Sequenzen in Kap. 6. Viele davon zeigen SQL-Anweisungen und Funktionsnamen statt des Zwecks. Specs, README und weitere Doku enthalten kein Mermaid.
2. **Ort von arc42**: `arc42/` im Wurzelverzeichnis, ADRs in `arc42/adr/`. Der Generator der Architektur-Seite (Pocket Concierge, `host/lib/archsite/build.py`) liest fest `ARC42_DIR = "docs/arc42/"` und dort nur Dateien direkt im Ordner (keine Unterordner). `arc42/` im Wurzelverzeichnis wird nicht erkannt; die Seite meldet „kein arc42“.
3. **Werkzeug**: Es gibt keine PlantUML-Prüfung und keine CI für Doku.
4. **Groß-/Kleinschreibung**: Das Repo hat bereits `Tools/` (groß, `Tools/Importer/`). Ein zweiter Ordner `tools/` würde auf macOS (Dateisystem ohne Unterscheidung von Groß-/Kleinschreibung) mit `Tools/` zusammenfallen.

## Clarifications

### Session 2026-11-30 (autonom getroffene Annahmen)

- Q: Wohin mit arc42? → A: Nach `docs/arc42/` (`git mv`, Historie bleibt). Die ADRs ziehen mit nach `docs/arc42/adr/`. Die Architektur-Seite zeigt die Kapitel; Einzel-ADRs in `adr/` zeigt sie nicht (der Generator liest keine Unterordner), Kap. 9 fasst jede Entscheidung aber selbst zusammen. Alle Pfade und Links im Repo (auch in alten Specs) werden auf `docs/arc42/` angepasst, damit nichts ins Leere zeigt.
- Q: Wohin mit dem PlantUML-Werkzeug? → A: Nach `Tools/plantuml/` statt `tools/plantuml/`, weil `Tools/` schon existiert (Befund 4). `pumldoc.py` findet `c4/` und `stil.puml` relativ zu sich selbst; der Ort ist frei. Die Architektur-Seite nutzt ihr eigenes Werkzeug aus Pocket Concierge, nicht dieses.
- Q: Inhalt von `Tools/plantuml/`? → A: Unveränderte Kopie aus Pocket Concierge: `pumldoc.py`, `test_pumldoc.py`, `stil.puml`, `plantuml.lock`, `c4/` (C4-PlantUML v2.14.0, MIT, mit LICENSE und VERSION). Neu: `README.md` mit Herkunft und Abgleich.
- Q: CI? → A: Neuer Workflow `.github/workflows/docs.yml` („Docs“) wie in Pocket Concierge: Java, Graphviz und Schrift aus apt, `plantuml.jar` (MIT) mit Version und SHA-256 aus `plantuml.lock`, `pumldoc.py check --require-render`, `pytest` für `pumldoc`. Das Laden der Jar steht direkt im Workflow (in Pocket Concierge liegt es in `host/lib/architektur.sh`, das es hier nicht gibt).
- Q: Wie weit umbauen? → A: Jedes Mermaid-Diagramm wird PlantUML (Strukturen als C4, Abläufe als Sequenz mit `stil.puml`) und dabei verdichtet: Zweck und Grenzen statt SQL und Funktionsnamen. Details, die nur im Code stimmen müssen, bleiben im Text oder entfallen, wenn der Text sie schon nennt. Das Backend-Bausteindiagramm wird ein C4-Containerdiagramm. Die beiden Backend-Szenarien „Login“ und „Pairing“ bleiben getrennt, werden aber kurz.
- Q: Verfassung? → A: Neues Prinzip VI „Spec Kit, arc42 und Diagramme“ mit dem Wortlaut aus Pocket Concierge (sinngemäß); Prinzip III nennt `docs/arc42/`. MINOR: 1.3.0 → 1.4.0.
- Q: CLAUDE.md und AGENTS.md? → A: Beide enthalten bisher nur den Spec-Kit-Verweis. Ergänzt wird je ein kurzer Abschnitt „Diagramme“ außerhalb des Spec-Kit-Blocks.
- Q: Devlog? → A: Das Repo führt kein Devlog; Entscheidungen stehen als ADR. Neu: ADR-067 und AD-067 in Kap. 9.
- Q: buildNumber? → A: Unverändert (reine Doku und CI).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Architektur auf der Architektur-Seite (Priority: P1)

Als Nutzer öffne ich die Architektur-Seite und sehe für Hans Dither die arc42-Kapitel mit gerenderten Diagrammen.

**Independent Test**: Nach dem Merge zeigt die Seite für Hans Dither die zwölf Kapitel statt „kein arc42“.

**Acceptance Scenarios**:

1. **Given** der Branch ist gemergt, **When** der Generator läuft, **Then** findet er `docs/arc42/01-…` bis `12-…`.
2. **Given** ein Kapitel mit Diagramm, **When** es gerendert wird, **Then** erscheint ein Bild, kein Quelltext und keine Fehlermeldung.

### User Story 2 - Diagramme, die das Warum zeigen (Priority: P1)

Als Leser verstehe ich aus jedem Diagramm in Kap. 5 und 6 den Zweck des Ablaufs, ohne SQL lesen zu müssen; jedes passt auf eine A4-Seite hochkant.

**Acceptance Scenarios**:

1. **Given** ein beliebiges Diagramm, **When** `pumldoc.py check --require-render` läuft, **Then** ist es höchstens 800 × 1200 px groß und fehlerfrei.

### User Story 3 - Die Regel bleibt eingehalten (Priority: P2)

Als Entwickler bekomme ich eine rote CI, wenn ich Mermaid einchecke oder ein Diagramm zu groß bzw. kaputt ist.

**Acceptance Scenarios**:

1. **Given** ein Push mit einem ```` ```mermaid ````-Block, **When** die CI „Docs“ läuft, **Then** schlägt sie fehl.

### Edge Cases

- Alte Specs nennen `arc42/…` als Pfad im Text: werden mit angepasst, sonst führen sie ins Leere.
- `.specify/presets/` erwähnt „arc42/iSAQB“ als Begriff, keinen Pfad: bleibt.
- Relative Links aus `adr/` nach `specs/` brauchen nach dem Umzug eine Ebene mehr (`../../../specs/`).

## Requirements *(mandatory)*

- **FR-001**: Verfassung: neues Prinzip VI „Spec Kit, arc42 und Diagramme“, Prinzip III nennt `docs/arc42/`, Version 1.4.0 mit Sync-Impact-Report.
- **FR-002**: `CLAUDE.md` und `AGENTS.md` mit Abschnitt „Diagramme“.
- **FR-003**: `Tools/plantuml/` als Kopie aus Pocket Concierge mit Herkunft in `README.md` und `c4/VERSION`.
- **FR-004**: CI „Docs“ (`.github/workflows/docs.yml`): rendert alle Diagramme lokal, prüft Größe und Mermaid-Verbot, führt die Tests von `pumldoc` aus. Kein fremder Online-Renderer.
- **FR-005**: Alle 12 Mermaid-Diagramme als PlantUML (C4 bzw. Sequenz), verdichtet; danach 0 Mermaid im Repo. Umsetzung: 11 umgestellt, 1 doppeltes (Backend-Flussbild 5.4.2) entfällt; die 6 vorhandenen PlantUML-Blöcke nutzen jetzt die lokale C4-Kopie, das Klassendiagramm 5.3.3 wurde ein C4-Komponentendiagramm.
- **FR-006**: arc42 liegt unter `docs/arc42/`; alle Pfade und Links im Repo zeigen dorthin.
- **FR-007**: ADR-067 und AD-067 in Kap. 9; Kap. 2 bzw. 8 nennen die Doku-Regel, soweit betroffen.
- **FR-008**: `PLANTUML_JAR=… python3 Tools/plantuml/pumldoc.py check --require-render` meldet 0 Fehler und 0 Mermaid.

### Key Entities

- **Diagramm-Block**: ```` ```plantuml ````-Block mit `@startuml … @enduml`, Includes nur `C4_*.puml` und `stil.puml`.

## Success Criteria *(mandatory)*

- **SC-001**: 0 Mermaid-Blöcke, 0 Fehler in `pumldoc.py check --require-render`.
- **SC-002**: CI „Docs“ und CI grün auf dem PR.
- **SC-003**: Kein Link im Repo zeigt mehr auf `arc42/` im Wurzelverzeichnis.

## Betroffene arc42-Kapitel

Kap. 2 (Randbedingungen: Doku-Regel), Kap. 5 und 6 (Diagramme), Kap. 8 (Doku als Konzept, falls vorhanden), Kap. 9 (AD-067, ADR-067).

## Nachtrag: kaputte relative Links (2026-11-30)

Der Link-Check der Architektur-Seite fand 13 kaputte relative Links, ohne eigene Spec behoben (Branch `fix-doku-links`):

- ADR-025 bis ADR-028 (`docs/arc42/adr/`): Verweise auf `plan.md`, `research.md` und `contracts/backend-api.md` zeigen jetzt auf `specs/005-backend-service/`, die Verweise auf `auth.php`, `validation.php` und `renderer.php` auf `backend/includes/`. Anker an die tatsaechlichen Ueberschriften angepasst: PIN-Hashing steht in R4 (PIN-Authentifizierung), Dateivalidierung in R2, PNG-Rendering in R3, E-08 mit vollem Ueberschriften-Anker.
- `specs/004`, `005` und `010` `checklists/requirements.md`: Link auf `../spec.md`.
- `specs/010-…/research.md`: ADR-043 liegt unter `docs/arc42/adr/`.
