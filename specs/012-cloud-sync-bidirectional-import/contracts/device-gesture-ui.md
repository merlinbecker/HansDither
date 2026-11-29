# Contract: Kurbel-Geste und Download-UI (SelectionRoom ↔ SyncService)

**Feature**: 012 | **Date**: 2026-11-29 | Ersetzt Abschnitt 1 von `specs/004-backend-sync/contracts/sync-protocol.md`.

## G-01 Akkumulator (SelectionRoom)

```
change = playdate.getCrankChange()          -- jeden Frame lesen (Drain)
if gesperrt (Dialog, Tastatur, Sync läuft, Overlay/Liste/Ergebnis offen): acc = 0
acc = clamp(acc + change, -720, +720)
if Cursor nicht auf einem Bild: acc = min(acc, 0)
acc >= +720 -> acc = 0; SyncService:startSync(entry.id)   -- Upload
acc <= -720 -> acc = 0; SyncService:startDownload()       -- Download
Selektionswechsel -> acc = 0
```

## G-02 Anzeige

`SyncService:gestureFromDegrees(acc)` → `nil` bei |acc| < 15, sonst `{ direction = "upload"|"download", fraction = |acc|/720 }`.

`SyncService:drawGesture(gesture)` zeichnet mittig eine weiße Box mit Rahmen:

- Ring (Radius 24) als Grundkreis + `gfx.drawArc` des Fortschritts: Upload im Uhrzeigersinn ab 12 Uhr (`0 → 360·f`), Download gegen den Uhrzeigersinn (`360 − 360·f → 360`), Linienstärke 4.
- Im Ring: Pfeil hoch (Upload) bzw. runter (Download) aus `fillTriangle` + `fillRect`.
- Rechts daneben: `UPLOAD` / `DOWNLOAD`, darunter `NN%` und `keep cranking` bzw. ab 100 % nichts (Auslösen).
- Erstnutzungs-Hinweis (bis zur ersten Kurbelbewegung): `crank fwd: upload / back: download` + `playdate.ui.crankIndicator`.

## G-03 Download-Liste (modal, Vollbild)

- Titel `Download from hans-dither.de`, bis zu 7 Zeilen, Cursor `>`; je Zeile `<name>` links, rechts `NEW` / `UPDATED` / `UPDATED -> copy` / `NEW` (nie copy bei new).
- Hoch/Runter bewegen (mit Scrollen), **A** lädt den markierten Eintrag, **B** schließt.
- SelectionRoom leitet A/B/Hoch/Runter an `SyncService:handleButton(name)` weiter, solange `SyncService:isModal()` wahr ist.

## G-04 Ergebnis-Screen

`Downloaded: <targetName>`, optional `saved as copy (local changes kept)`, `(B) close`. Nach dem Schließen: `SyncService:consumeLibraryChange()` liefert einmalig die neue Bild-ID → SelectionRoom lädt die Einträge neu und selektiert sie.
