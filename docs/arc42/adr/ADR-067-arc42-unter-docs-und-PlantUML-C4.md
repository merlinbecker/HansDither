# ADR-067: arc42 unter docs/arc42, Diagramme nur als PlantUML C4

## Status
✅ **Umgesetzt** (Spec 021) — `docs/arc42/`, `Tools/plantuml/`,
`.github/workflows/docs.yml`, Verfassung 1.4.0 (Prinzip VI), `CLAUDE.md`, `AGENTS.md`.

## Kontext
Für alle Repos gilt eine Regel des Nutzers: Spec Kit, arc42 mit einer Datei je
Kapitel, alle Grafiken als PlantUML mit C4-PlantUML direkt im Markdown (keine
Bilder, keine `.puml`-Dateien, kein Mermaid), DIN A4 hochkant mit wenigen
Elementen und Fokus auf das Warum, gerendert nur lokal.

Stand vorher: arc42 lag unter `arc42/` im Wurzelverzeichnis, Kap. 5 und 6
enthielten 12 Mermaid-Diagramme (oft mit SQL und Funktionsnamen), die
vorhandenen PlantUML-Blöcke nutzten die Standardbibliothek (`!include <C4/…>`).
Die Architektur-Seite der Bau-Umgebung liest arc42 nur aus `docs/arc42/`
(ohne Unterordner) und rendert nur PlantUML, lokal.

## Entscheidung
- arc42 per `git mv` nach `docs/arc42/`; alle Pfade und Links im Repo
  (auch in alten Specs) zeigen dorthin.
- PlantUML-Werkzeug aus Pocket Concierge übernommen: `Tools/plantuml/`
  (`pumldoc.py`, Tests, `stil.puml`, `plantuml.lock`, C4-PlantUML v2.14.0 MIT).
- Neue CI „Docs“: Java, Graphviz und Schrift aus apt, `plantuml.jar`
  (MIT-Variante) mit Version und SHA-256 aus `plantuml.lock`,
  `pumldoc.py check --require-render` (Rendern, ≤ 800 × 1200 px, kein Mermaid), pytest.
- Diagramme: Strukturen als C4, Abläufe als Sequenz. Beim Umstellen verdichtet:
  Fachsprache statt SQL, eine Notiz je Diagramm mit dem Warum. Ein doppeltes
  Backend-Flussbild (5.4.2) entfällt, das Klassendiagramm des Undo-Subsystems
  (5.3.3) wird ein kleines Komponentendiagramm.

## Alternativen
- arc42 im Wurzelverzeichnis lassen und den Generator erweitern: betrifft ein
  anderes Repo und alle anderen Repos der Regel; der feste Ort ist einfacher.
- Ordner `tools/` (klein) wie im Vorbild: fiele auf macOS mit dem vorhandenen
  `Tools/` zusammen.
- Online-Renderer (z. B. öffentlicher PlantUML-Server): durch die Regel ausgeschlossen.

## Konsequenzen
- Mermaid oder zu große Diagramme machen die CI „Docs“ rot.
- Einzel-ADRs (`docs/arc42/adr/`) erscheinen nicht auf der Architektur-Seite;
  Kap. 9 fasst jede Entscheidung zusammen und verlinkt das ADR.
- Keine Änderung an Gerätecode oder Backend; `buildNumber` unverändert.
