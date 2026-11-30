# PlantUML-Werkzeug (Spec 021)

Prüft und rendert die ```` ```plantuml ````-Blöcke in den Markdown-Dateien dieses Repos lokal
(Verfassung, Prinzip VI). Kein fremder Online-Renderer.

```sh
PLANTUML_JAR=/pfad/zu/plantuml-mit-1.2026.10.jar python3 Tools/plantuml/pumldoc.py check --require-render
python3 Tools/plantuml/pumldoc.py render docs/arc42/06-laufzeitsicht.md --out /tmp/svg   # Vorschau
python3 -m pytest -q Tools/plantuml
```

Ohne Jar prüft `check` nur Mermaid-Verbot, Rahmen und Includes. Mit Jar zusätzlich, dass jedes Diagramm
fehlerfrei rendert und auf DIN A4 hochkant passt (höchstens 800 × 1200 px). Gebraucht werden Java und
Graphviz; die Jar (MIT-Variante) steht mit Version und SHA-256 in `plantuml.lock`.

## Herkunft

Kopie aus dem Repo Pocket Concierge (`tools/plantuml/`, dort Spec 019; Verweise auf
„Spec 019“ und `host/lib/archsite` in den Dateien beziehen sich auf jenes Repo):

- `pumldoc.py`, `test_pumldoc.py`, `stil.puml`, `plantuml.lock`
- `c4/`: C4-PlantUML v2.14.0 (MIT, siehe `c4/LICENSE`), Quelle und Prüfsumme in `c4/VERSION`

Einzige Änderung: Die Meldung zu Mermaid in `pumldoc.py` nennt Prinzip VI (Verfassung dieses Repos)
statt VIII.

Hier liegt der Ordner unter `Tools/` statt `tools/`, weil es `Tools/` schon gibt und beide Namen auf
macOS zusammenfallen würden. Abgleich: Dateien aus Pocket Concierge erneut kopieren und die CI „Docs“
laufen lassen.
