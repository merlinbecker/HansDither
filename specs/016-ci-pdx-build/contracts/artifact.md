# Contract: Build-Artefakt

| Eigenschaft | Wert |
|-------------|------|
| Artefakt-/Dateiname | `HansDither-<erste 7 Zeichen des Commit-SHA>.pdx.zip` |
| Inhalt | ausschließlich `Hans Dither.pdx/` (mit `main.pdz`, `pdxinfo`, `images/`, `data/` …) |
| Nicht enthalten | jede Datei aus dem Playdate SDK außerhalb dessen, was pdc ins .pdx kompiliert |
| Aufbewahrung | 30 Tage (Artefakt), dauerhaft (Release-Anhang bei Tag `v*`) |
| Release-Anhang | gleiche Datei am Release `<tag>`; erneuter Lauf ersetzt sie (`--clobber`) |
