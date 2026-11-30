# 11. Risiken und technische Schulden

## 11.1 Risiken

| ID | Risiko | Auswirkung | Gegenmassnahme |
|---|---|---|---|
| R-03 | Hardwareperformance bei wachsendem Umfang | Eingabeverzoegerung | Redraw-Pfade eng halten, Datenstrukturen simpel halten; Frame-Wechsel ohne Bildkopien |
| R-05 | Fehlendes automatisiertes Test-Setup | Regressionen bleiben spaet sichtbar | Reproduzierbare manuelle Testmatrix (quickstart-Szenarien je Spec) und spaeter Skripttests |
| R-06 | Mappingfehler im Zoom-Slot-Commit | Tile-Aenderungen landen an falscher Frame-Position | Slot-/frameIndexPos-Mapping zentral halten und mit Randfaellen (out-of-bounds-Ecken) testen |
| R-07 | Zustandsdrift showGrid vs. showGridLines | Inkonsistente Rasterdarstellung zwischen EditorRoom und ZoomRoom | showGrid immer im Zoomkontext uebergeben (QS-07) |
| R-08 | Restblockierung bei finalem Datastore read/write | Kurzzeitige Hiccups trotz inkrementeller Vorbereitung | Finale Phase sichtbar markieren, Datenmengen beobachten |
| R-13 | Unbegrenzte Bildanzahl + bis zu 12 Frames pro Bild; Imagetable waechst beim Malen ohne Kompaktierung | Wachsende PDI-/JSON-Groessen, laengere Ladezeiten im Auswahlscreen | Vorschaubilder separat persistieren, Bilder lazy laden, Fortschrittsanzeige beibehalten; Imagetable-Wachstum bei intensivem Detail-Malen messen (quickstart Szenario 5), ggf. spaetere Kompaktierung |
| R-14 | Verlust der Pulp-Interoperabilitaet durch Formatwechsel | Alte Saves sind mit v0.3.0 nicht nutzbar | Bewusst akzeptiert (Nicht-Ziel Migration); alte Dateien werden ignoriert, nicht geloescht. Importer: **erledigt mit Spec 012** — Pulp-Tool entfernt, Import ueber das Backend im nativen Format (ADR-052) |
| R-21 | Titelscreen-Lazy-Load-Ueberlappung bei schnellem Selektionswechsel (Spec 006, US6): mehrere aufeinanderfolgende RoomOperation-Ladevorgaenge fuer verschiedene Eintraege koennten sich theoretisch ueberschneiden | Falscher/veralteter Vollbild-Hintergrund koennte kurzzeitig sichtbar werden | Mitigiert: `SelectionRoom:setSelectedIndex()` verwirft einen laufenden Ladevorgang fuer den VERLASSENEN Eintrag durch reines Ueberschreiben der Referenz (nie wieder resumed, kein Seiteneffekt); headless-testverifiziert (T022 — Selektionswechsel vor Abschluss laedt nachweislich nur den neuen Eintrag) |
| R-22 | Crank-Dual-Path (Spec 006, US2; **praezisiert Spec 011 / AD-047**): `getCrankChange()`-Pfad (Picker/Rotation) und `getCrankTicks(4)`-Zoomkette duerfen pro `update()` nicht **beide die Logik steuern** — sonst zerfaellt eine Drehung anteilig in beide Akkumulatoren. Umgekehrt: wird `getCrankTicks(4)` in einer laengeren Picker-/Rotationsphase **gar nicht** gelesen, staut der zustandsbehaftete SDK-Zaehler und entlaedt sich beim ersten B-Frame als Phantom-Zoom (Review F1/F2) | Picker/Zoomkette koennten unzuverlaessig werden; Phantom-Zoom bzw. Sprung in die Frame-Verwaltung ohne Nutzereingabe (v. a. relevant fuer Dauertests am Geraet) | Mitigiert (AD-047): `handleCrank()` / `PixelRoom:update()` lesen **beide** APIs jeden Frame in lokale Variablen, **auswerten** nur je eine je Zweig; bei offenem Undo-Dialog + Load-/Save-Zweigen nur Drain. `ZoomRoom` war schon konform. Headless: Mock-Aufrufzaehler `crankTicksReadCount`/`crankChangeReadCount` — jeder Zweig (B / ohne B / Dialog) erhoeht beide; die B+Crank-Zoomketten-Regressionstests (T005) bleiben gruen |
| R-23 | Zoom-Room-Ursachenbefund unbestaetigt (Spec 008, AD-035): Code-Review stuft die Vollbild-Neuberechnung als wahrscheinliche Ursache sowohl des Ruckelns als auch der vermuteten "tieferliegenden" Navigationsblockade ein, ohne einen isolierten separaten Bug gefunden zu haben | Sollte nach dem Redraw-Cache-Fix weiterhin eine Blockade auftreten, waere die eigentliche Ursache noch offen | Akzeptiert (subjektiv bestaetigt): Hardware-Test (T005, quickstart.md Szenario 1) bestanden — Befund "keine Aussetzer mehr gemerkt"; der urspruenglich geplante objektive `playdate.getStats()`/Sampler-Vergleich wurde NICHT durchgefuehrt (Projektinhaber-Entscheidung, subjektiver Spieltest als ausreichend akzeptiert) |
| R-24 | Wegfall der Frame-Schutzfunktion (Spec 008, AD-037): "Reset Frame" wird ersatzlos durch "Clear Screen" ersetzt, ohne Schutz vor versehentlichem Bemalen eines Frames | Versehentlich bemalte Frames koennen nicht mehr auf den Vorgaengerstand zurueckgesetzt werden | Bewusst akzeptierte Projektinhaber-Entscheidung (spec.md Assumptions); keine Gegenmassnahme vorgesehen |
| R-25 | Fehler bei der Tile-Neuindizierung (Spec 009, AD-005): `pruneUnusedTiles()`-Remap koennte bei fehlerhafter Implementierung zu falschen oder fehlenden Tile-Inhalten nach dem Neuladen fuehren | Beruehrt direkt die Kernanforderung "verlustfreies Speichern" (Spec 001 FR-006) — hoechste Kritikalitaet dieser Spec | Mitigiert: dedizierte Headless-Tests inkl. Round-Trip-Verifikation ueber die echte `newSaveOperation()`-Coroutine und Regressionstest gegen das `ImageStore.createImage()`-Neubild-Muster (`tests/headless_tests.lua`, Sektion "Tile-Bereinigung beim Speichern") |
| R-27 | Fehlalarm der Schuettel-Geste (Spec 011, AD-044): Ausloesen beim Laufen, Ablegen oder hektischen Bewegungen | Ein ungewollter Undo-Dialog stoert den Arbeitsfluss | Mitigiert im Design: erzwungene Links-Rechts-Sequenz (`±T`-Peaks in `W`-Fenster) + `R`-Refraktaersperre + der Bestaetigungsdialog als zweite Sicherung. **Offen**: `T/W/R` am Geraet justieren, 2 min normales Bedienen ohne Fehlalarm nachweisen (T044, SC-006, Spec Open #4) |
| R-28 | Accelerometer-Polling verschlechtert die Zoom-View-FPS (Spec 011, AD-044): Spec 008 hat diesen View muehsam fluessig bekommen | Sichtbares Ruckeln im Zoom-View | Mitigiert im Design: ein `readAccelerometer()` + ein Zustandsschritt (keine Allokation) je `update()`; Sensor nur in den Editier-Views. **Offen**: FPS-Messung auf Hardware gegen die Spec-008-Basislinie (T042) |
| R-29 | Snapshot-Speicher bei Undo von „Frame loeschen" (Spec 011, AD-045): bis zu 3 volle Frame-Kopien (3 Ebenen × 375) im RAM | RAM-Druck auf dem Playdate-Lua-Heap | Mitigiert: Voll-Snapshot als Tile-Index + Bild-**Referenz** (Bilder nicht kopiert); nur `deleteFrame` ist eine tiefe Kopie; RAM-Budget < ~100 KB fuer 3 Eintraege abgeschaetzt. **Offen**: Grobmessung am Geraet (T042, QS-23) |
| R-30 | Verlaufseintraege werden durch spaetere Struktur-Aenderungen ungueltig (Spec 011, AD-045): Ziel-Frame inzwischen geloescht, Tile-Indizes verschoben | Ein Undo koennte auf falsche Daten zeigen | Mitigiert: `UndoHistory:peekValid` siebt nicht-anwendbare Eintraege **vor** dem Dialog aus (fehlender Ziel-Frame → verwerfen; `deleteFrame` bei 12 Frames → Meldung statt Dialog); `resolvePrevIndex` bevorzugt den index-stabilen `prevPosIndex` (Imagetable waechst nur, nummeriert nie um); Verlauf bei Bildwechsel ohnehin geleert. Headless verifiziert (V3/V23b) |
| R-31 | Modaler Dialog kollidiert mit belegten Eingaben (Spec 011, AD-046): A = malen, B = Zoom-Out-Modifier, Crank = Zoomkette / Picker / Frame-Verwaltung | „(A) Ja" wuerde gleichzeitig malen, „(B) Nein" die B-Geste ausloesen | Mitigiert: FR-013 — jeder Input-Callback + Crank-Block der drei Views ist auf `UndoPrompt.isOpen()` gegated (nur A/B wirken, alles andere geschluckt, keine Room-Transition). Ein Modul (`UndoPrompt`) → an einer Stelle getestet (V20) |
| R-32 | Spec-011-Code-Review (2026-09-02): Integration von Spec 010 (Ebenen/Pixel-Shift) und Spec 011 (Schuettel-Undo) hatte 11 Befunde in `EditorRoom`/`ZoomRoom`/`PixelRoom`/`FrameManagementView`/`UndoPrompt`/`UndoHistory` | Phantom-Gesten aus aufgestautem Crank-Zustand (v. a. bei Dauertests), Label≠Wirkung im Undo-Dialog, stille Frame-Korruption nach FMV-Umordnung, opakes Radier-Loch auf oberen Ebenen, Frame-Ruckeln bei Pixel-Shift | **Mitigiert (4 Commits, buildNumber 33–36)**: F1/F2 (ADR-047, Crank-Drain), F3 (Systemmenue bei offenem Dialog gesperrt), F4 (`UndoHistory:remapFrames` bei FMV-Umordnung/-Loeschung), F5 (`UndoPrompt.reset()` auf allen Editor-Exit-/Load-Pfaden), F6 (`kColorClear`-Radieren auf oberen Ebenen), F7 (`applyDeleteFrameEntry` rekonstruiert fehlenden flachen Cache), F8 (`onTileImageReplaced` nach „All Similar"), F9 (frueher `return` nach Schuettel-Commit-Raumwechsel), F10 (ZoomRoom-Shift frischt nur 1–2 Slots), F11 (Pipette liest die aktive Ebene). +51 Headless-Assertions (551 gesamt). **Rest-Beobachtung**: F10 setzt bewusst kein `backgroundDirty` mehr — nur `buildBackgroundCache` (Kontextwechsel / `setNewTile` / `updateExistingTile`) leert `changedCells`. Ueber einen langen ununterbrochenen Shift-Run waechst die Liste (bis ~9 Slots ≈ 576 Zellen); danach uebermalt **auch jede reine Cursor-Bewegung** so viele Zellen, bis der naechste Cache-Rebuild kommt. Immer noch << der frueheren Pro-Tastendruck-Vollberechnung (9× `compositeBelow` + 576 Zellen), Runs real kurz — falls der Dauertest den Zoom-View **nach** dem Schieben als „zaeh" meldet, ist das der erste Ort zum Nachsehen (nicht der Shift selbst). F6 laesst den 24×24-`gridState` 2-wertig (weiss vs. transparent der Quelle nicht getrennt). Geraete-Verifikation der Perf steht mit T042 aus |

## 11.2 Technische Schulden

| ID | Schuldenpunkt | Hintergrund | Abbaupfad |
|---|---|---|---|
| T-01 | Teilweise globale/lokale State-Variablenmischung | Historisch gewachsene Room-Implementierung | State-Objekte pro Room strukturieren |
| T-02 | Begrenzte Fehlerbehandlung bei Dateiproblemen | Fokus lag auf Kernflow statt Robustheit | Einheitliche Fehlerstrategie + UI-Hinweise |
| T-03 | Kein allgemeines Undo/Redo | Featureumfang bewusst reduziert | Teilweise adressiert (Spec 011): Schuettel-Undo fuer die letzten 3 **riskanten** Operationen (Clear Screen, Frame loeschen, Rotation, Pixel-Verschiebung), sitzungslokal, kein Redo. Feingranulares Malen bleibt bewusst ohne Undo (Constitution IV) |
| T-06 | Pixelvergleich im Zoom-Commit ist linear pro Commit | Einfache Implementierung fuer robuste Aenderungserkennung | Spaeter optional Hash-Caching pro Slot einfuehren |
| T-07 | Statische Analyzer-Warnungen bei Playdate-APIs | Typ-/Nilability-Modell kennt Runtime-Objekte nur begrenzt | Gezielte lokale Guards/Annotationen oder Analyzer-Profile fuer SDK definieren |

## 11.3 Erledigte Punkte (v0.3.0-Umsetzungsschnitt)

- R-11 (Drift zwischen Anzeigeebene und Pulp-Datenraum) und T-09 (duales Koordinatenmodell): erledigt mit AD-016 — es gibt nur noch eine Koordinatenebene (400x240, 16x16-Tiles).
- R-02 (Pulp-Formataenderungen) und R-10 (Hash-Paritaet Lua/JS): entfallen mit AD-017 — das Pulp-Format wird nicht mehr geschrieben; der Importer ist als historisch markiert (siehe R-14).
- R-04 (MAX_GAMES/MAX_ROOMS-Grenzen): entfallen mit AD-018 — flache Bilder ohne feste Anzahlgrenzen.
- R-01 (Tile-Remapping bei Kompaktierung), T-04 (Grid-Harmonisierung GameRoom/LoadRoom), T-05 (Kompatibilitaetstests fuer Pulp-Dokumente), T-08 (Importer-Regressionstests): gegenstandslos, da Kompaktierung, LoadRoom/GameRoom und der Pulp-Speicherpfad entfernt wurden; der Importer ist eingefroren.
- T-10 (unverdrahtetes GameRoom.lua): erledigt — Datei im v0.3.0-Umsetzungsschnitt entfernt (Konvergenz-Task T039).
- R-12 (JSON-Positionsablage zu gross/langsam): geklaert in Spec 001 — frames.json mit 375 Indizes je Frame ist umgesetzt; Groessen-/Ladezeitbeobachtung laeuft unter R-13 weiter.
- Toter Code `resetCurrentFrameToPrevious()` (Spec 008, AD-037): vollstaendig entfernt statt — wie `deleteCurrentFrame()` seit AD-032 — als unbenutzte Funktion im Code zu verbleiben; FR-011 forderte explizit vollstaendige Entfernung (Constitution IV).
- AD-005-Status-Diskrepanz (Spec 009): "Tile-Kompaktierung vor Save" war seit dem v0.3.0-PDI-Formatwechsel (mind. seit Spec 001, 2026-07-03) mit dem irrefuehrenden Status "umgesetzt" dokumentiert, obwohl der Code seither nur einen wirkungslosen Platzhalter enthielt (`ImageStoreCodec.lua`-Kommentar "Phase 1: Dedup (T014 - wird spaeter in US2 implementiert...)"). Dies fiel bei keinem der dazwischenliegenden Governance-Reviews (Spec 004/005/006/007/008) auf. Mit Spec 009 korrigiert (AD-005-Status aktualisiert) und tatsaechlich umgesetzt. **Prozess-Lernpunkt:** kuenftige Architecture-Governance-Abschnitte sollten bei "Status: umgesetzt"-ADRs stichprobenartig gegen den aktuellen Code verifizieren, nicht nur bei neu hinzukommenden Entscheidungen.

Anmerkung: Die im Meeting offene Frage zur Zielaufloesung ist geklaert — die Playdate-Hardware ist 400x240, "420x240" war ein Versprecher (siehe AD-016).

## 11.4 Priorisierung

- Kurzfristig: R-05 (Validierungsszenarien v0.3.0 ausstehend), R-06, R-13 (Messung), T-07
- Mittelfristig: R-03, R-08, T-02
- Langfristig: T-03, T-01, T-06, R-14
- Mitigiert (Spec 006): R-21 (Titelscreen-Lazy-Load-Ueberlappung, verwirft alte Ladevorgaenge), R-22 (Crank-Dual-Path-Regression, exklusive API-Verzweigung) — beide headless-testverifiziert, keine offenen Massnahmen
- **Akzeptiert, subjektiv bestaetigt (Spec 008)**: R-23 (Zoom-Room-Ursachenbefund) — Implementierung (Redraw-Cache, AD-035), Headless-Tests UND Hardware-Test (T005, quickstart.md Szenario 1, Befund "keine Aussetzer mehr gemerkt") sind abgeschlossen und bestanden; der urspruenglich zusaetzlich vorgesehene objektive `playdate.getStats()`/Sampler-Vergleich wurde bewusst nicht durchgefuehrt (Projektinhaber-Entscheidung). — Akzeptiert (Spec 008): R-24 (Wegfall der Frame-Schutzfunktion, bewusste Projektinhaber-Entscheidung)
- **Mitigiert (Spec 009)**: R-25 (Tile-Neuindizierungs-Fehlerrisiko) — dedizierte Headless-Tests inkl. Coroutine-Integrations-Round-Trip bestanden (siehe `tests/headless_tests.lua`)
- **Design-mitigiert, Hardware offen (Spec 011)**: R-30/R-31 sind headless-testverifiziert und abgeschlossen; R-27/R-28/R-29 sind im Design adressiert, aber erst nach der manuellen Hardware-Integration (T042/T044: Erkennungsrate, Fehlalarm-Freiheit, Zoom-View-FPS, RAM-Grobmessung, `T/W/R`-Endwerte in ADR-044) endgueltig bewertbar

---

## 11.5 Backend-Risiken (Hans Dither Sync)

| ID | Risiko | Auswirkung | Gegenmassnahme | Status |
|---|---|---|---|---|
| R-14 | Brute-Force-Angriff auf 4-stellige PIN | 10.000 Kombinationen können theoretisch durchprobiert werden | Rate-Limiting (3 Versuche → 5 Min Sperre), HTTPS erzwingen, keine detaillierten Fehlermeldungen | **Umgesetzt** |
| R-15 | Speicherwachstum durch viele PDI-Dateien | all-inkl.com Hosting hat Speicherlimits | Max. Dateigröße 300 KB je Datei (Spec 007, vorher 10MB), Obergrenze von 12 Bildern pro Gerät (Spec 007, R-19), abgelaufene Sessions bereinigen | **Umgesetzt** |
| R-16 | all-inkl.com Performance-Limits | Shared Hosting kann bei vielen Requests langsam werden | Einfache Architektur (kein Framework), PNG on-demand (nicht sofort), Caching von PNGs | **Umgesetzt** |
| R-17 | GD-Bibliothek nicht verfügbar | PNG-Rendering funktioniert nicht | Prüfen bei Deployment, Fallback-Meldung in UI | **Offen** |
| R-18 | MySQL-Verbindungmäßig überlastet | Datenbank-Requests blockieren | Prepared Statements, Indexe auf Tabellen, Connection Pooling (Singleton) | **Umgesetzt** |
| R-19 | Multi-Geräte-/Sybil-Umgehung des Pro-Gerät-Limits: eine Person mit mehreren UIDs (z. B. mehreren Playdate-Geräten oder manuell erzeugten UIDs) kann das 12-Bilder-Limit pro UID beliebig oft umgehen | Das Limit begrenzt nur pro Gerät, nicht pro Person — kein echter Schutz gegen einen gezielt entschlossenen Angreifer | Bewusst akzeptiert und NICHT Teil des Scopes von Spec 007 (spec.md Assumptions); Re-Evaluierung falls künftig eine serverseitige Lösch-Funktion entsteht oder Missbrauch beobachtet wird | **Akzeptiert (Open)** |
| R-20 | Verlängerte Row-Lock-Dauer bei mehreren GLEICHZEITIGEN Uploads DERSELBEN UID: die neue Transaktion (Spec 007, ADR-033) hält den `users`-Datensatz der UID während `move_uploaded_file()` + DB-Schreibvorgang gesperrt | Kurze Wartezeiten bei parallelen Uploads derselben UID (untypischer Fall — ein Gerät lädt normalerweise sequenziell hoch) | Unkritisch bei erwarteter Nutzungsfrequenz (ein Playdate lädt je Crank-Geste sequenziell hoch); Beobachtungspunkt, keine Gegenmaßnahme nötig, solange kein Bottleneck beobachtet wird | **Akzeptiert (Beobachtung)** |
| R-26 | SDK-Namenskonvention-Drift (Spec 009, AD-038): weicht die Playdate-SDK-Namenskonvention für Matrix-Imagetables (`<name>-table-<w>-<h>`) in einer künftigen SDK-Version vom hier zugrunde gelegten Muster ab, wird der Tilemap-Export inkompatibel | Heruntergeladene Tilemap-PNGs ließen sich nicht mehr direkt in ein neues SDK-Projekt übernehmen | Kein aktueller Anlass zur Sorge (gegen die SDK-Dokumentation verifiziert, Spec 009 research.md R6); zu beobachten bei künftigen Playdate-SDK-Updates (Constitution Prinzip I) | **Akzeptiert (Beobachtung)** |

## 11.6 Backend-Technische Schulden

| ID | Schuldenpunkt | Hintergrund | Abbaupfad | Status |
|---|---|---|---|---|
| T-04 | Keine automatischen Unit-Tests | Fokus lag auf schneller Implementierung | Seit Spec 012 `backend/tests/run_tests.php` (ohne PHPUnit/DB) in der CI fuer Encoder, Parser, Slicer, Composer, Validierung, Import, Sync-API. Auth/Upload mit echter DB weiterhin nur per curl (`TESTING.md`) | **Teilweise** |
| T-05 | Keine API-Versionierung | Erste Version, noch keine Rückwärtskompatibilität nötig | Version in URL/Pfad integrieren (z. B. /v1/upload) | **Offen** |
| T-06 | Session-Tokens werden nicht automatisch bereinigt | Abgelaufene Tokens bleiben in DB | Cron-Job oder Request-basierte Bereinigung | **Offen** |
| T-07 | Keine Request-Logging für Analytics | Keine Statistiken über Nutzung | Logging-Framework integrieren (z. B. Monolog) | **Offen** |

## 11.7 Priorisierung (Backend)

- **Umgesetzt:** R-14, R-15, R-16, R-18
- **Offen (kann später):** R-17, T-04, T-05, T-06, T-07
- **Akzeptiert:** 4-stellige PIN ist für den Anwendungsfall ausreichend (10.000 Kombinationen + Rate-Limiting); R-19 (Multi-Geräte-/Sybil-Umgehung, bewusst außerhalb des Scopes von Spec 007); R-20 (Row-Lock-Dauer bei paralleler Nutzung derselben UID, unkritisch bei erwarteter Nutzungsfrequenz); R-26 (SDK-Namenskonvention-Drift, Spec 009 — Beobachtungspunkt bei künftigen SDK-Updates)

## 11.8 Spec 010 8./9. Runde — Frame-Room & Overlay-Konsolidierung

- **R-32 Crank-Rueckstau beim Room-Verlassen.** Eintritt (B + Kurbel
  rueckwaerts) und Verlassen (B + Kurbel vorwaerts) liegen auf derselben
  Achse; der Kurbel-Nachlauf der Eintrittsgeste koennte sofort als „vorwaerts"
  gewertet werden (dieselbe Fehlerklasse wie `c2cbb6f` auf der Gegenachse).
  *Gegenmassnahme:* Arming-Boolean `bReleasedSinceEnter` (Verlassen erst nach
  einem B-Release scharf); `crankAccu`-Reset bei nicht gehaltenem B; nur
  `getCrankTicks(4)` im Room (CR-01). Headless verifiziert; Geraete-Check
  T094. **Mitigiert im Design.**
- **R-33 Thumbnail-Render-Kosten.** `FrameManagementView:entered()` baut bis
  zu 12 Frame-Thumbnails (Tilemap-Render je Frame). *Gegenmassnahme:*
  einmaliger Aufbau beim Betreten, Reorder tauscht nur zwei Cache-Eintraege,
  Delete/Duplicate ohne Voll-Rebuild; Geraete-Grobmessung (T094), bei
  Ueberschreitung Fallback auf lazy per-Cell-Rendering. **Offen (Geraet).**
- **R-34 Overlay-Layout-Fehler verdeckt Inhalt.** Die konsolidierte Leiste
  muss dem Cursor ausweichen **und** in sich kollisionsfrei bleiben.
  *Gegenmassnahme:* reine Anker-/Region-Funktionen, SC-008-Headless-Gate ueber
  alle Cursorzeilen + Picker-sichtbar-Fall; Undo-Dialog auf eigener Schicht.
  **Mitigiert im Design.**
- **T-08 (aufgeloest) Spec-010-Laufzeitsicht-Rueckstand.** `docs/arc42/06` fuehrte
  seit Spec 010 keine Sequenzen fuer Ebenen-Cyclen / Tile-Picker /
  Frame-Verwaltung. Mit §6.17/§6.18 nachgezogen (die aelteren Punkte sind
  ueber §6.3/§6.14/§6.15 abgedeckt; Frame-Room + Overlay jetzt explizit).

## 11.9 Spec 012 — Sync in beide Richtungen, Bild-Import, CI

| ID | Risiko / Schuld | Auswirkung | Gegenmassnahme | Status |
|---|---|---|---|---|
| R-35 | Server-PDI vom Geraet nicht lesbar (Encoder-Detail, z. B. Stride/Flags) | Download eines Web-Imports scheitert | Encoder bildet die writeImage-Ausgabe nach (zlib, Stride %4, belegt per pdi.md); Round-Trip-Tests; Lader-Validierung vor dem Index -> sauberer Abbruch statt kaputtem Bild. Gerätetest Q5–Q7 | **Offen (Geraet)** |
| R-36 | Kein Gerätetest auf dem Bau-Server (kein SDK/pdc) | SDK-Fehler, die die Mocks nicht kennen (z. B. Zeichen-Details, Permission-Dialog), erst beim Nutzer sichtbar | Nur in `inside_playdate/` belegte APIs; strikte Mocks fuer Netz/Datei/Datastore; Checkliste quickstart.md Q1–Q13 | **Offen (Nutzer)** |
| R-37 | Konservative Konfliktregel erzeugt „unnoetige“ Kopien (Oeffnen + „save + exit“ zaehlt als Aenderung) | Mehr Kopien als noetig | Bewusst akzeptiert (Datenverlust waere schlimmer); Kopie ist sichtbar benannt und loeschbar | **Akzeptiert** |
| R-38 | `lastEdited` hat Sekundenaufloesung | Bearbeitung in derselben Sekunde wie der Download bliebe unerkannt | Praktisch unerreichbar (Download + Editor-Roundtrip dauert laenger) | **Akzeptiert** |
| R-39 | Neue Drittbibliothek (Cropper.js) | Sicherheits-/Wartungsaufwand | Eine Lib, MIT, ohne Abhaengigkeiten, lokal + Integritaet geprueft (`SOURCE.txt` mit sha256), nur im Browser. Seit Spec 019 wirklich im Repo (vorher durch `.gitignore` ausgeschlossen); CI und `deploy.sh` pruefen referenzierte Assets (ADR-065) | **Akzeptiert** |
| T-B1 | Backend lehnte `frames.json` v1.1 seit Spec 010 ab (Fund) | Geraete-Uploads seit Spec 010 scheiterten mit 400 | **Behoben in Spec 012** (Validierung + FrameComposer) | **Erledigt** |
| T-B2 | Hash wird je Listenabruf aus den Dateien berechnet | Etwas I/O pro Abruf (≤ 12 × ≤ 300 KB) | Bei Bedarf in einer DB-Spalte cachen (Migration) | **Akzeptiert** |
| T-B3 | Kein Loeschen von Server-Projekten vom Geraet; 12er-Limit gilt auch fuer Importe | Nutzer muss alte Projekte per Hand (SSH) entfernen | Spaeteres Vorhaben (Web-Loeschen) | **Offen** |
| T-B4 | Deployment per GitHub Actions | Produktion benoetigt Zugangsdaten und Freigabe | Separater Workflow nach Merge auf `main`; Environment-Secrets und erforderliche Freigabe durch den Nutzer. Einrichtung siehe `backend/TESTING.md` | **Implementiert; Einrichtung und erster Lauf offen** |
| T-B5 | `pdc`-Build nicht in der CI | Syntaxfehler, die nur `pdc` meldet, bleiben bis zum lokalen Build unentdeckt | Standard-Lua-Syntax (Constitution V) + Lua 5.4 in der CI faengt das Meiste ab; seit Spec 016 `pdc` je Push/PR in `pdx-build.yml` (AD-061) | **Erledigt (Spec 016)** |

## 11.10 Spec 013 — Tilemap-Ansicht und Tile-Nummern

| ID | Risiko / Schuld | Auswirkung | Gegenmassnahme | Status |
|---|---|---|---|---|
| R-40 | Ein in keinem Frame mehr verwendetes Tile faellt weg, die Nummern dahinter ruecken auf | Bei Tilemaps mit festen Nummern verschiebt sich die Bedeutung, wenn ein Tile voruebergehend nicht im Bild vorkommt | Sofort sichtbar (Nummern nehmen den Speicherstand vorweg); spaeteres Feature „Tileset-Frame“ oder fixierte Tiles | **Offen (Folge-Spec)** |
| R-41 | Pixel-Verschiebung (B + Pfeil im Zoom) legt neue Tiles am Ende an | verschobene Tiles bekommen neue Nummern | Bewusst (Inhalt wandert zwischen Zellen); Nummern danach in der Tilemap-Ansicht zurueckschiebbar | **Akzeptiert** |
| R-42 | Kein Gerätetest auf dem Bau-Server (Gridview-Zeichnung, Lesbarkeit der Nummern, Performance) | Darstellungsdetails erst beim Nutzer sichtbar | Nur bereits genutzte SDK-APIs; Checkliste `specs/013-…/quickstart.md` | **Offen (Nutzer)** |
| T-13 | Pause-Bild zeigt nur noch 30 statt 120 Tiles | weniger Ueberblick in der Pause | Tilemap-Ansicht zeigt alle; bei Bedarf kleinere Schrift als Asset | **Akzeptiert** |

## 11.11 Spec 014 — Geraete-ID, Sync-Code, Sync im Hintergrund

| ID | Risiko / Schuld | Auswirkung | Gegenmassnahme | Status |
|---|---|---|---|---|
| R-43 | Jeder Sync-Job (auch der Abgleich) meldet sich neu an; kein Token-Cache | ein zusaetzlicher kleiner Request je Job, eine Session-Zeile je Login | Abgleich gedrosselt (60 s, nur bei Anlaessen); Backend raeumt abgelaufene Sessions auf; Token-Cache als spaetere Optimierung | **Erledigt (Spec 017, ADR-062)** |
| R-44 | Lesen vor dem Upload sowie Pruefladen/Schreiben nach dem Download laufen in je einem Frame | kurzer Ruckler bei grossen Bildern moeglich | einmalig pro Bild, Bilder ≤ 300 KB; Gerätetest (quickstart.md) | **Akzeptiert** |
| R-45 | Server-Liste nur im Speicher | nach dem Start bis zum ersten Abgleich (bzw. offline) keine Server-Eintraege/„Server neuer“-Plaketten | bewusst: keine veralteten Eintraege; Abgleich beim Start | **Akzeptiert** |
| R-46 | Lokal geloeschtes, hochgeladenes Bild erscheint wieder als Server-Projekt | kann ueberraschen | Namenszeile „(on server, A: download)“; Loeschen auf dem Server bleibt T-B3 | **Offen (T-B3)** |
| R-47 | „new image“ im Systemmenue entfaellt | Gewohnheit | „+ New Image“ im Raster ist gleichwertig; STEUERUNG.md | **Akzeptiert** |
| R-48 | Darstellung (Lesbarkeit der ID, Plaketten, Raster) nicht auf dem Bau-Server pruefbar | Details erst beim Nutzer sichtbar | Nur bereits genutzte SDK-APIs; Checkliste `specs/014-…/quickstart.md` | **Offen (Nutzer)** |

## 11.13 Spec 016 — `pdc`-Build in der CI

| ID | Risiko / Schuld | Auswirkung | Gegenmassnahme | Status |
|---|---|---|---|---|
| R-016a | Panic aendert SDK-Lizenz, Download-URL oder entfernt die gepinnte Version | CI-Build scheitert oder waere lizenzrechtlich neu zu bewerten | Gepinnte Version + Pruefsumme schlagen sichtbar fehl statt still etwas anderes zu bauen; Lizenz bei jedem SDK-Update erneut lesen (ADR-061); lokaler Build bleibt moeglich | **Beobachten** |
| R-016b | Artefakte sind nur 30 Tage verfuegbar und nur fuer angemeldete GitHub-Nutzer ladbar | Alte Builds weg | Fuer dauerhafte Staende Tag `v*` → Release | **Akzeptiert** |

## 11.14 Spec 017 — Sync beschleunigen

| ID | Risiko / Schuld | Auswirkung | Gegenmassnahme | Status |
|---|---|---|---|---|
| R-49 | keep-alive ist nur laut SDK-Doku belegt, auf dem Geraet unbestaetigt | evtl. kein Zeitgewinn (`conn=reused` so langsam wie `new`) | Rueckfall bei Fehlern auf neue Verbindung; Schalter `KEEP_ALIVE`; Geraetezahlen (quickstart.md) | **Offen (Nutzer)** |
| R-50 | Antwortende auf offener Verbindung ohne `Content-Length` erst mit SDK-Timeout; Apache antwortet bei keep-alive chunked (Spec 018: Server-Projekte fehlten) | Liste kam nicht an, Abgleich brach still ab | Spec 018 (ADR-064): Liste ohne keep-alive; keep-alive-Antwort ohne Laenge → keep-alive bis Neustart aus; Ende per Abschluss-Chunk, Ruhe + JSON, harte Grenze 20 s; Chunk-Rahmen dekodiert; Fehler sichtbar; Backend setzt `Content-Length` an JSON (Deploy durch Nutzer) | **Gemindert (Geraetetest offen)** |
| R-51 | Token-Lebensdauer relativ (25 min) statt aus `expires_at` | kuerzere Server-Sessions → ein zusaetzlicher Re-Login | 401 → genau ein Re-Login; `SESSION_TIMEOUT` im Backend 1800 s | **Akzeptiert** |
| R-52 | WLAN-Vorwaermen haelt das Radio bis ca. 30 s an | etwas Strom | nur verknuepft, 20 s Drossel, Abgleich nutzt das WLAN ohnehin | **Akzeptiert** |
| R-53 | Glaettung beim Verkleinern (`drawImage`) ist browserabhaengig (Spec 020) | Bildpixel im Import koennen je Browser leicht abweichen | Betrifft nur das Bild, nicht die Fuellflaeche (hart gesetzt); gespeichert wird die Vorschau, daher keine Abweichung Vorschau/Projekt (CI-Paritaetstest) | **Akzeptiert** |
| T-17a | Spec 017 US2 (`/sync/bundle/{id}`, ETag an `/sync/images`) nur als Entwurf | ein Request mehr beim Download, volle Liste beim Abgleich | Bau erst bei Geraetezahlen > 1 s (contracts/sync-bundle.md); braucht `deploy.sh` beim Nutzer | **Offen (Projektinhaber)** |
