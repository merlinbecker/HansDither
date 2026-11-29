# ADR-050: Kurbelrichtung unterscheidet Upload und Download

## Status
✅ **Umgesetzt** (Spec 012) — `Source/SelectionRoom.lua` (`handleCrank`,
`getCrankAccumDegrees`, `applyLibraryChange`), `Source/SyncService.lua`
(`gestureFromDegrees`, `drawGesture`, `startDownload`).

## Kontext
Seit Spec 004 startet eine 720°-Kurbeldrehung im Uhrzeigersinn den Upload des
selektierten Bildes. Spec 004 hatte das Gegenstück (gegen den Uhrzeigersinn)
als „Pairing zurücksetzen“ erwogen und als Out of Scope geparkt (FR-013). Der
Nutzer wünscht: „einmal im Uhrzeigersinn ist hochladen, einmal gegen den
Uhrzeigersinn ist runterladen. Das muss so dargestellt werden, dass der
Nutzer es versteht.“ Das System-Menü hat keinen freien Slot (Spec 004 R1).

## Entscheidungs-Treiber
- Beide Richtungen auf derselben Geste, ohne versehentliches Auslösen.
- Klare Anzeige (Richtung, Fortschritt), ASCII-Texte (Systemfont, Spec 004 R14).
- Download braucht kein selektiertes Bild (auch bei leerer Bibliothek nutzbar).
- CR-01/AD-047: `getCrankChange()` jeden Frame lesen.

## Optionen

| Option | Vorteile | Nachteile |
|---|---|---|
| **A: Ein vorzeichenbehafteter Akkumulator ±720°** | Spiegelbildlich zur bewährten Upload-Geste; Richtungswechsel muss durch 0 → Wackeln löst nichts aus; eine Zahl steuert Anzeige und Auslösen | Upload-Fortschritt muss auf „+ New Image“ geklemmt werden |
| B: Zwei getrennte Akkumulatoren | Unabhängige Richtungen | Hin-und-her summiert sich in beiden → versehentliches Auslösen |
| C: Download über Menü/Taste | Keine Gestenverwechslung | Kein freier Menüslot; widerspricht dem Nutzerwunsch |

## Entscheidung
**Option A.** `crankAccumDegrees ∈ [−720, +720]`; positiv nur bei
selektiertem Bild; +720 → `SyncService:startSync(id)`, −720 →
`SyncService:startDownload()`, danach 0; Selektionswechsel → 0; gesperrt
(→ 0) bei Dialog, Tastatur, laufendem Sync oder offener Liste/Ergebnis.
Anzeige ab |acc| ≥ 15°: mittige Box mit Ring (`gfx.drawArc`, Upload ab 12 Uhr
im Uhrzeigersinn, Download gegen den Uhrzeigersinn), Pfeil hoch/runter
(`fillTriangle` + `fillRect`), `UPLOAD`/`DOWNLOAD`, Prozent. Erstnutzungs-
Hinweis „crank fwd: upload / back: download“ mit `playdate.ui.crankIndicator`.

## Konsequenzen
- Spec 004 FR-013 („Reset per Gegenrichtung“) ist endgültig durch Download belegt.
- Headless-Tests: Richtungserkennung, Klemmen auf „+ New Image“,
  Richtungswechsel, Wackeln.
- Feinverhalten (Gefühl, Lesbarkeit der Box) nur am Gerät prüfbar
  (quickstart.md Q1, Q3, Q10, Q11).
