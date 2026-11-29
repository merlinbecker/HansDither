# Contract: TilemapView (UI) und Kurbelkette

## TV-01 Einstieg / Ausstieg

| Von | Geste | Nach |
|---|---|---|
| Tile View | B + Kurbel rückwärts (4 Ticks) | Frame-Verwaltung (unverändert, Spec 010) |
| Frame-Verwaltung | B + Kurbel rückwärts (4 Ticks), erst nach einem B-Release seit Betreten | **Tilemap-Ansicht** |
| Frame-Verwaltung | B + Kurbel vorwärts (4 Ticks), armiert | Tile View (unverändert) |
| Tilemap-Ansicht | B + Kurbel vorwärts (4 Ticks), erst nach einem B-Release seit Betreten | Frame-Verwaltung |

Beim Verlassen wird ein offener Umordnungs-Run geschlossen (`EditorRoom:endTileReorderRun`).

## TV-02 Darstellung

- Kopfzeile y = 4: `Tilemap N  A mark  D-pad/crank move  B+crank back`; ein Hinweis (`Tile 1 + 2 are fixed`) ersetzt sie 1,5 s lang.
- `playdate.ui.gridview` (Zellen 50 × 54 px, 8 Spalten, `drawInRect(0, 20, 400, 220)`), scrollt per `scrollToCell` dem Cursor nach.
- Zelle: Tile `drawScaled(…, 2)` (32 × 32), Rahmen um das Tile, Nummer zentriert darunter (`drawText`, Breite über `getTextSize`). Cursor = Rahmen um die Zelle; markiert = doppelter Innenrahmen.

## TV-03 Eingaben

| Eingabe | ohne Markierung | mit Markierung |
|---|---|---|
| Links/Rechts | Cursor ±1 innerhalb der Zeile | Tile ±1 (geklemmt: ≥ 3, ≤ N) |
| Hoch/Runter | Cursor ±8 (nur wenn Ziel existiert) | Tile ±8 als 8 Einzelschritte, an den Enden gestoppt |
| Kurbel ohne B, je 30° | Cursor ±1 (geklemmt 1..N) | Tile ±1 |
| A | markieren (auf 1/2: Hinweis, keine Markierung) | Markierung aufheben, Run schließen |
| B (ohne Kurbel) | — | — |
| Systemmenü | keine eigenen Einträge (FMV-Einträge entfernt) | dito |

Jeder Schritt mit Markierung ruft `EditorRoom:swapTiles(list[p], list[q])`; Cursor und Markierung folgen dem Tile.

## TV-04 Kurbel-Lesen (ADR-047)

`getCrankTicks(4)` und `getCrankChange()` werden in jedem `update()` genau einmal gelesen; nur der passende Wert wird ausgewertet (B gehalten → Ticks für Ausstieg; sonst Grad für Schritte).

## TV-05 Pause / Beenden

`main.lua`: in FrameManagementView und TilemapView setzt `gameWillPause` das nummerierte Pause-Bild des EditorRoom; `gameWillTerminate` speichert wie im Editor.
