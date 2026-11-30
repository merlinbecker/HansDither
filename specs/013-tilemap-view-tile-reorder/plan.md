# Implementation Plan: Tilemap-Ansicht mit Nummerierung und Umordnen von Tiles

**Branch**: `feature/0.4` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/013-tilemap-view-tile-reorder/spec.md`

## Summary

Eine neue Ansicht `TilemapView` (dritte Stufe der Kurbelkette Tile View → Frame-Verwaltung → Tilemap) zeigt alle Tiles eines Bildes als nummeriertes Raster und lässt sie mit derselben Bedienlogik wie die Frame-Verwaltung (A markieren, D-Pad/Kurbel verschieben) umordnen. Die Nummer eines Tiles ist überall (Tilemap-Ansicht, Pause, Picker, Pipette) sein **Rang in der kanonischen Reihe** {1, 2} ∪ {verwendete Tiles}, aufsteigend nach internem Index — das ist exakt der Index nach `pruneUnusedTilesLayered` beim Speichern. Ein Verschiebe-Schritt tauscht zwei interne Indizes vollständig (Bild in der Imagetable, alle Ebenen-Positionen aller Frames, flacher Composite-Cache, `hashIndex`, Pipetten-Auswahl) im neuen, SDK-freien Modul `TileOrder.lua`. Weil die Speicherbereinigung aufsteigend nach internem Index arbeitet, überlebt die Reihenfolge das Speichern ohne Formatänderung. Zusätzlich behält ein Zoom-Commit die Nummer eines nur einmal verwendeten Tiles (Bild wird unter dem alten Index ersetzt statt neu angehängt). Umordnen ist ein Undo-Eintrag (Spec 011).

## Technical Context

**Language/Version**: Lua (Playdate SDK, Standard-Lua-Syntax für Headless-Tests; CI: Lua 5.4)

**Primary Dependencies**: Playdate SDK CoreLibs (`graphics`, `ui` — `playdate.ui.gridview`, `imagetable:setImage/getImage`, `image:drawScaled`, `getTextSize`, `getCrankTicks`/`getCrankChange`)

**Storage**: unverändert — `saves/<id>/sheet.pdi` + `frames.json` v1.1 (Spec 001/010). Keine Formatänderung.

**Testing**: `tests/headless_tests.lua` (strikte SDK-Mocks) in der CI; Backend `backend/tests/run_tests.php`. Gate 2 (`pdc`) lokal beim Nutzer.

**Target Platform**: Playdate (Gerät + Simulator); Backend PHP 8.x (nur Test, kein Code-Umbau)

**Project Type**: Embedded-App (Playdate) + bestehendes Web-Backend

**Performance Goals**: Ein Verschiebe-Schritt ≤ ~20 000 Tabellenvergleiche (12 Frames × 3 Ebenen × 375 + Cache) — unter einem Frame auf dem Gerät.

**Constraints**: Eingabe nur D-Pad/A/B/Kurbel; 400×240 1-Bit; keine neue Abhängigkeit, kein neues Datenformat.

**Scale/Scope**: bis 12 Frames, 3 Ebenen, theoretisch einige hundert Tiles.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | ✅ Raster über `playdate.ui.gridview` (wie Frame-Verwaltung), Vergrößerung über `image:drawScaled`, Nummern über Systemschrift (`drawText`/`getTextSize`), Tile-Tausch über `imagetable:setImage`. Kein Eigenbau-Widget, keine eigene Schrift (research.md R7). |
| II. Native Formate & PDI | ✅ Kein neues Format. Reihenfolge lebt im bestehenden `sheet.pdi` + Indizes in `frames.json`. Dedup bleibt: Zoom-Commit prüft zuerst den Hash; Nummernerhalt erzeugt nie ein Duplikat (R5). Ungenutzte Tiles werden weiter entfernt. |
| III. arc42 | ✅ Kap. 4, 5, 6, 8, 9 (ADR-056, ADR-057), 10, 11, 12 im selben Änderungsschnitt; STEUERUNG.md. |
| IV. Einfachheit | ✅ Ein neuer Room nach bestehendem Muster (FrameManagementView), ein kleines reines Modul (`TileOrder`). Kein Löschen/Duplizieren von Tiles (YAGNI). Undo ohne Umnummerierung älterer Einträge (LIFO-Argument, R6). |
| V. Testpflicht | ✅ Neue Logik headless testbar (TileOrder rein, TilemapView über Mocks). `buildNumber` +1. `pdc`-Gate kann hier nicht laufen → offener Punkt im Bericht (wie Spec 012). |

**Post-Design-Re-Check**: unverändert ✅ (keine Verletzungen, Complexity Tracking leer).

## Project Structure

### Documentation (this feature)

```text
specs/013-tilemap-view-tile-reorder/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md          # inkl. Gerätetest-Checkliste
├── contracts/
│   ├── tilemap-view.md    # UI-Vertrag der neuen Ansicht + Kurbelkette
│   └── tile-order.md      # Modul-/Methodenvertrag (TileOrder, EditorRoom, FMV)
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
Source/
├── TileOrder.lua           # NEU: kanonische Reihe, Nummern, swapRaw (rein, SDK-frei bis auf imagetable)
├── TilemapView.lua         # NEU: Room "Tilemap" (gridview, Markieren/Verschieben)
├── FrameManagementView.lua # B + Kurbel rückwärts -> TilemapView; init(+tilemapView)
├── EditorRoom.lua          # swapTiles/endTileReorderRun, Undo "reorderTiles", Nummern in Picker/Pipette/Pause, Nummernerhalt beim Commit
├── UndoHistory.lua         # referencesTile(idx) für gelöschte-Frame-Snapshots; Doku neuer Eintragsart
├── main.lua                # Import/Init TilemapView; Terminate-Save + Pause-Bild auch in FMV/Tilemap
└── pdxinfo                 # buildNumber +1
tests/headless_tests.lua    # neue Abschnitte Spec 013 + angepasste Picker-/Pause-Erwartungen
backend/tests/run_tests.php # Test: Sheet-Reihenfolge bleibt beim Rendern erhalten
docs/arc42/…, docs/arc42/adr/ADR-056…, ADR-057…, STEUERUNG.md, README.md
```

**Structure Decision**: bestehende Single-Project-Struktur; neue Dateien folgen dem Room-/Modul-Muster aus Spec 010/011.

## Complexity Tracking

Keine Verletzungen.
