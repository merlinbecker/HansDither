# 9. Architekturentscheidungen

## 9.1 AD-001: Room-basierte Architektur

- Status: umgesetzt
- Entscheidung: Das System wird in spezialisierte Rooms aufgeteilt, statt in einem zentralen Zustandsgiganten.
- Begruendung: Trennung von Verantwortung (Navigation, Auswahl, Editieren, Persistenzfluss).
- Konsequenz: Mehr Module, aber deutlich geringere kognitive Last pro Modul.

## 9.2 AD-002: Tilemap + Imagetable als Rendering-Kern

- Status: umgesetzt
- Entscheidung: Der Editor zeichnet ueber tilemap/imagetable statt ueber reine Pixel-Flaechen fuer den Hauptmodus.
- Begruendung: Performant auf Playdate, direkt kompatibel mit tile-basiertem Datenmodell.
- Konsequenz: Zusätzliche Mappinglogik zwischen Tileindex und Pixel-Detaileditor. Der urspruenglich zugehoerige Crank-Tile-Picker ist mit v0.3.0 entfallen (AD-019); die Tile-Auswahl erfolgt per Pipette (B) direkt aus dem Raster.

## 9.3 AD-003: Zwei Datenebenen fuer Persistenz

- Status: umgesetzt
- Entscheidung: Interne Arbeitsdaten (kompakt) und externes Pulp-Dokument (vollstaendig) werden getrennt behandelt.
- Begruendung: Editorfreundliche Datenhaltung bei gleichzeitiger Formatkompatibilitaet.
- Konsequenz: Hoehere Komplexitaet im Save/Load-Pfad, dafuer robustere Interoperabilitaet.

## 9.4 AD-004: Merge-basierter Save statt Vollersetzung

- Status: umgesetzt
- Entscheidung: Nicht verwaltete Felder des Pulp-Dokuments werden erhalten.
- Begruendung: Verhindert Datenverlust in extern bearbeiteten/erwarteten Dokumentbereichen.
- Konsequenz: Build- und Mappinglogik in PulpGameIO notwendig.

## 9.5 AD-005: Tile-Kompaktierung vor Save

- Status: umgesetzt (v0.2.x, Pulp-Aera); seit dem PDI-Umstieg (AD-017,
  v0.3.0) als wirkungsloser Platzhalter im Code stehengeblieben (Kommentar
  "Phase 1: Dedup (T014 - wird spaeter in US2 implementiert...)" in
  ImageStoreCodec.lua); mit Spec 009 erneut umgesetzt, jetzt fuer das
  PDI-Format in ImageStoreCodec.pruneUnusedTiles()
- Entscheidung: Ungenutzte Tiles werden entfernt, Referenzen remapped, Basistiles immer behalten.
- Begruendung: Spart Speicher, verhindert schleichende Datenaufblaehung.
- Konsequenz: Remap-Fehler sind ein Risiko und muessen abgesichert werden
  (Spec 009: dedizierte Headless-Tests inkl. Round-Trip-Verifikation,
  siehe tests/headless_tests.lua). Invariante: die Bereinigung liefert
  immer mindestens 2 Tiles (Basistiles Weiss/Schwarz), unabhaengig davon,
  ob sie in Frames referenziert werden — verhindert einen Kollaps auf
  tileCount=1 beim ImageStore.createImage()-Neubild-Muster. Reine
  Transformation ohne Live-State-Mutation des Editors: der Editor
  verlaesst nach "save + exit" immer den Raum, ein Sync des aktiven
  Editierzustands ist dadurch nicht noetig (research.md R2, Spec 009).

## 9.6 AD-006: Evolutionaere Feature-Entwicklung

- Status: umgesetzt
- Entscheidung: Erweiterung in geordneten Schritten laut Konzeptplaenen.
- Begruendung: Kleine, kontrollierte Inkremente reduzieren Integrationsrisiko.
- Konsequenz: Historische Planartefakte muessen sauber in finale Doku ueberfuehrt werden.

## 9.7 AD-007: ZoomRoom als Zwischenstufe zwischen TileRoom und PixelRoom

- Status: umgesetzt
- Entscheidung: Zwischen TileRoom und PixelRoom existiert ein eigener ZoomRoom mit 24x24 Pixelarbeitsflaeche fuer einen 3x3 Tilekontext.
- Begruendung: Bearbeitung benachbarter Tiles in einem gemeinsamen Kontext reduziert Wechselkosten und verbessert lokale Konsistenz.
- Konsequenz: Zusaetzliche Mapping- und Commitlogik (Slot -> Tile-Koordinate, Aenderungsvergleich) ist erforderlich.

## 9.8 AD-008: Geaenderte Zoom-Slots nur ueber Dedupe-Pfad committen

- Status: umgesetzt
- Entscheidung: ZoomRoom commitet nur geaenderte Slots; TileRoom verarbeitet diese als Neu/Dedupe (findOrAppendImage + Hashvergleich).
- Begruendung: Verhindert unnoetige Tile-Neuschreibungen und haelt das Verhalten konsistent mit dem bestehenden PixelRoom-Standardpfad.
- Konsequenz: Originalbilder pro Slot muessen fuer den Vergleich im ZoomRoom vorgehalten werden.

## 9.9 AD-009: Room-lokale Coroutine-Operationen fuer Save/Load

- Status: umgesetzt
- Entscheidung: Save- und Load-Aktionen werden als room-lokale Coroutine-Operationen ausgefuehrt (RoomOperation), nicht als monolithische Einzelframe-Funktionen.
- Begruendung: CPU-lastige Vorbereitungsschritte sollen den Frame nicht dauerhaft blockieren; Fortschritt soll sichtbar sein.
- Konsequenz: Eingaben waehrend aktiver Operation muessen gezielt gesperrt werden; Fehlerpfade brauchen expliziten Abschluss.

## 9.10 AD-010: Einheitliches loadingBar-Overlay fuer Langlaeufer

- Status: umgesetzt
- Entscheidung: LoadRoom und TileRoom nutzen dieselbe loadingBar-Komponente fuer Fortschrittsdarstellung.
- Begruendung: Konsistente UX und entkoppelte UI-Komponente ohne Persistenzwissen.
- Konsequenz: Room-Rendering zeichnet Overlay zuletzt; Phasenbezeichnungen muessen pro Ablauf gepflegt werden.

## 9.11 AD-011: Modulare Aufteilung grosser Room- und IO-Dateien

- Status: umgesetzt
- Entscheidung: Aufteilung nach Verantwortungen in LoadRoomGrid, TileRoomEditor, TileRoomPersistence sowie PulpGameIOShared/PulpGameIOSave/PulpGameIOLoad.
- Begruendung: Reduzierte Dateigroesse, klarere Zustandsgrenzen, geringere Wartungskosten.
- Konsequenz: Mehr Modulgrenzen und Schnittstellen, dafuer geringere lokale Komplexitaet.

## 9.12 AD-012: PNG-Import als separates lokales Browser-Tool

- Status: umgesetzt
- Entscheidung: Der PNG->Room-Import bleibt ausserhalb der Playdate-Runtime in Tools/Importer (HTML/CSS/JS).
- Begruendung: Keine zusaetzliche Runtime-Last auf dem Device, schnellere Iteration bei Importlogik, klarer Offline-Workflow.
- Konsequenz: Architektur hat zwei Ausfuehrungskontexte (Device-Runtime und Browser-Tool); Import-/Save-Kompatibilitaet muss ueber gemeinsame Datenregeln abgesichert werden.

## 9.13 AD-013: Kein erzwungener Save beim Room-Anlegen in LoadRoom

- Status: umgesetzt
- Entscheidung: Beim Erzeugen eines neuen Rooms in LoadRoom erfolgt kein sofortiger Persistenzschritt; es wird direkt zu TileRoom gewechselt.
- Begruendung: Room-Erzeugung ist zunaechst eine in-memory Aktion; unmittelbare IO auf einem UX-kritischen Uebergang wird vermieden.
- Konsequenz: Persistenz passiert explizit spaeter ueber Save-Trigger in TileRoom; Nutzerfeedback und Datenintegritaet bleiben ueber den normalen Save-Pfad kontrollierbar.

## 9.14 AD-014: EditMode-Modell im TileRoom mit wiederverwendbarer Bauchbinde

- Status: abgeloest durch AD-019 (v0.3.0)
- Entscheidung: TileRoom verwendet zwei Modi (TilePickerMode/AnimationMode). B kurz fungiert als Pipette, B lang (>=1.5s) toggelt den Modus, B+Crank startet den Zoom und bricht dabei einen pending Long-Press ab. Die Modusrueckmeldung wird ueber die wiederverwendbare Bauchbinde-Komponente angezeigt.
- Begruendung: Entkoppelt unmittelbare Tile-Auswahl von kuenftigen Animationsfunktionen, reduziert Eingabekonflikte und schafft ein einheitliches UI-Muster fuer Hinweise.
- Konsequenz: Zusaetzlicher Zustandsautomat fuer B-Short/Long-Press, Cancel-Pfad und Mode-State notwendig; die Prioritaet zwischen Pipette, Moduswechsel und Zoom muss explizit im Update-Pfad abgesichert werden.

## 9.15 AD-015: Native Runtime-Aufloesung bei beibehaltener Pulp-Datenaufloesung

- Status: abgeloest durch AD-016 (v0.3.0)
- Entscheidung: Die Runtime arbeitet auf nativer Display-Aufloesung 400x240 (`setScale(1)`), waehrend Tile-/Frame-Daten und Room-Previews weiterhin im Pulp-Arbeitsraum (8x8 Tiles, 200x120) verbleiben.
- Begruendung: Allgemeine UI und Schrift sollen schaerfer dargestellt werden, ohne die Persistenz- und Importkompatibilitaet des Pulp-Datenmodells aufzugeben.
- Konsequenz: TileRoom benoetigt einen Offscreen-Buffer fuer skalierte Tilemap-Darstellung; ZoomRoom und PixelRoom arbeiten mit vergroesserten Zellgroessen; Dokumentation und Tests muessen zwei koordinative Ebenen auseinanderhalten.

## 9.16 AD-016: Native Datenaufloesung 400x240 mit 16x16-Tiles

- Status: umgesetzt (v0.3.0), ersetzt AD-015
- Entscheidung: Daten- und Anzeigeaufloesung fallen zusammen: 400x240 nativ, 16x16-Tiles im 25x15-Raster. Der Pulp-Arbeitsraum (8x8 Tiles, 200x120) und das duale Aufloesungskonzept entfallen.
- Begruendung: Volle native Aufloesung fuer Pixelart; wegfallende Koordinatenuebersetzung beseitigt Risiko R-11 und Schuld T-09; Konzeptentscheidung aus dem v0.3.0-Planungsmeeting. Die Zielaufloesung 400x240 ist durch die Playdate-Hardware bestaetigt (der im Meeting genannte Wert "420x240" war ein Versprecher; das Display ist 400x240).
- Konsequenz: TileRoom rendert ohne Offscreen-Skalierung; ZoomRoom (24x24-Grid ueber 3x3 Tiles, 2x2-Malbloecke) und PixelRoom (16x16 echte Pixel) werden auf die neuen Masse umgestellt.

## 9.17 AD-017: PDI-Tilemap + Positions-JSON statt Pulp-JSON

- Status: umgesetzt (v0.3.0), ersetzt AD-003 und AD-004 im Speicherpfad; mit der Entfernung der PulpGameIO*-Module abgeschlossen
- Entscheidung: Ein Bild wird als PDI-Tilemap/Imagetable (via Hashing deduplizierte 16x16-Tiles) plus einer JSON-Datei mit den Tile-Positionen je Animationsframe gespeichert. Das Pulp-JSON-Gesamtdokument und die Merge-Logik (PulpGameIO*) entfallen.
- Begruendung: Native SDK-Formate (Constitution Prinzip II); schnellere Ladezeiten ohne eigenes Dokument-Parsing; Unabhaengigkeit vom Pulp-Oekosystem.
- Konsequenz: Neuer Persistenzbaustein ersetzt PulpGameIOShared/Save/Load; keine Migration alter Saves (bewusstes Nicht-Ziel); Alternative zur JSON-Positionsablage wird in der Planungsphase evaluiert (offen, siehe R-12).

## 9.18 AD-018: Flache Bilder statt Games/Rooms-Hierarchie

- Status: umgesetzt (v0.3.0), ersetzt die LoadRoom-Ebene aus AD-001; mit der Entfernung von LoadRoom/LoadRoomGrid abgeschlossen (SelectionRoom statt GameRoom-Umbau)
- Entscheidung: Es gibt nur noch flache "Bilder" in unbegrenzter Anzahl. Ein einziger Auswahlscreen (3x3-Raster aus Kreisen mit maskierten Thumbnails, endloses Scrollen) fuehrt direkt in den Editor; der Startscreen zeigt das zuletzt bearbeitete Bild als Hintergrund (seit Spec 002 Nachtrag 2026-11-29 ersetzt: fester Dither-Verlauf, siehe unten). Verwaltung (Neu/Kopieren/Loeschen) laeuft ueber das Systemmenue.
- Begruendung: Die Games/Rooms-Zwischenebene erzeugte Navigationskosten ohne Mehrwert fuer einen Bild-Editor; feste 6er-Grenzen (R-04) entfallen.
- Konsequenz: LoadRoom/LoadRoomGrid entfallen; GameRoom wird zum Bild-Auswahlscreen umgebaut; Vorschaubilder und "zuletzt bearbeitet"-Markierung kommen aus dem neuen Speicherformat.
- Nachtrag 2026-11-29 (Spec 002, v0.4): Der Startscreen zeigt nicht mehr das zuletzt bearbeitete Bild (Nutzer-Feedback: wirkte "komisch"), sondern immer einen prozedural gezeichneten Bayer-8x8-Dither-Verlauf (16 Streifen, gfx.setDitherPattern — SDK-First, kein Asset). lastEditedId bleibt im Index (Spec 001 C-01) erhalten, wird vom TitleRoom aber nicht mehr gelesen.

## 9.19 AD-019: Crank steuert Animationsframes, B+Crank die Zoomstufen

- Status: umgesetzt (v0.3.0); die „Crank ohne Modifier = Frames“- und (Spec 010, 3. Runde) „Hoch/Runter + Crank = Ebene“-Teile sind durch **AD-042** (4. Runde) abgeloest — siehe §9.30
- Entscheidung: ~~Crank ohne Modifier wechselt Frames~~ (abgeloest, AD-042: Frame = B + Links/Rechts, Ebene = B + Hoch/Runter, freie Kurbel = Tile-Picker). B waehlt das Tile an der Cursor-Position (Pipette), A zeichnet bzw. toggelt Schwarz/Weiss. **B+Crank zoomt durch genau drei Stufen bzw. oeffnet die Frame-Verwaltung — das bleibt unveraendert.** Der B-Long-Press-Moduswechsel entfaellt.
- Begruendung: Animation wird Kernfeature; die Crank-Rastung ist dafuer das natuerliche Eingabemuster. Wegfall des Mode-Automaten reduziert Eingabekonflikte (QS-03a wird obsolet).
- Konsequenz: TileRoomEditor wird umgebaut; Frame-Anzeige ueber Bauchbinde; Positions-JSON speichert je Frame; Kopie-Semantik beim Anlegen neuer Frames.

## 9.20 AD-020: SDK-first als Konstitutionsprinzip

- Status: beschlossen (gueltig ab sofort)
- Entscheidung: Vor jeder Eigenimplementierung wird geprueft, ob das offizielle Playdate SDK die Funktion bietet oder sie sich damit abbilden laesst; so wenig Code wie moeglich ausserhalb des SDK. Jede wesentliche SDK-Nutzung und -Entscheidung wird in diesem Kapitel bzw. Kapitel 4/8 dokumentiert.
- Begruendung: Constitution Prinzip I (`.specify/memory/constitution.md`); reduziert Wartungsaufwand und haelt das Projekt nahe an der Plattform.
- Konsequenz: Kandidaten fuer v0.3.0: gridview (Auswahlraster), image masks (Kreis-Thumbnails), imagetable/tilemap (16x16-Rendering und PDI-Persistenz), animation loop (Frame-Preview), crank getCrankTicks (Frame-/Zoom-Rastung). Abweichungen muessen begruendet werden.

## 9.21 AD-031: Kontext-/Pause-Ansicht via `playdate.setMenuImage()` statt eigenem Pause-Screen

- Status: umgesetzt (Spec 006, US5)
- Entscheidung: Die erweiterte Kontext-/Pause-Ansicht (Tile-Uebersicht + Metainformationen) wird ueber `playdate.setMenuImage()` + `playdate.gameWillPause()` realisiert statt ueber einen eigenen Room/Screen — das 3-Slot-Systemmenue bleibt unangetastet, da `setMenuImage` einen davon unabhaengigen Mechanismus nutzt.
- Begruendung: `gameWillPause()` ist laut SDK-Doku wortwoertlich fuer genau diesen Anwendungsfall vorgesehen (research.md R4); kein neuer, vom Spiel eingefuehrter Eingabeweg noetig, der den nativen Playdate-Pause-Mechanismus verdoppeln wuerde (Constitution IV/Eingabe-Randbedingung).
- Konsequenz: Layout auf die linken 200px begrenzt (SDK-Vorgabe, rechte Haelfte vom System-Menue ueberdeckt); Details in [ADR-031](adr/ADR-031-Pause-Ansicht-setMenuImage.md).

## 9.22 AD-032: "Reset Frame" ersetzt "Delete Frame" im Systemmenue

- Status: umgesetzt (Spec 006, US4, Projektinhaber-Vorgabe)
- Entscheidung: Der dritte Systemmenue-Slot wechselt von "delete frame" auf "reset frame" (kopiert den Vorgaenger-Frame elementweise in den aktiven Frame); "show grid" bleibt unveraendert. `deleteCurrentFrame()` bleibt im Code, verliert aber ihren Menue-Aufrufer.
- Begruendung: Kein freier vierter Menue-Slot, kein kollisionsfreier D-Pad/A/B/Crank-Chord identifiziert (research.md R7); "reset frame" adressiert denselben Fehlerkorrektur-Anwendungsfall wie "delete frame", ohne Frame-Anzahl/-Position zu veraendern.
- Konsequenz: "delete frame" ist ab Spec 006 nicht mehr ueber das Menue erreichbar; ein Folge-Zugriffsweg waere bei Bedarf separat zu klaeren. Details in [ADR-032](adr/ADR-032-Reset-Frame-statt-Delete-Frame-im-Menue.md).

## 9.23 AD-035: Statischer Hintergrund-Cache statt Vollbild-Neuzeichnung im Zoom Room

- Status: umgesetzt (Spec 008, US1)
- Entscheidung: `ZoomRoom:drawGrid()` baut den statischen Anteil (Checkerboard, unbearbeitete Zellen im Subpixel-Zustand, Gitterlinien) einmalig in `cachedBackground` (`gfx.pushContext`/`gfx.popContext`) statt bei jeder Interaktion alle 576 Zellen plus ~2400 Gitterlinien neu zu berechnen; Redraw blittet den Cache und uebermalt nur `changedCells`.
- Begruendung: Code-Review + SDK-Doku (`inside_playdate/Inside Playdate.md`, Profiling-Abschnitt) zeigen, dass die CPU-Zeit fuer die Vielzahl an `sample()`/`drawLine()`-Aufrufen pro Interaktion die Ursache des gemeldeten Ruckelns ist, nicht die Playdate-eigene zeilenweise Display-Diffing (die erst NACH dem Lua-seitigen Zeichnen greift). Der Cache-Ansatz ist im Projekt bereits ueber `buildWorkingImage()` etabliert (Constitution IV/I).
- Konsequenz: Editier-/Commit-Logik unveraendert; Cache muss bei Kontextwechsel/Grid-Toggle explizit invalidiert werden (`backgroundDirty`). Details in [ADR-035](adr/ADR-035-Zoom-Room-Redraw-Cache.md).

## 9.24 AD-036: Pixel-Rotation via Crank-Volldrehung und exaktem Index-Remap

- Status: umgesetzt (Spec 008, US2)
- Entscheidung: Crank OHNE gehaltene B-Taste im Pixel Room (bislang wirkungslos) akkumuliert `getCrankChange()` in `rotationAccumDegrees` (analog `crankAccumDegrees`, Spec 006); bei ±360° netto wird `gridState` per direktem 16x16-Tabellen-Remap um 90 Grad rotiert, NICHT ueber `image:rotatedImage()`/`drawRotated()`.
- Begruendung: Die SDK-Doku warnt explizit vor Performance-Kosten und Dimensions-/Resampling-Eigenheiten der Bildtransformationsfunktionen; da der Editier-Zustand bereits als reine Bool-Tabelle vorliegt, ist ein exakter Index-Remap schneller, verlustfrei und ohne SDK-Aufruf umsetzbar (Constitution I/IV).
- Konsequenz: Pro `update()` weiterhin genau eine Crank-Lese-API (B+Crank-Zoomkette bleibt bei `getCrankTicks(4)` unangetastet). Details in [ADR-036](adr/ADR-036-Pixel-Rotation-Index-Remap.md).

## 9.25 AD-037: "Clear Screen" ersetzt "Reset Frame" vollstaendig im Systemmenue

- Status: umgesetzt (Spec 008, US3, Projektinhaber-Vorgabe)
- Entscheidung: Der dritte Systemmenue-Slot wechselt von "reset frame" (AD-032) auf "clear screen" (`clearCurrentFrame()`, setzt alle 375 Tile-Indizes des aktiven Frames auf den Voll-Weiss-Basisindex 1); "save + exit" und "show grid" bleiben unveraendert. Im Unterschied zu AD-032 wird `resetCurrentFrameToPrevious()` VOLLSTAENDIG aus dem Code entfernt statt als toter Code zu verbleiben.
- Begruendung: Projektinhaber-Vorgabe — die urspruengliche Schutzidee fuer versehentlich bemalte Frames wird bewusst fallengelassen (kein Reset-auf-Vorgaenger mehr); FR-011 fordert explizit vollstaendige Entfernung, nicht nur Entzug des Menue-Zugriffs (Constitution IV — keine Ansammlung toten Codes ohne Grund).
- Konsequenz: "reset frame" ist an keiner Stelle der Oberflaeche mehr erreichbar; `deleteCurrentFrame()` (seit AD-032 bereits ohne Aufrufer) bleibt unveraendert und ausserhalb des Scopes. Details in [ADR-037](adr/ADR-037-Clear-Screen-ersetzt-Reset-Frame.md).

## 9.26 AD-038: Backend-Dateinamen aus `client_image_id` statt separatem Namensfeld

- Status: umgesetzt (Spec 009)
- Entscheidung: Backend-Dateien (PDI intern, JSON, Frame-PNGs, Tilemap-PNG, GIF) werden nach `client_image_id ?? image_id` benannt statt nach der internen Zufalls-UUID allein. `client_image_id` ist der bereits seit Spec 004 bei jedem Sync uebermittelte, auf dem Geraet aus dem Projektnamen abgeleitete und sanitisierte Bezeichner (`ImageStore.sanitizeName()`) — kein neues, separat aus `frames.json` zu parsendes Namensfeld wird eingefuehrt. Die interne `image_id` (DB-Primaerschluessel) bleibt unveraendert die Grundlage fuer `/download/{typ}/{id}`-URLs und die Berechtigungspruefung.
- Begruendung: `client_image_id` ist bereits serverseitig gegen `^[a-z0-9\-]{1,64}$` validiert und bereits `UNIQUE (uid, client_image_id)` — ein zusaetzliches, aus `frames.json` geparstes `name`-Feld waere eine zweite, redundante Wahrheitsquelle fuer dieselbe Information (Constitution IV, research.md R3 zu Spec 009).
- Konsequenz: Update-in-place-Uploads mussten um eine Korrektur ergaenzt werden (die UPDATE-Anweisung aktualisierte bisher nur `png_path`/`gif_path`, nicht `pdi_path`/`json_path` — ohne Korrektur haette die DB nach der ersten Umbenennung eines Bestandsprojekts auf nicht mehr existierende Dateien gezeigt, research.md R4). Zusaetzlich werden bei jedem Re-Sync abgeleitete Render-Artefakte ohne eigene DB-Cache-Spalte (Frame-PNGs ab Index 1, Tilemap-PNG) aktiv geloescht, da sie sonst nach einem Re-Sync mit geaendertem Inhalt unbegrenzt veraltet weiter ausgeliefert wuerden. Details in [ADR-038](adr/ADR-038-Backend-Dateibenennung-client-image-id.md).

## 9.27 AD-039: Feste 3-Ebenen-Struktur je Frame ohne Add/Delete

- Status: umgesetzt (Spec 010, US3/US4, Projektinhaber-Klarstellung 3. Runde)
- Entscheidung: Jeder Frame hat **genau 3 Ebenen, immer** — eine feste Struktur wie die harte 12-Frame-Grenze. Es gibt keine Geste und keine UI zum Hinzufuegen oder Loeschen einer Ebene. `LayerModel` baut/validiert stets exakt 3 Ebenen (`padTo3`); `addLayer`/`deleteLayer` existieren nicht. Eine komplett leere Ebene 2 oder 3 wird beim Speichern **weggelassen** (1–3 Ebeneneintraege auf Platte) und beim Laden wieder auf 3 aufgefuellt — Alt-Bilder bleiben kompakt.
- Begruendung: Kein Add/Delete-Zustandsautomat, kein „aktive Ebene wurde geloescht“-Sonderfall, keine Layer View. `activeLayer` ist ein reiner 1..3-Cursor. Constitution IV (harte, einfache Grenzen ausdruecklich erwuenscht); der Projektinhaber verwarf das Second-Round-Modell „1–3 optionale Ebenen mit Add/Delete“ ausdruecklich.
- Konsequenz: Rueckwaertskompatibel (Alt-Bild → Ebene 1 + 2 leere obere); Frame-Wechsel aendert die Ebenenzahl nie, der aktive Index existiert immer. US4 wird dadurch zur reinen **Frame-Verwaltung**. Details in [ADR-039](adr/ADR-039-Feste-3-Ebenen-Struktur.md).

## 9.28 AD-040: Pixel-Transparenz als `kColorClear` im Tile + 3-Zustands-Hash

- Status: umgesetzt (Spec 010, US2)
- Entscheidung: Transparenz wird **pro Pixel direkt im 16×16-Tile-Bild** als `gfx.kColorClear` gefuehrt — **kein** per-Zelle-`transparency`-Array in `frames.json`. `ImageStoreCodec.hashTile`/`imagesVisiblyEqual` vergleichen **drei Klassen** (schwarz / weiss / transparent), sodass ein weisser und ein transparenter Hintergrund bei gleichem Ink-Muster getrennt dedupliziert werden. Der „Nicht-Tinte“-Zustand je Ebene ist **ebenenabhaengig**: weiss auf Ebene 1 (deren Hintergrund), transparent auf Ebenen 2–3 (damit untere Ebenen durchscheinen). Der Pixel-/Zoom-/Tile-Editierpfad nimmt diesen Off-State je aktiver Ebene entgegen; auf den oberen Ebenen faellt ein komplett weisses Tile auf „absent“ (Position 0) zusammen.
- Begruendung: Ein per-Zelle-Array kann keine gemischt-transparente Zelle ausdruecken und widerspricht der Dedup-Regel (spec.md Edge Case Z. 104). Playdate-1-Bit-Bilder tragen nativ eine Transparenzmaske; die bestehende Sheet-Compose/Slice-Pipeline nutzt bereits `kColorClear`-Hintergruende und erhaelt transparente Pixel unveraendert (Constitution I/II). Alt-Tiles sind nur schwarz/weiss — der 3-Klassen-Hash verhaelt sich fuer sie identisch zum alten 2-Klassen-Hash.
- Konsequenz: `PixelRoom.buildTileImage` startet den Canvas in der Off-State-Farbe; `PixelRoom:setCurrentTile(tile, idx, offStateCode)` und `ZoomRoom`/`EditorRoom.buildZoomContext` (`activeLayerIsBase`) reichen den Zustand durch. Der Radierer (A auf Tinte) auf Ebene 2/3 fuehrt zu „durchsichtig“, nicht zu opak-weiss.
- **Nachtrag 5. Runde (2026-09-01, Hardware-Test):** Im PixelRoom malt **nur A**. Die urspruengliche Spec-010-Zuweisung „B setzt den Nicht-Tinte-Zustand direkt“ (FR-007 alt) ist zurueckgenommen — auf Device unerwuenscht (gemalt wird mit A), und die B-Halten-Zoom-Out-Geste hinterliess bei jedem Loslassen einen ungewollten transparenten Pixel im Tile. `BButtonDown/Up` sind No-ops; B ist im PixelRoom nur noch der Zoom-Out-Modifier. Kein Pixelzustand wird dadurch unerreichbar: der A-Toggle deckt `Tinte ↔ Off-State` je Ebene ab. FR-007 sagt jetzt „B malt nicht in Pixel View“.
- Details in [ADR-040](adr/ADR-040-Pixel-Transparenz-im-Tile.md).

## 9.29 AD-041: Ebenen-Compositing als flacher Cache; US4 = Frame-Verwaltung

- Status: umgesetzt (Spec 010, US3/US4)
- Entscheidung: `imageData.frameLayers[f]` (genau 3 Ebenen) ist die Wahrheit; `imageData.frames[f]` ist ein **daraus abgeleiteter flacher 375er-Cache** (`LayerModel.compositeToFlat`: pro Zelle gewinnt die oberste Ebene mit nicht-leerer Position, sonst das Weiss-Tile), den die bestehende Tilemap zeichnet. Der Cache wird nach **jeder** Ebenen-Mutation (Malen, Shift, „clear screen“, Frame-Add/Wechsel) neu kompositiert; alle Editierpfade des EditorRoom schreiben ueber `writeActiveLayerPosition` ausschliesslich in die aktive Ebene. **US4** ist eine neue `FrameManagementView` (aus dem Tile View per Halten B + Kurbel rueckwaerts): Frames markieren (A), verschieben (Links/Rechts), loeschen (zweiter A-Druck; min. 1 Frame); B loslassen → zurueck. Keine Layer View, keine Animation Layer View.
- Begruendung: Der bestehende Renderpfad zeichnet bereits ein flaches 375er-Array — kein Compositing-Motor noetig (Constitution I/IV). Pixel-genaue Mehr-Ebenen-Ueberblendung (`LayerModel.compositeToTiles`) ist implementiert, aber fuer die „oberste Ebene je Zelle gewinnt“-Darstellung nicht noetig und noch nicht verdrahtet. Fuer US4 brauchen Frames Umordnen/Loeschen (steuerbare Animation), Ebenen nicht (feste Struktur, AD-039). „Zweiter A-Druck loescht“ statt „B loescht“, weil B waehrend der ganzen View gehalten wird (die Halte-Geste haelt den Nutzer in der View) — die Zwei-Schritt-Bestaetigung der ersten Klarstellungsrunde mit A statt B.
- Konsequenz: `EditorRoom:entered()` liest `imageData.returnFrame` und klemmt `currentFrame`/`activeLayer` in die evtl. kuerzere/umgeordnete Sequenz. Der frueher wirkungslose Zweig „B + Kurbel rueckwaerts = aeusserste Zoomstufe“ ist jetzt der Einstieg in die Frame-Verwaltung (FR-024 trivial erfuellt: nirgends eine Schleife). Details in [ADR-041](adr/ADR-041-Compositing-Cache-und-Frame-Verwaltung.md).

## 9.30 AD-042: Tile-View-Steuerungs-Redesign — B + D-Pad statt Kurbel, Kurbel = Tile-Picker

- Status: umgesetzt (Spec 010, 4. Klarstellungsrunde aus dem Hardware-Test); **Picker-Aktivierung revidiert 10. Runde (2026-09-07)**
- Entscheidung: Im Tile View wechselt **B halten + Hoch/Runter** die aktive Ebene (+1/-1, Wrap 1..3) und **B halten + Links/Rechts** den Frame (Rechts am Ende: neuer Frame als tiefe Kopie). Die freie **Kurbel (ohne B)** oeffnet ein **Tile-Picker-Overlay** — **10. Runde: erst nach einer vollen Umdrehung** (`pickerArmDegrees`, vorzeichenbehaftet, `|·| ≥ 360°`, beliebige Richtung; Vor-/Zurueck-Ruetteln hebt sich gegen 0 auf; die Oeffnungsdrehung waehlt keine Kachel). Ist es offen, geht es je ~30° Netto-Drehung eine Kachel weiter durch die **referenzierten** Tile-Indizes (`referencedTileIndices()` scannt die **Ebenen-Positionen** `frameLayers[*].layers[*].positions`, **nicht** den flachen Composite-Cache `imageData.frames` — sonst faellt eine nur auf einer verdeckten Ebene liegende Kachel heraus — und **nicht** `imagetable:getLength()`), Wrap am Ende, Auto-Ausblenden ~1,5 s nach der letzten Drehung; danach braucht es wieder eine volle Umdrehung. Die Pipette (kurzer B-Tipp) zeigt kurz „Tile N picked“ in der Bauchbinde. **B + Kurbel vor/zurueck** (Zoomkette / Frame-Verwaltung, AD-019/AD-041) bleibt unveraendert (Tick-basiert).
- Begruendung: Der Hardware-Test zeigte, dass eine volle 360°-Kurbelumdrehung fuer *einen* Ebenen- bzw. Frame-Schritt zu langsam und ueberdrehanfaellig ist, und dass die Kurbel im Tile View sonst brachliegt. „Ein Druck = ein Schritt“ ist praezise. **10. Runde:** derselbe Hardware-Test zeigte, dass der Picker bei *jeder* kleinsten Kurbelbewegung aufpoppte — ein- und auspacken der Kurbel loeste ihn staendig aus; die Volldrehungs-Schwelle (analog `PixelRoom`-Rotation / `SelectionRoom`-Sync-Geste, aber richtungsneutral, weil der Picker keinen Crank-Indikator hat) filtert das. CR-01 bleibt gewahrt: B-Zweig `getCrankTicks(4)`, Ohne-B-Zweig ausschliesslich `getCrankChange()` — nie beide APIs fuer Logik im selben Frame. Der Ohne-B-Zweig nutzt zwei signierte Akkumulatoren nacheinander (`pickerArmDegrees` bis zur Aktivierung, dann `crankAccumDegrees` fuer die 30°-Schritte); `pickerArmDegrees` wird bei Aktivierung, Auto-Ausblendung, jedem B-Halten und `entered()` genullt. `bNavConsumed` (in `bDpadNav` gesetzt, nur in `BButtonDown`/`BButtonUp` zurueckgesetzt) verhindert, dass der B-Release nach B + D-Pad zusaetzlich die Pipette ausloest.
- Konsequenz: Entfaellt — Frame-Cyclen per Kurbel-Volldrehung und Ebenen-Cyclen per Hoch/Runter + Kurbel (`layerAccumDegrees` entfernt). Betrifft AD-019 (fuer den EditorRoom), AD-041/US3 und research R3/R4/R9. B ist im Tile View stark ueberladen (Pipette, Ebene, Frame, Zoom, Frame-Verwaltung); die Entflechtung haengt an `bUsedForZoom` **und** `bNavConsumed`. Headless: alte „Up/Down + Crank“- und „Crank-Volldrehung = Frame“-Tests auf B + D-Pad umgeschrieben; neue Abschnitte fuer Tile-Picker (inkl. verdeckte Kachel, Abwahl-Slot, Cache-Invalidierung) und Pipetten-Meldung; `referencedTileIndices()` mit `buildPauseMenuImage` geteilt. Details in [ADR-042](adr/ADR-042-Tile-View-Steuerungs-Redesign.md).

## 9.31 AD-043: Pixel-Verschiebung wirkt nur auf die Cursor-Zelle (2-Tile-Streifen)

- Status: umgesetzt (Spec 010 US1, Einschraenkung aus dem Hardware-Test, 2026-09-01)
- Entscheidung: B + Pfeiltaste in der Zoom View verschiebt nicht mehr den gesamten Inhalt der aktiven Ebene, sondern nur die **Zelle unter dem Cursor** plus deren **einen Nachbarn in Schieberichtung**. Beide bilden fuer den Schritt einen 2-Tile-Streifen (32×16 bzw. 16×32), der als Ganzes um 1px verschoben wird: der der Ausgangszelle zugewandte Rand des Nachbarn bekommt den austretenden Streifen, der abgewandte Rand des Nachbarn faellt weg (KEIN Wrap, KEIN Weiterreichen an eine dritte Zelle); die von der Schieberichtung abgewandte Kante der Ausgangszelle wird mit dem ebenenabhaengigen „Nicht-Tinte“-Zustand gefuellt. Am Rasterrand ohne Nachbar aendert sich nur die Ausgangszelle. `LayerModel.shiftTileContent(entry, active1, cellIdx, dir, getTile, registerTile)` ersetzt die entfernte Ganz-Ebenen-Funktion `shiftLayerContent`. `EditorRoom:shiftActiveLayer(direction, cellIdx)` ruft sie synchron und `recompositeCell` fuer die 1-2 geaenderten Zellen (ohne `cellIdx`: die Editor-Cursor-Zelle). Die ZoomRoom reicht die Zelle unter dem **Zoom-Cursor** durch und laesst den Cursor stehen — so schiebt wiederholtes B + Pfeil dieselbe Zelle weiter, der Inhalt wandert Spalte fuer Spalte in den Nachbarn und bleibt dort.
- Begruendung: Zwei Rueckmeldungen aus dem Hardware-Test. (1) *Zu langsam:* die Ganz-Ebenen-Verschiebung kostete gemessen ~192.000 `image:sample()`-Aufrufe + 375 `image.new()` **pro Tastendruck**. (2) *Falscher Umfang:* verschoben werden soll nur die Cursor-Zelle, der Inhalt soll in den Nachbarn wandern und bleiben. Die zweite Einschraenkung loest die erste gleich mit: eine 2-Tile-Operation kostet ~2500 Ops und laeuft synchron je Tastendruck — die zwischenzeitlich erwogene aufgeschobene Materialisierung (`pendingShift`/`flushLayerShift`, erster AD-043-Entwurf) entfaellt komplett. Der 2-Tile-Streifen ist die einzige Lesart, die „nur die Cursor-Zelle verschieben“ **und** „Inhalt wandert in den Nachbarn und bleibt“ zugleich erfuellt.
- Konsequenz: Lokal + billig + synchron. `pendingShift`/`flushLayerShift`/`buildZoomContext`-Synthese/`BButtonUp`/alle Flush-Aufrufstellen des ersten Entwurfs entfallen ersatzlos. `LayerModel.shiftLayerContent` + `decodeLayerGrid`/`materializeShiftedGrid`/`imageFromGrid` sind entfernt; die Ganz-Ebenen-Wrap-Semantik (spec.md Edge Case „Pixel Shift Beyond Boundaries“, FR-005) entfaellt — an der Rasterkante geht Inhalt bewusst verloren. `newMockImage` (Testharness) hat weiterhin eine `copy()`-Methode. Headless: die 5 Ganz-Screen-/Deferral-Testabschnitte durch per-Tile-Tests ersetzt (nur Cursor-Zelle + 1 Nachbar; Inhalt wandert + bleibt; Akkumulation ueber 2 Druecke; alle 4 Richtungen; Rasterrand ohne Nachbar; obere Ebene → `absent`; `EditorRoom:shiftActiveLayer(dir, cellIdx)`; ZoomRoom reicht die Cursor-Zelle durch). 394 Assertions gruen, `pdc` sauber, buildNumber 30. Geraete-Messung bleibt offen (Phase 7 T053/T054). Details in [ADR-043](adr/ADR-043-Pixel-Verschiebung-pro-Tile.md).

## 9.32 AD-044: Schuettel-Erkennung als Eigenlogik auf `playdate.readAccelerometer` (Spec 011)

- Status: umgesetzt (Spec 011, US1); `T/W/R`-Endwerte offen bis zum Hardware-Test (Spec Open #4)
- Entscheidung: Der Undo-Dialog wird durch **einmaliges Links-Rechts-Schuetteln** ausgeloest. Das SDK hat **kein** Shake-/Gesten-Ereignis (`readAccelerometer` liefert nur rohe `(x,y,z)` in g), der Sensor war im Projekt bisher **ungenutzt** ⇒ neue Plattformfaehigkeit + begruendete SDK-Abweichung (Constitution I). `ShakeDetector.new(opts?)` → `d:feed(x,y,z,nowMs) -> bool` / `d:reset()`: X-Achsen-Zustandsautomat — Peak `> +T` und Peak `< −T` innerhalb `W` ms → Kante, danach `R` ms Refraktaersperre. Startparameter `T = 0.85 g`, `W = 500 ms`, `R = 1200 ms`. `playdate.startAccelerometer()` in `entered()` der drei Editier-Views (idempotent), `stopAccelerometer()` beim Ruecksprung zu `SelectionRoom`; in der `FrameManagementView` **nicht** ausgewertet (B durch Halte-Geste belegt, R6). Jeder Editier-View liest einmal pro `update()` `readAccelerometer()` und reicht das Sample an `EditorRoom:onShakeSample(x,y,z,commitAndReturn?)`; `EditorRoom` besitzt die eine `ShakeDetector`-Instanz.
- Begruendung: Nur die **Richtungssequenz** „links und rechts" unterscheidet die bewusste Geste von „geruettelt"/Gehen (Fehlalarm, SC-006). `nowMs` wird hereingereicht → `feed` ist eine reine Funktion des Sample-Stroms, mit Mock-Uhr Frame-fuer-Frame headless testbar (kein `playdate.ui`-Ja/Nein-Dialog vorhanden; Menue-Slots + Tasten in den Editier-Views alle belegt). Sensor nur in den Editier-Views → Batterie / Zoom-View-FPS geschont.
- Konsequenz: SDK-frei, headless voll abgedeckt (V12–V16). `docs/arc42/02` fuehrt das Accelerometer jetzt als Eingabefaehigkeit. **Offen**: `T/W/R` am Geraet justieren (≥ 9/10 bewusste Bewegungen, 2 min ohne Fehlalarm), Endwerte in ADR-044 nachtragen, Spec Open #4 schliessen; die Justierung aendert `Source/ShakeDetector.lua` → eigener `buildNumber`-+1-/`pdc`-Zyklus. Risiko R-27/R-28 (Kap. 11). Details in [ADR-044](adr/ADR-044-Schuettel-Erkennung-Accelerometer.md).

## 9.33 AD-045: Undo-Modell — 3 Schritte, sitzungslokal, Voll-Snapshot des Pre-Zustands (Spec 011)

- Status: umgesetzt (Spec 011, US1/US2)
- Entscheidung: `UndoHistory` (Ringpuffer `MAX = 3`, FIFO) haelt Pre-Zustands-Snapshots fuer **genau vier** riskante Operationen — Clear Screen (nur aktive Ebene), Frame loeschen (`FrameManagementView.deleteMarked`, **nicht** der tote `EditorRoom.deleteCurrentFrame`), 90°-Rotation, Pixel-Verschiebung (ADR-043). Feingranulares Malen zaehlt **nicht** (2 Clarifications). `content`-Eintrag: je betroffener Zelle `{prevPosIndex, prevImage}`; `deleteFrame`-Eintrag: tiefe Kopie `frameLayers[index]` + `frames[index]`-Kopie (oder `nil`). Zwei `apply`-Pfade (`applyContentEntry`/`applyDeleteFrameEntry`), Anwendung **nur** in `EditorRoom:undoLast()`. `peekValid(imageData) -> entry, reason` sortiert **vor** dem Dialog nicht-anwendbare Eintraege aus (fehlender Ziel-Frame → FR-006; `deleteFrame` bei 12 Frames → `reason = "frame-limit"`, FR-007). `resolvePrevIndex` bevorzugt den index-stabilen `prevPosIndex` (die Imagetable waechst nur, nummeriert nie um — `ImageStoreCodec.newSaveOperation` ist reine Transformation), `prevImage` ist nur das Sicherheitsnetz. Kein Redo, keine Persistenz (`frames.json` bleibt `"1.1"`).
- Begruendung: Inverse Deltas brechen bei geteilten Tiles / Umnummerierung; der Bild-Referenz-Weg konsultiert nie blind einen alten Index → FR-008 („Speichern leert den Verlauf nicht") bleibt widerspruchsfrei, Constitution II bleibt PASS. „B-Halte-Run = ein Eintrag" (`coalesceTarget` + `runOpen`, `endShiftRun` bei `BButtonUp`/Raumwechsel/Commit): jeder 1-px-Druck als eigener Eintrag wuerde den 3er-Puffer sofort fuellen. 12-Grenze in `peekValid` statt in `undoLast`: FR-012 verlangt einen Dialog nur bei garantiertem Erfolg (kein „rejected" nach dem A-Druck). RAM worst case < ~100 KB (3 Eintraege).
- Konsequenz: `EditorRoom:clearUndoHistory()` (→ `undoHistory:clear()` + `shakeDetector:reset()` + `shiftRun = nil`) in `handleLoadSuccess` + allen `SelectionRoom`-Wechseln → SC-008 (Verlauf nach Bildwechsel garantiert leer). **Zwei Implementierungs-Fallen festgehalten** (headless-verifiziert): (1) `shiftRun` muss in **allen** Load-/Save-Pfaden auf `nil` — sonst koalesziert ein Shift im neuen Bild in einen Eintrag des alten; (2) bedingungsloses `registerTile(prevImage)` erzeugt falsche Indizes → `resolvePrevIndex` bevorzugt `prevPosIndex`. `UndoPrompt.currentLabel()`-Accessor + Accelerometer-Mock fuer die Tests. 494 Assertions gruen, `pdc` sauber, buildNumber 32. Details in [ADR-045](adr/ADR-045-Undo-Modell-3-Schritt-sitzungslokal.md).

## 9.34 AD-046: Modaler Undo-Dialog — ein Modul, vollstaendige Modalitaet, Commit vor Label (Spec 011)

- Status: umgesetzt (Spec 011, US1/US3)
- Entscheidung: `UndoPrompt` als **ein** Singleton-Modul nach dem `SelectionRoom.confirmingDelete`-Muster (`open`/`isOpen`/`handleA`/`handleB`/`draw`/`reset` + `currentLabel`). `open` ist No-op, wenn bereits offen (FR-015). `handleA` schliesst **erst**, ruft **dann** `onConfirm` genau einmal. Jeder der drei Editier-Views ruft `UndoPrompt.draw()` am Ende von `draw()` (Redraw-Bedingung `… or UndoPrompt.isOpen()`) und gated **jeden** Input-Callback + Crank-Block auf `isOpen()` (A → `handleA`, B → `handleB`, sonst frueh-`return`; FR-013). `EditorRoom:undoRequest(commitAndReturn?)` fuehrt `commitAndReturn()` **vor** `peekValid` aus (aus Zoom-/Pixel-View: offene Edits committen + zurueck Tile View), damit das Label zur Aktion passt, die „(A) Ja" anwendet.
- Begruendung: Constitution IV (bewaehrtes Muster wiederverwenden), FR-013/FR-015 an **einer** testbaren Stelle statt drei `confirmingUndo`-Kopien. Commit-first: der Rotation-Eintrag entsteht erst beim Commit (`ZoomRoom:setNewTile` → `recordRotation`) — waehlte `undoRequest` das Label davor, zeigte ein Schuetteln im Pixel-View das Label des aelteren Eintrags, waehrend „(A) Ja" die committete Rotation zuruecknimmt (Label ≠ Wirkung, FR-016-Bruch). Der Dialog erscheint dann im Tile View, wo das Undo-Ergebnis ohnehin sichtbar wird.
- Konsequenz: FR-013/FR-015/FR-016 zentral; V17–V25 headless gruen. **Bewusst in Kauf genommen**: ein Schuetteln im Zoom-/Pixel-View **ohne** vorhandenen Undo committet die offenen Edits + wechselt in den Tile View, bevor „Nothing to undo" erscheint (bewusste Geste, Commit nicht destruktiv). **Einzeilige Abweichung von research.md R7**: dort committet der `onConfirm`-Callback; umgesetzt ist Commit in `undoRequest` vor `peekValid` — Wirkung identisch, nur Reihenfolge Commit ↔ Dialog getauscht. Details in [ADR-046](adr/ADR-046-Modaler-Undo-Dialog.md).

## 9.35 AD-047: CR-01 praezisiert — beide Crank-Lese-APIs jeden Frame entleeren (Spec 011, Code-Review)

- Status: umgesetzt (Spec 011, Code-Review-Nachbesserung Batch 2, Findings F1/F2)
- Entscheidung: CR-01/PR-01 heisst jetzt „pro `update()` **steuert genau eine** Crank-Lese-API die Logik (B-Zweig `getCrankTicks(4)`, Ohne-B-Zweig `getCrankChange()`), **beide** werden aber jeden Frame **einmal gelesen** und der nicht genutzte Wert verworfen". `EditorRoom:handleCrank()` und `PixelRoom:update()` lesen `crankTicks`+`crankChange` am Block-Anfang; bei offenem Undo-Dialog und in den Load-/Save-Zweigen des `EditorRoom:update()` werden beide APIs ebenfalls nur zum Drain gelesen. `ZoomRoom` war schon konform.
- Begruendung: `getCrankTicks(n)` ist zustandsbehaftet („Ticks seit dem letzten Aufruf"). Wird die API waehrend einer laengeren Picker-/Rotationsdrehung nie gelesen, entlaedt der erste B-Frame den kompletten Rueckstand als Phantom-Zoom bzw. Sprung in die Frame-Verwaltung; bei offenem Dialog stauten beide Zaehler. Die „nur eine lesen"-Regel schuetzt vor **Signal-Aufteilung** einer laufenden Geste — die passiert nur, wenn beide Werte **ausgewertet** werden, nicht wenn einer verworfen wird (`getCrankChange`/`getCrankTicks` fuehren getrennte SDK-Basiswerte).
- Konsequenz: `Source/EditorRoom.lua`, `Source/PixelRoom.lua` Crank-Block + Kommentare; CR-01-Formulierungen in arc42 05/06/08 und Risiko R-22 (arc42 11) nachgezogen. Headless: Mock-Aufrufzaehler `crankTicksReadCount`/`crankChangeReadCount`; neue Abschnitte pruefen fuer EditorRoom **und** PixelRoom, dass jeder Zweig (B / ohne B / offener Dialog) beide Zaehler erhoeht; die CR-01/PR-01-Regressionstests (Zoomkette loest weiterhin aus) bleiben gruen. buildNumber 33 → 34, `pdc` sauber, 535 Assertions. Details in [ADR-047](adr/ADR-047-CR-01-Crank-Zaehler-jeden-Frame-entleeren.md).

## 9.36 AD-048: Frame-Verwaltung als dauerhafter Room (Spec 010, 8./9. Runde)

- Status: umgesetzt (Spec 010, 8. Runde aus dem Hardware-Test, 9. Runde aus `/speckit-clarify`)
- Entscheidung: `FrameManagementView` ist ein regulaerer Room im `switchRoom`-Rotationsschema statt eines „B halten"-Modals. Eintritt unveraendert (B + Kurbel rueckwaerts aus dem Tile View, `EditorRoom:handleCrank`), **Verlassen mit B + Kurbel vorwaerts** — ausgewertet erst, nachdem B seit `entered()` **einmal losgelassen** wurde (`bReleasedSinceEnter`); der Room liest pro `update()` nur `getCrankTicks(4)` (CR-01/AD-047) in einen `crankAccu`, der bei nicht gehaltenem B auf 0 faellt. Frames als `playdate.ui.gridview`-Thumbnail-Raster (3 Spalten, `thumbCache` je Position); **A ist ein Markieren/Aufheben-Umschalter** (loescht nie); D-Pad bei markiertem Frame verschiebt ihn in der Sequenz (Links/Rechts = ±1, Hoch/Runter = NUM_COLS als **sequenzielle Nachbar-Swaps**, je Schritt ein `EditorRoom:onFramesReindexed({swapped})`). Loeschen + Duplizieren liegen im **System-Menue**: „delete frame" oeffnet den A/B-Bestaetigungsdialog (wiederverwendet aus `SelectionRoom.confirmingDelete`/`drawConfirmDeleteDialog`), wirkt auf den Cursor-Frame, abgelehnt bei nur 1 Frame; „duplicate frame" fuegt eine tiefe Kopie an `cursor+1` ein (`onFramesReindexed({inserted})`), abgelehnt bei 12 Frames.
- Begruendung: Der „B halten"-Modal war fuer echtes Umsortieren unbequem und hatte eine dokumentierte B-Timing-Sackgasse (Commit `c2cbb6f`). Ein dauerhafter Room mit dem bewaehrten `SelectionRoom`-Raster + -Steuerung fuegt kein neues Paradigma hinzu (Constitution IV) und entfernt Zustand (`bWasHeld`, das B-Loslassen-Exit-Automat). Die Arming-Bedingung macht Eintritt/Verlassen symmetrisch, ohne auf Kurbel-Dezeleration zu spekulieren (headless-testbar). Reorder als Folge von Nachbar-Swaps haelt die Spec-011-`{swapped}`-Payload gueltig — kein neues Reindex-Format fuer die Umordnung.
- Konsequenz: `Source/FrameManagementView.lua` neu geschrieben (`entered`/`update`/`inputHandler`/`draw`/`drawCell` + `moveCursor`/`moveMarked`/`pressA`/`onMenuDelete`/`confirmDelete`/`cancelDelete`/`onMenuDuplicate`/`buildThumbnails`); `Source/UndoHistory.lua` `remapFrames` bekommt den `{inserted}`-Fall (Spiegel von `{removed}`: Eintraege mit Index `>= i` +1, nichts verworfen); `Source/EditorRoom.lua` `onFramesReindexed` nimmt `{inserted}` (Pass-through). `main.lua`-Verdrahtung unveraendert. Die Schuettel-Geste bleibt hier **inaktiv** — Spec 011 FR-010 schliesst die Frame-Verwaltung namentlich aus; der Room startet den Accelerometer nicht (der R6-Grund „B ist gehalten" ist mit dem persistenten Room hinfaellig, das Ergebnis nicht). Headless: `FrameManagementView`-Abschnitte neu (Toggle, Raster-Nav, Hoch/Runter-Dekomposition = 3 `{swapped}`, Menue-Loeschen mit Bestaetigung, Menue-Duplizieren, 12er-Grenze, armierter Exit); V9/V23b/F4/V21 + `remapFrames({inserted})` gruen. buildNumber 39 → 40, `pdc` sauber. Details in [ADR-048](adr/ADR-048-Frame-Verwaltung-persistenter-Room.md).

## 9.37 AD-049: Konsolidierte Tile-View-Overlay-Leiste (Spec 010, 8. Runde)

- Status: umgesetzt (Spec 010, 8. Runde aus dem Hardware-Test)
- Entscheidung: Frame/Ebenen-Label (FR-015), Tile-Picker-Filmstreifen (FR-025), „Tile N picked"-Toast (FR-027) und Statustexte teilen sich EINE Leiste in der dem Tile-Cursor **abgewandten** Bildschirmzone. Horizontale Haelfte weiter nach `cursor.x` (Spec 006 FR-003), vertikaler Rand nach `cursor.y`: `overlayAnchor(cursorY, GRID_ROWS)` → `"bottom"` fuer die obere Cursor-Haelfte, sonst `"top"` (Gleichstand → `"bottom"`). `Bauchbinde:draw(lines, side, vAnchor, w, h)` zeichnet mehrzeilig (Label + Status als zwei Bandzeilen); `drawBottom(text, side, w, h)` bleibt signaturgleicher Einzeiler-Wrapper. Der Tile-Picker liegt bei Sichtbarkeit in derselben Zone (`drawTilePickerOverlay(vAnchor)`), **nicht mehr bildschirmmittig**; ist zugleich Status zu zeigen, weicht er auf den Gegen-Anker aus. Der Undo-Dialog (Spec 011, `UndoPrompt`) bleibt eine **eigene, koordinierte Schicht** darueber.
- Begruendung: Der zentrierte Tile-Picker verdeckte Bild und Cursor (Hardware-Test); Label und Statuszeile kollidierten unten-links, wenn der Cursor rechts stand. Eine cursorabgewandte Leiste folgt der schon fuer die Bauchbinde etablierten Spec-006-FR-003-Konvention, nur zusaetzlich vertikal. Den Undo-Dialog getrennt zu lassen respektiert Spec 011 FR-013 (volle Modalitaet) und vermeidet, Spec 011 wieder zu oeffnen.
- Konsequenz: `Source/Bauchbinde.lua` (`draw` neu, `drawBottom` Wrapper); `Source/EditorRoom.lua` reine Helfer `overlayAnchor`/`overlayRegionRect`/`cursorCellRect` (headless via `EditorRoom.*`), `draw()` komponiert eine Zeilenliste + einen Picker-Aufruf, der separate fixe `drawBottom(statusMessage, "left", …)` entfaellt. Headless: neue SC-008-Sektion (Leiste schneidet fuer jede Cursorzeile die Cursor-Zelle nie; Picker/Status ueberzeichnen sich nicht) + `drawBottom`-4-Arg-Kompatibilitaet; bestehende Bauchbinde-Tests unveraendert gruen. buildNumber 37 → 39, `pdc` sauber. Details in [ADR-049](adr/ADR-049-Konsolidierte-Overlay-Leiste.md).

## 9.38 AD-050: Kurbelrichtung unterscheidet Upload und Download (Spec 012)

- Status: umgesetzt (Spec 012)
- Entscheidung: Ein vorzeichenbehafteter Akkumulator (±720°) im `SelectionRoom`: vorwaerts (Uhrzeigersinn) = Upload des selektierten Bildes (Spec 004, unveraendert), rueckwaerts = Download (bei jedem Eintrag). Richtungswechsel baut erst bis 0 ab; Anzeige ab 15° als Box mit Ring in Drehrichtung (`gfx.drawArc`), Pfeil hoch/runter, `UPLOAD`/`DOWNLOAD`, Prozent.
- Begruendung: Nutzerwunsch, spiegelbildlich zur bewaehrten Geste, kein freier Menueslot (Spec 004 R1), Wackeln loest nichts aus.
- Konsequenz: Spec 004 FR-013 (Gegenrichtung = Reset) endgueltig verworfen. Details in [ADR-050](adr/ADR-050-Kurbelrichtung-Upload-Download.md).

## 9.39 AD-051: Geraete-Endpunkte `/sync/*` (Spec 012)

- Status: umgesetzt (Spec 012)
- Entscheidung: `GET /sync/images|sheet/{id}|frames/{id}` mit `X-Session-Token`, eigener Front-Controller; `/download/pdi` bleibt 410 (Spec 009). Upload-Antwort zusaetzlich mit `hash`.
- Begruendung: Zweckentrennung Mensch/Geraet, keine Migration (Hash/Name aus Dateien), Handler ohne DB testbar.
- Konsequenz: neue Rewrite-Regeln in `deploy.sh`. Details in [ADR-051](adr/ADR-051-Geraete-Sync-Endpunkte.md).

## 9.40 AD-052: Bild-Import im Backend, Dithering im Browser (Spec 012)

- Status: umgesetzt (Spec 012)
- Entscheidung: Seite `/import` mit Cropper.js 1.6.2 (MIT, lokal), 5:3-Ausschnitt, Dithering (Floyd–Steinberg, Atkinson, Bayer 4/8, Schwelle) mit Live-Vorschau im Browser; der Server validiert das PNG, quantisiert hart auf 1 Bit, zerlegt in eindeutige 16x16-Tiles und speichert ein natives Projekt. `Tools/Importer` (Pulp) entfaellt.
- Begruendung: WYSIWYG + fluessige Vorschau, eine verbindliche Zerlege-/PDI-Implementierung, Constitution II.
- Konsequenz: einzige neue Drittbibliothek; Originalfoto bleibt im Browser. Details in [ADR-052](adr/ADR-052-Bild-Import-im-Backend.md).

## 9.41 AD-053: PDI-Encoder wie `writeImage` (Spec 012)

- Status: umgesetzt (Spec 012)
- Entscheidung: zlib-komprimiertes PDI, Stride Vielfaches von 4, keine Rand-Beschneidung, Alpha nur bei Bedarf; Parser liefert Alpha-Zeilen.
- Begruendung: genau die vom Geraet bekannte Form; per pdi.md belegt; Round-Trip-Tests.
- Konsequenz: Geraet validiert jeden Download vor dem Index (R-35). Details in [ADR-053](adr/ADR-053-PDI-Encoder.md).

## 9.42 AD-054: Sync-Record per Hash, Kopie statt Ueberschreiben (Spec 012)

- Status: umgesetzt (Spec 012)
- Entscheidung: `sync/state.images[id] = {hash, lastEdited}`; NEW/UPDATED per Hash; bei ungesicherten lokalen Aenderungen Kopie `<name>-copy[-n]`; Download erst in `saves/_incoming`, Lader-Validierung, Index zuletzt.
- Begruendung: Uhren nicht vergleichbar; Datenverlust ausgeschlossen.
- Konsequenz: konservativ mehr Kopien (R-37). Details in [ADR-054](adr/ADR-054-Sync-Record-und-Konfliktregel.md).

## 9.43 AD-055: CI mit GitHub Actions ohne Deployment (Spec 012)

- Status: umgesetzt (Spec 012, Schritt 0)
- Entscheidung: Lua 5.4 Headless-Tests, PHP 8.1/8.3 Lint + datenbankfreie Tests, node-Syntax + Dither-Tests je Push; kein Deployment, kein `pdc`.
- Begruendung: Bau-Server ohne Lua/PHP/SDK; Constitution V Gate 1 automatisiert pruefbar.
- Konsequenz: Deployment blieb zunaechst eine Idee. Spaeter wurde ein separater Workflow fuer Merges nach `main` mit manueller Freigabe eingefuehrt; der CI-Testlauf selbst deployt weiterhin nicht. Details zum urspruenglichen Entscheid in [ADR-055](adr/ADR-055-CI-GitHub-Actions.md).

## 9.44 Nachtrag Spec 012: Backend versteht `frames.json` v1.1

- Status: umgesetzt (Spec 012, FR-015) — Fund bei der Analyse
- Entscheidung: `Validation::validateFramesJsonSchema` akzeptiert v1.1 (1–3 Ebenen, Position 0 nur oben; Dekodierung assoziativ), `FrameComposer` komponiert Ebenen inkl. PDI-Alpha fuer PNG/GIF.
- Begruendung: Seit Spec 010 schreibt das Geraet v1.1; das Backend lehnte diese Uploads mit 400 ab.
- Konsequenz: Kap. 11 T-B1 erledigt; PHP-Tests fuer v1.0/v1.1.

## 9.45 AD-056: Tile-Nummer = Rang in der kanonischen Reihe, Umordnen per Index-Tausch (Spec 013)

- Status: umgesetzt (Spec 013)
- Entscheidung: Sichtbare Tile-Nummer = Rang in `{1, 2} ∪ verwendete Tiles` (aufsteigend nach internem Index, `TileOrder.canonicalList`) = Index nach dem naechsten Speichern; ueberall gleich (Tilemap-Ansicht, Pause, Picker, Pipette). Umordnen tauscht zwei interne Indizes vollstaendig (`TileOrder.swapRaw`: Imagetable, alle Ebenen aller Frames, Composite-Cache, `hashIndex`, Pipetten-Auswahl). Tile 1/2 fest. Kein neues Format; die Speicherbereinigung erhaelt die Reihenfolge. Undo: ein Markier-Vorgang = ein `tileOrder`-Eintrag.
- Begruendung: Bijektion auf den Verweisen → Bild pixelgleich; kein Leser muss etwas Neues lernen (Constitution II); interne Indizes springen beim Speichern.
- Konsequenz: Umordnen aendert den Sync-Hash (gewollt, loest die Spec-012-Annahme ab); Picker-Labels zeigen Nummern statt interner Indizes. Details in [ADR-056](adr/ADR-056-Tile-Nummer-und-Umordnen-per-Index-Tausch.md).

## 9.46 AD-057: Tilemap-Ansicht als dritte Stufe der B+Kurbel-Kette (Spec 013)

- Status: umgesetzt (Spec 013)
- Entscheidung: Frame-Verwaltung + B + Kurbel rueckwaerts (armiert) → `TilemapView`, zurueck mit B + Kurbel vorwaerts (armiert). `playdate.ui.gridview`, 8 Spalten, Tiles 2x per `drawScaled`, Nummer in der Systemschrift; Bedienung wie die Frame-Verwaltung plus Kurbel ohne B (30°/Schritt). Systemmenue dort leer. Pause-Bild (jetzt 6 x 5 Tiles mit Nummer) und Speichern beim Beenden auch in Frame-Verwaltung/Tilemap.
- Begruendung: gleiche Metapher wie die Zoomkette, keine neue Geste, bewaehrtes Widget/Bedienmuster (Constitution I/IV).
- Konsequenz: Schuettel-Undo fuer das Umordnen erst in Tile/Zoom/Pixel View. Details in [ADR-057](adr/ADR-057-Tilemap-Ansicht-in-der-Kurbelkette.md).

## 9.47 AD-058: Zoom-Commit behaelt die Nummer eines nur einmal verwendeten Tiles (Spec 013)

- Status: umgesetzt (Spec 013)
- Entscheidung: Commit-Reihenfolge je Zelle: Dedup → sonst, wenn das bisherige Tile (> 2) im ganzen Bild nur an dieser Zelle vorkommt (Ebenen, Composite-Cache, Snapshots geloeschter Frames), neuer Inhalt unter seinem Index → sonst anhaengen. Gilt auch fuer das Rotation-Undo.
- Begruendung: Sonst aendert jede Korrektur eines Einzel-Tiles dessen Nummer und verschiebt alle spaeteren.
- Konsequenz: Pixel-Verschiebung legt weiter neue Tiles an (R-41). Details in [ADR-058](adr/ADR-058-Nummernerhalt-beim-Zoom-Commit.md).

## 9.48 AD-059: Sync-Code ueber das Systemmenue, Geraete-ID in der Statuszeile (Spec 014)

- Status: umgesetzt (Spec 014)
- Entscheidung: Statuszeile im Auswahlscreen `ID <UID>` (verknuepft) bzw. `not linked yet`; Systemmenue-Eintrag „sync code“ ersetzt „new image“ und oeffnet den QR-/PIN-Screen aus Spec 004 (mit ID-Zeile) bzw. einen Hinweis „Not linked yet“. Keine UID/PIN-Erzeugung durch die Anzeige; PIN nie im Log.
- Begruendung: SDK-Grenze von drei Menue-Eintraegen, „new image“ redundant zu „+ New Image“; nur eine dem Backend bekannte UID ist nuetzlich.
- Konsequenz: Pause-Bild bleibt ohne PIN. Details in [ADR-059](adr/ADR-059-Sync-Code-und-Geraete-ID-im-Auswahlscreen.md).

## 9.49 AD-060: Sync-Jobs im Hintergrund, Abgleich, Server-Projekte im Raster (Spec 014)

- Status: umgesetzt (Spec 014)
- Entscheidung: FIFO-Job-Queue in `SyncService` ueber `RoomOperation` mit stillem Overlay, Tick auch ausserhalb des Auswahlscreens (`main.lua`); Hinweise statt Ergebnis-Screens; Abgleich `GET /sync/images` beim Start/Betreten (60 s Drossel) und nach jedem Sync, Liste nur im Speicher; Server-Projekte ausgegraut im Raster (A = Download), Plaketten fuer nicht hochgeladen/geaendert/Server neuer; Download nie ueber das im Editor offene Bild.
- Begruendung: Netzwerk war bereits asynchron, blockiert haben nur Modals und der lokale Tick; kleinster Umbau, kein neues Format, kein Timer.
- Konsequenz: R-43 (Login je Job), R-44 (kurze synchrone Datei-Schritte). Details in [ADR-060](adr/ADR-060-Sync-im-Hintergrund-und-Abgleich.md).

## 9.50 AD-061: `pdc`-Build in der CI, SDK je Lauf von Panic, kein Cache (Spec 016)

- Status: umgesetzt (Spec 016)
- Entscheidung: Eigener Workflow `.github/workflows/pdx-build.yml` mit drei Jobs: `build` (SDK 3.1.2 per `curl` + `sha256sum -c` nach `$RUNNER_TEMP`, `pdc Source "Hans Dither.pdx"`, ZIP, `upload-artifact` mit `archive: false`), `verify` (laedt das Artefakt wie ein Nutzer und prueft: kein ZIP im ZIP, nur `Hans Dither.pdx/`, keine SDK-Dateien), `release` (nur Tags `v*`, einziger Job mit `contents: write`, `gh release upload --clobber`). Kein `actions/cache`, keine Fremd-Action fuer das SDK, Actions per Commit-SHA gepinnt, PRs aus Forks bauen nicht.
- Begruendung: SDK-Lizenz 1.0 erlaubt Installation und Nutzung zum Bau eigener Spiele, verbietet aber jede Weitergabe; im oeffentlichen Repo ist der Actions-Cache fuer jeden PR-Autor lesbar. `pd-rs/get-playdate-sdk` cached per Default und installiert eine nicht benoetigte ARM-Toolchain.
- Konsequenz: T-B5 erledigt; je Lauf ca. 34 MB Download von Panic. SDK-Update = `SDK_VERSION` + `SDK_SHA256` aendern. Risiko R-016a (Kap. 11). Details in [ADR-061](adr/ADR-061-pdx-Build-in-der-CI.md).

## 9.51 AD-062: Session-Token im Speicher, eine Verbindung je Sync-Job (Spec 017)

- Status: umgesetzt (Spec 017), Gerätetest offen
- Entscheidung: Token aus `/login` nur im RAM, an die UID gebunden, 25 min (Spielzeit und Wanduhr); Login nur ohne gueltiges Token oder nach 401 (genau ein Re-Login + Wiederholung, T022 bleibt). Alle Backend-Requests eines Jobs ueber eine Verbindung mit `setKeepAlive(true)`, Weitergabe an den direkt folgenden Job, Schliessen bei leerer Queue; Neuaufbau nach `connectionClosed`, einmalige Wiederholung nach Fehler auf wiederverwendeter Verbindung. Schalter `TOKEN_CACHE`/`KEEP_ALIVE`.
- Begruendung: Messung: Login inkl. bcrypt und TLS-Aufbau sind der Grossteil der Zeit; SDK erlaubt Folge-Requests auf derselben Verbindung (Inside Playdate 7.24).
- Konsequenz: R-43 erledigt; R-49 bis R-51. Details in [ADR-062](adr/ADR-062-Session-Token-Cache-und-Verbindung-je-Job.md).

## 9.52 AD-063: WLAN vorwaermen, Messzeilen SYNC-HTTP/SYNC-TIMING ohne Geheimnisse (Spec 017)

- Status: umgesetzt (Spec 017)
- Entscheidung: `playdate.network.setEnabled(true, cb)` beim Betreten des Auswahlscreens (nur verknuepft, 20 s Drossel, im naechsten `tick()`); je Request `SYNC-HTTP`, je Job `SYNC-TIMING`; UID in Logs nur `..` + letzte 4 Zeichen, PIN/Token nie.
- Begruendung: AP-Verbindung kann laut SDK ueber 10 s dauern; Gerätezahlen sind Grundlage fuer Spec 017 US2 und muessen weitergegeben werden koennen.
- Konsequenz: R-52 (Radio bis 30 s an). Details in [ADR-063](adr/ADR-063-WLAN-vorwaermen-und-Messzeilen.md).

## 9.53 AD-064: Antwortende ohne Content-Length, Liste ohne keep-alive, Debug-Ansicht (Spec 018)

- Status: umgesetzt (Spec 018), Gerätetest offen
- Entscheidung: `GET /sync/images` ohne keep-alive; keep-alive-Antwort ohne `Content-Length` → Verbindung verwerfen, keep-alive bis Neustart aus; Ende zusaetzlich per Abschluss-Chunk, Ruhe + JSON, harte Grenze 20 s; Chunk-Rahmen dekodieren; `json.decode` geschuetzt; Abgleich-Fehler sichtbar (offline still); Debug-Ansicht per A im Code-Screen; Backend setzt `Content-Length`.
- Begruendung: Apache antwortet bei keep-alive chunked; SDK erkennt das Ende laut Doku nur mit `Content-Length` sicher. Server-Projekte erschienen seit Spec 017 nicht mehr, ohne Hinweis.
- Konsequenz: R-50 aktualisiert; Backend-Deploy empfohlen, nicht noetig. Details in [ADR-064](adr/ADR-064-Antwortende-ohne-Content-Length-und-Debug-Ansicht.md).

## 9.54 AD-065: Browser-Bibliotheken im Repo, Asset-Pruefung in CI und Deploy (Spec 019)

- Status: umgesetzt (Spec 019), Pruefung nach dem naechsten Backend-Deployment offen
- Entscheidung: Cropper.js 1.6.2 unveraendert aus dem geprueften npm-Tarball unter `backend/assets/vendor/` eingecheckt (`.gitignore`-Ausnahme); `deploy.sh` mit `ASSET_DIRS` inkl. `assets/vendor`, Abbruch bei fehlenden referenzierten Assets, MIME fuer `.js`/`.css`, Nachpruefung der Cropper-URLs; CI prueft Referenzen gegen Repo, `ASSET_DIRS` und Deploy-Workflow.
- Begruendung: Die Composer-Regel `vendor/` liess die Dateien aus Spec 012 nie ins Repo; `/import` lieferte 404, ohne dass ein Test anschlug.
- Konsequenz: R-39 praezisiert; Fremdcode-Updates nur per Spec mit neuen Pruefsummen. Details in [ADR-065](adr/ADR-065-Vendor-Assets-im-Repo-und-Deploy-Pruefung.md).

## 9.55 AD-066: Ausschnitt groesser als das Bild, Fuellung im Browser (Spec 020)

- Status: umgesetzt (Spec 020), Browser-Pruefung nach dem naechsten Backend-Deployment offen
- Entscheidung: `/import` mit Cropper.js `viewMode 0`, festem 5:3-Rahmen und Zoom-Untergrenze per Event `zoom` (halbe Einpassen-Groesse); Knoepfe Einpassen/Fuellen/Zuruecksetzen; Fuellfarbe Weiss/Schwarz wird nach dem Dithern hart gesetzt. Zeichnen und Geometrie im Browser (`dither.js`), Server und `POST /import` unveraendert; Paritaet per CI-Test (node-Ausgabe → PNG → `decodeToRows`/`buildProject`).
- Begruendung: `viewMode 1` hielt den Rahmen im Bild, Hochformat passte nie ganz hinein. Die Vorschau ist das Upload-Bild; Crop-Koordinaten oder Fuellfarbe an den Server haetten keine Wirkung bzw. erzwaengen einen zweiten Dither-Pfad.
- Konsequenz: neues R-53 (Glaettung beim Zeichnen browserabhaengig, akzeptiert). Details in [ADR-066](adr/ADR-066-Import-Ausschnitt-groesser-als-Bild-Fuellung.md).

## 9.56 AD-067: arc42 unter docs/arc42, Diagramme nur als PlantUML C4, CI „Docs“ (Spec 021)

- Status: umgesetzt (Spec 021)
- Entscheidung: arc42 per `git mv` nach `docs/arc42/` (alle Pfade und Links angepasst); alle Grafiken als ```` ```plantuml ````-Bloecke mit C4-PlantUML aus `Tools/plantuml/c4/` und `stil.puml`; 12 Mermaid-Diagramme ersetzt bzw. verdichtet; neue CI „Docs“ rendert lokal mit festgelegter `plantuml.jar` (SHA-256) und prueft Groesse (≤ 800 × 1200 px) und Mermaid-Verbot. Verfassung 1.4.0, Prinzip VI.
- Begruendung: Regel des Nutzers fuer alle Repos; die Architektur-Seite liest nur `docs/arc42/` und rendert nur PlantUML lokal.
- Konsequenz: Werkzeug unter `Tools/` statt `tools/` (Ordner existiert, macOS unterscheidet Gross-/Kleinschreibung nicht). Einzel-ADRs in `docs/arc42/adr/` erscheinen nicht auf der Architektur-Seite (keine Unterordner), Kap. 9 fasst sie zusammen. Details in [ADR-067](adr/ADR-067-arc42-unter-docs-und-PlantUML-C4.md).
