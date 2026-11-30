<!-- SPECKIT START -->
For additional context about technologies to be used, project structure,
shell commands, and other important information, read the current plan
<!-- SPECKIT END -->

## Diagramme

Architektur als arc42 unter `docs/arc42/`, ein Kapitel je Datei (Verfassung, Prinzip III und VI). Alle Grafiken als PlantUML mit C4-PlantUML direkt im Markdown (```` ```plantuml ````-Blöcke), keine Bilder oder `.puml`-Dateien im Repo, kein Mermaid. Includes nur über Namen der lokalen Kopie in `Tools/plantuml/`: `!include C4_Container.puml` (bzw. `C4_Context`, `C4_Component`, `C4_Deployment`, `C4_Dynamic`, `C4_Sequence`) und `!include stil.puml`. DIN A4 hochkant (höchstens 800 × 1200 px), eher vertikal, wenige Elemente, Fokus auf das Warum. Prüfen: `PLANTUML_JAR=<jar> python3 Tools/plantuml/pumldoc.py check --require-render` (ohne Jar nur Syntax- und Mermaid-Prüfung); die CI „Docs“ rendert alles. Gerendert wird nur lokal (CI und Architektur-Seite), nie über fremde Online-Renderer.
