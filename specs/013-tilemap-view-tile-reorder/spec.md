# Feature Specification: Tilemap-Ansicht mit Nummerierung und Umordnen von Tiles

**Feature Branch**: `feature/0.4`

**Created**: 2026-11-29

**Status**: Implemented (Gerätetest durch den Nutzer ausstehend, siehe quickstart.md)

**Input**: Diktat des Nutzers (wörtlich, leicht geglättet): „Es geht ja um Tiles. Ich hätte gerne, dass man auf dem Playdate seine Tilemap auch so sieht wie die Frames; vielleicht gibt es zusätzlich zur Frame-Anordnen-Sicht noch eine Tilemap-Anordnen-Sicht, in der man die Tilemap sieht. Wenn man auf Pause drückt, sieht man ja schon die Tiles. Ich hätte sie gerne nummeriert. Und in der Frame-Ansicht sollte man die einzelnen Tiles auch anordnen können, wenn man das möchte, sodass man sie sich positionieren kann. Wenn man ein Tile an eine andere Stelle schiebt, muss die Tilemap natürlich entsprechend geändert werden.“

Hintergrund: Später soll eine Tilemap mit festen Tile-Nummern (die Nummer eines Tiles ist seine Bedeutung) als Hans-Dither-Bild bearbeitet werden. Umordnen und eine stabile, sichtbare Nummerierung sind deshalb der Kern dieses Features.

## Clarifications

### Session 2026-11-29 (autonom getroffene Annahmen, kein Rückfrage-Blocker)

- Q: Was ist „die Nummer“ eines Tiles? → A: Die **Position des Tiles in der gespeicherten Tilemap** (`sheet.pdi`, 1-basiert, wie die Indizes in `frames.json`, Spec 001). Während einer Sitzung zeigt Hans Dither überall (Tilemap-Ansicht, Pause-Ansicht, Tile-Picker, Pipetten-Meldung) **genau die Nummer, die das Tile nach dem nächsten Speichern hat**. Tile 1 ist immer Weiß, Tile 2 immer Schwarz; danach folgen alle im Bild verwendeten Tiles in ihrer Reihenfolge.
- Q: Wie erreicht man die neue Ansicht? → A: Als **nächste Stufe der bekannten Kurbelkette**: Tile View → (B + Kurbel rückwärts) → Frame-Verwaltung → (B + Kurbel rückwärts) → **Tilemap-Ansicht**. Zurück geht es jeweils mit B + Kurbel vorwärts. Wie in der Frame-Verwaltung ist die Geste erst „scharf“, nachdem B seit dem Betreten einmal losgelassen wurde (der Kurbel-Nachlauf der Eintrittsgeste wirft einen nicht durch zwei Ansichten).
- Q: Wie sieht die Ansicht aus? → A: Ein scrollendes Raster aller Tiles in Nummernreihenfolge, **8 Spalten**, jedes Tile **doppelt vergrößert** (32×32 Pixel) mit seiner **Nummer darunter**. Kopfzeile mit Titel, Tile-Anzahl und Bedienhinweis. Mehr Tiles als auf einen Bildschirm passen (rund 32) werden **gescrollt statt geblättert** — das Raster folgt dem Cursor, wie das Raster der Frame-Verwaltung (SDK-Gridview).
- Q: Bedienlogik? → A: **Gleich wie die Frame-Verwaltung (Spec 010):** D-Pad bewegt den Cursor; **A markiert** das Tile unter dem Cursor bzw. hebt die Markierung auf; **D-Pad bei markiertem Tile verschiebt es** (Links/Rechts = eine Position, Hoch/Runter = eine Rasterzeile = 8 Positionen, als Folge einzelner Nachbar-Schritte); an den Enden wird geklemmt. Zusätzlich bewegt die **Kurbel ohne B** in 30°-Schritten den Cursor bzw. das markierte Tile um eine Position — praktisch bei vielen Tiles.
- Q: Tausch oder Einfügen? → A: **Einfügen (Verschieben)**: Das markierte Tile wandert durch die Reihe, die übersprungenen Tiles rücken um eine Position nach. Technisch ist jeder Schritt ein Tausch mit dem Nachbarn; ein Tausch zweier beliebiger Tiles ist mit einem einzelnen Schritt identisch.
- Q: Was ist mit Tile 1 und 2? → A: **Fest.** Sie werden angezeigt, lassen sich aber nicht markieren (Hinweis „Tile 1 + 2 are fixed“), und kein Tile kann auf Position 1 oder 2 geschoben werden (geklemmt bei 3). So bleibt die Editor-Invariante (Malen ohne Pipette wechselt zwischen 1 und 2) erhalten.
- Q: Was passiert mit dem Bild beim Umordnen? → A: **Sichtbar nichts.** Alle Frames und alle drei Ebenen (Spec 010) werden umnummeriert, sodass jede Zelle weiterhin genau dasselbe Bild zeigt. Nur die Nummern der beteiligten Tiles ändern sich.
- Q: Zerstört das Speichern die Reihenfolge wieder (Dedup/Bereinigung, Spec 001/009)? → A: **Nein.** Die Bereinigung beim Speichern entfernt weiterhin nur unbenutzte Tiles und behält die **relative Reihenfolge** aller übrigen bei; sie sortiert nicht nach Inhalt oder erstem Vorkommen. Neue Tiles werden beim Malen **hinten angehängt**. Die angezeigten Nummern sind bereits die Nummern nach dem Speichern (siehe erste Frage), deshalb ändert das Speichern keine sichtbare Nummer.
- Q: Bleibt die Nummer erhalten, wenn ich ein Tile im Zoom bearbeite? → A: **Ja, wenn das Tile nur an dieser einen Stelle vorkommt**: Dann bekommt es den neuen Inhalt unter seiner alten Nummer (statt wie bisher als neues Tile hinten angehängt zu werden und das alte zu verwaisen). Kommt es an mehreren Stellen vor, entsteht wie bisher ein neues Tile am Ende (die anderen Stellen behalten das alte). Entsteht durch die Bearbeitung ein Inhalt, den es schon gibt, wird wie bisher das vorhandene Tile verwendet (Dedup). Das gilt auch für das Rückgängigmachen einer Rotation (Spec 011).
- Q: Was passiert mit Tiles, die nicht mehr verwendet werden? → A: Sie fallen wie bisher weg; die Nummern dahinter rücken auf. Das sieht man **sofort** in allen Ansichten (nicht erst nach dem Speichern), weil die Nummerierung immer den gespeicherten Stand vorwegnimmt.
- Q: Nummern in der Pause-Ansicht? → A: Ja. Jedes Tile der Pause-Vorschau zeigt seine Nummer darunter. Damit die Nummern lesbar bleiben (Systemschrift), zeigt die Pause-Ansicht künftig die **ersten 30 Tiles** in Originalgröße (6 × 5) statt bisher 120 verkleinerte; die Gesamtzahl „Tiles: N“ bleibt vollständig. Alle Tiles zeigt die Tilemap-Ansicht.
- Q: Undo (Spec 011)? → A: Ein **Markier-Vorgang** (A markieren → beliebig viele Schritte → A aufheben, Cursor wegbewegen oder Ansicht verlassen) ist **ein** Undo-Eintrag „Undo Tile-Umordnung?“. Rückgängig gemacht wird wie bei „Frame löschen“ per Schütteln in Tile View, Zoom oder Pixel View (die Tilemap-Ansicht selbst nimmt wie die Frame-Verwaltung keine Schüttel-Geste an).
- Q: Ändert das Umordnen den Inhalts-Hash des Cloud-Syncs (Spec 012)? → A: **Ja, und das ist gewollt.** Die Tile-Reihenfolge trägt ab jetzt Bedeutung; ein umgeordnetes Bild ist ein geänderter Stand (Upload legt einen neuen Server-Stand an, ein anderes Gerät sieht es als „UPDATED“). Das Backend speichert `sheet.pdi` und `frames.json` unverändert und rendert Tiles in Sheet-Reihenfolge — es ordnet nichts um.
- Q: Was passiert beim Beenden der App in der Frame-Verwaltung oder der Tilemap-Ansicht? → A: Wie im Editor wird gespeichert (bisher speicherte nur Tile/Zoom/Pixel View beim Beenden). Ebenso zeigt die Pause dort die nummerierte Tile-Vorschau.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Tilemap sehen und Nummern ablesen (Priority: P1)

Als Nutzer öffne ich aus der Frame-Verwaltung mit B + Kurbel rückwärts die Tilemap-Ansicht und sehe alle Tiles meines Bildes groß, in Reihenfolge und nummeriert. Ich scrolle mit dem D-Pad oder der Kurbel durch die Liste.

**Why this priority**: Ohne Sicht auf die Tilemap und ihre Nummern ist kein Umordnen und keine Arbeit mit „Nummer = Bedeutung“ möglich.

**Independent Test**: Bild mit 40 verschiedenen Tiles öffnen → Frame-Verwaltung → Tilemap-Ansicht. Die Kopfzeile zeigt 40 Tiles, Tile 1 ist weiß, Tile 2 schwarz, jede Zelle trägt ihre Nummer, Runter scrollt in die nächsten Zeilen bis Tile 40.

**Acceptance Scenarios**:

1. **Given** die Frame-Verwaltung ist offen und B wurde seit dem Betreten einmal losgelassen, **When** der Nutzer B hält und die Kurbel rückwärts dreht, **Then** öffnet sich die Tilemap-Ansicht.
2. **Given** die Tilemap-Ansicht ist offen, **When** der Nutzer sie betrachtet, **Then** zeigt sie alle Tiles in Nummernreihenfolge mit Nummer, 8 pro Zeile; die Nummer entspricht der Position nach dem nächsten Speichern.
3. **Given** das Bild hat mehr Tiles als auf den Bildschirm passen, **When** der Cursor unter die letzte sichtbare Zeile bewegt wird, **Then** scrollt das Raster mit.
4. **Given** die Tilemap-Ansicht ist offen, **When** der Nutzer (nach einem B-Release) B hält und die Kurbel vorwärts dreht, **Then** kehrt er in die Frame-Verwaltung zurück.

---

### User Story 2 - Tiles umordnen, Bild bleibt gleich (Priority: P1)

Als Nutzer markiere ich ein Tile mit A und schiebe es mit dem D-Pad oder der Kurbel an eine andere Stelle. Die anderen Tiles rücken nach, mein Bild sieht in allen Frames und Ebenen unverändert aus, nur die Nummern haben sich geändert. Nach dem Speichern und erneuten Öffnen ist die Reihenfolge noch genau so.

**Why this priority**: Das ist der eigentliche Wunsch des Nutzers und die Voraussetzung für Tilemaps mit festen Nummern.

**Independent Test**: Tile 5 markieren, zweimal Links → es ist jetzt Tile 3, die bisherigen Tiles 3 und 4 sind 4 und 5. In der Tile View und in jedem Frame sieht das Bild identisch aus. „save + exit“, Bild neu öffnen, Tilemap-Ansicht: Reihenfolge unverändert.

**Acceptance Scenarios**:

1. **Given** der Cursor steht auf Tile 5, **When** der Nutzer A drückt, **Then** ist Tile 5 sichtbar markiert.
2. **Given** Tile 5 ist markiert, **When** der Nutzer Links drückt, **Then** steht das Tile auf Position 4 und das bisherige Tile 4 auf Position 5; jede Zelle jedes Frames und jeder Ebene zeigt dasselbe Bild wie vorher.
3. **Given** ein Tile ist markiert, **When** der Nutzer Hoch oder Runter drückt, **Then** wandert es um 8 Positionen (an den Enden geklemmt).
4. **Given** ein Tile ist markiert, **When** der Nutzer die Kurbel um 30° dreht, **Then** wandert es um eine Position in Drehrichtung.
5. **Given** ein Tile ist markiert, **When** es auf Position 3 steht und der Nutzer Links drückt, **Then** passiert nichts (Position 1 und 2 sind fest).
6. **Given** der Cursor steht auf Tile 1 oder 2, **When** der Nutzer A drückt, **Then** wird nichts markiert und ein Hinweis erklärt, dass diese Tiles fest sind.
7. **Given** das Bild wurde umgeordnet, **When** es gespeichert und neu geladen wird, **Then** haben alle Tiles dieselben Nummern wie vor dem Speichern.

---

### User Story 3 - Nummern überall gleich (Priority: P2)

Als Nutzer sehe ich dieselbe Nummer eines Tiles in der Pause-Ansicht, im Tile-Picker („Tile N“), in der Pipetten-Meldung („Tile N picked“) und in der Tilemap-Ansicht.

**Why this priority**: Eine Nummer ist nur dann eine Bedeutung, wenn sie überall gleich ist.

**Independent Test**: Ein Tile in der Tilemap-Ansicht an Position 7 schieben, zurück in die Tile View, auf eine Zelle mit diesem Tile die Pipette anwenden → „Tile 7 picked“; Pause drücken → Vorschau zeigt das Tile mit „7“.

**Acceptance Scenarios**:

1. **Given** ein Bild ist im Editor geladen, **When** der Nutzer Pause drückt, **Then** zeigt die linke Bildhälfte bis zu 30 Tiles mit ihrer Nummer darunter sowie „Tiles: N“ und „Frames: M“.
2. **Given** ein Tile hat in der Tilemap-Ansicht die Nummer 7, **When** der Nutzer es mit der Pipette aufnimmt oder im Tile-Picker auswählt, **Then** heißt es dort „Tile 7“.
3. **Given** der Nutzer malt ein neues, bisher nicht vorhandenes Tile, **When** er die Tilemap-Ansicht öffnet, **Then** steht das neue Tile am Ende der Reihe.

---

### User Story 4 - Bearbeiten behält die Nummer (Priority: P2)

Als Nutzer bearbeite ich ein Tile im Zoom (Pixel malen, drehen). Kommt es nur an dieser Stelle vor, behält es seine Nummer.

**Why this priority**: Sonst würde jede Korrektur an einem Tile mit fester Bedeutung dessen Nummer zerstören und alle späteren Tiles verschieben.

**Independent Test**: In einem Bild mit Tiles 1–6, in dem Tile 4 nur einmal vorkommt, Tile 4 im Pixel View ändern und zurückzoomen → Tilemap-Ansicht zeigt den neuen Inhalt unter Nummer 4, Tiles 5 und 6 behalten ihre Nummern.

**Acceptance Scenarios**:

1. **Given** Tile 4 kommt genau einmal im ganzen Bild vor (alle Frames, alle Ebenen), **When** der Nutzer es im Zoom ändert und committet, **Then** trägt es weiterhin die Nummer 4 mit dem neuen Inhalt.
2. **Given** Tile 4 kommt an mehreren Stellen vor, **When** der Nutzer es an einer Stelle ändert, **Then** bleibt Tile 4 an den anderen Stellen unverändert und die geänderte Stelle bekommt ein neues Tile am Ende.
3. **Given** der neue Inhalt existiert schon als Tile 6, **When** der Nutzer committet, **Then** zeigt die Zelle Tile 6 (Dedup), und Tile 4 fällt weg, falls es nirgends mehr vorkommt.
4. **Given** Tiles 1 und 2 werden an einer Stelle bearbeitet, **When** der Nutzer committet, **Then** bleiben Tile 1 (weiß) und 2 (schwarz) unverändert; die Zelle bekommt ein anderes Tile.

---

### User Story 5 - Umordnen rückgängig machen (Priority: P3)

Als Nutzer kann ich eine versehentliche Umordnung per Schütteln rückgängig machen.

**Why this priority**: Konsistenz mit Spec 011; Umordnen ist nicht zerstörerisch, aber mühsam von Hand zurückzudrehen.

**Independent Test**: Tile 8 markieren, dreimal Links, A, zurück in die Tile View, schütteln → Dialog „Undo Tile-Umordnung?“ → A → Tilemap-Ansicht zeigt die alte Reihenfolge.

**Acceptance Scenarios**:

1. **Given** ein Markier-Vorgang hat Tiles verschoben, **When** der Nutzer in der Tile View schüttelt und bestätigt, **Then** ist die komplette Reihenfolge vor dem Markier-Vorgang wiederhergestellt; das Bild sieht weiterhin unverändert aus.
2. **Given** ein Markier-Vorgang ohne Bewegung (markieren, wieder aufheben), **When** der Nutzer schüttelt, **Then** gibt es dafür keinen Undo-Eintrag.

### Edge Cases

- Bild nur aus Weiß und Schwarz: Tilemap-Ansicht zeigt genau Tile 1 und 2; es lässt sich nichts markieren.
- Tile kommt nur auf einer verdeckten Ebene vor (Spec 010): Es wird trotzdem angezeigt und nummeriert und lässt sich verschieben.
- Tiles, die nur als Mischbild mehrerer Ebenen entstehen (interne Darstellung der Tile View), sind keine eigenen Tiles der Tilemap und erscheinen nicht.
- Sehr viele Tiles (bis 375 je Frame): Das Raster scrollt; jeder Verschiebe-Schritt bleibt ohne spürbare Verzögerung.
- Markiertes Tile am Ende der Reihe + Rechts/Runter: geklemmt, keine Änderung.
- System-Menü in der Tilemap-Ansicht: Die Menüeinträge der Frame-Verwaltung („delete frame“, „duplicate frame“) sind dort **nicht** aktiv.
- Undo-Verlauf voll (3 Einträge): Ein neuer Umordnungs-Eintrag verdrängt den ältesten (Spec 011).
- Ein umgeordnetes Bild wird hochgeladen: neuer Server-Stand; beim Herunterladen bleibt die Reihenfolge exakt erhalten.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Die Frame-Verwaltung MUSS mit B + Kurbel rückwärts (nach einem B-Release seit dem Betreten) die Tilemap-Ansicht öffnen; die Tilemap-Ansicht MUSS mit B + Kurbel vorwärts (nach einem B-Release seit dem Betreten) in die Frame-Verwaltung zurückführen.
- **FR-002**: Die Tilemap-Ansicht MUSS alle Tiles des Bildes in Nummernreihenfolge als Raster mit 8 Spalten zeigen, jedes Tile doppelt vergrößert mit seiner Nummer darunter, plus eine Kopfzeile mit Tile-Anzahl und Bedienhinweis; bei mehr Tiles als Platz MUSS das Raster dem Cursor folgend scrollen.
- **FR-003**: Die Menge der Tiles MUSS aus Tile 1, Tile 2 und allen in irgendeinem Frame auf irgendeiner Ebene verwendeten Tiles bestehen; die Nummer eines Tiles MUSS seine Position in dieser aufsteigenden Reihe sein (= Nummer nach dem nächsten Speichern).
- **FR-004**: D-Pad MUSS den Cursor bewegen (Links/Rechts innerhalb der Zeile, Hoch/Runter um eine Zeile, an den Rändern geklemmt); die Kurbel ohne B MUSS den Cursor je 30° um eine Position bewegen.
- **FR-005**: A MUSS das Tile unter dem Cursor markieren bzw. die Markierung aufheben; Tile 1 und 2 DÜRFEN NICHT markierbar sein (Hinweistext statt Markierung).
- **FR-006**: Bei markiertem Tile MÜSSEN D-Pad und Kurbel das Tile verschieben (Links/Rechts/Kurbel-Schritt = 1 Position, Hoch/Runter = 8 Positionen als Folge von Nachbar-Schritten); es DARF NICHT auf Position 1 oder 2 und nicht hinter das letzte Tile gelangen.
- **FR-007**: Jeder Verschiebe-Schritt MUSS die Bilder der beiden betroffenen Tiles tauschen und alle Verweise in allen Frames und allen Ebenen (sowie interne Hilfsdaten der Tile View, die Pipetten-Auswahl und die Dedup-Zuordnung) entsprechend umnummerieren, sodass jede Zelle unverändert aussieht.
- **FR-008**: Speichern MUSS die relative Reihenfolge der verbleibenden Tiles erhalten; unbenutzte Tiles (außer 1 und 2) entfallen weiterhin; neue Tiles MÜSSEN hinten angehängt werden. Laden MUSS die Reihenfolge aus `sheet.pdi` unverändert übernehmen.
- **FR-009**: Die Pause-Ansicht MUSS bis zu 30 Tiles in Originalgröße mit ihrer Nummer darunter zeigen; „Tiles: N“ MUSS weiterhin die vollständige Anzahl der verwendeten Tiles nennen und „Frames: M“ die Frame-Anzahl.
- **FR-010**: Tile-Picker („Tile N“) und Pipetten-Meldung („Tile N picked“) MÜSSEN dieselbe Nummer wie FR-003 zeigen.
- **FR-011**: Ein Commit aus dem Zoom MUSS einem Tile (außer 1 und 2), das im ganzen Bild nur an der bearbeiteten Stelle vorkommt (alle Frames, alle Ebenen, inklusive über Undo wiederherstellbarer gelöschter Frames), den neuen Inhalt unter seiner bisherigen Nummer geben — sofern der neue Inhalt nicht schon als anderes Tile existiert (dann Dedup wie bisher). Dasselbe MUSS beim Rückgängigmachen einer Rotation gelten.
- **FR-012**: Ein Markier-Vorgang mit mindestens einem Verschiebe-Schritt MUSS genau einen Undo-Eintrag „Undo Tile-Umordnung?“ erzeugen; dessen Anwendung MUSS die Reihenfolge vor dem Vorgang vollständig wiederherstellen, ohne das Bild sichtbar zu verändern.
- **FR-013**: Die Tilemap-Ansicht DARF KEINE Menüeinträge der Frame-Verwaltung aktiv lassen.
- **FR-014**: Beenden der App in Frame-Verwaltung oder Tilemap-Ansicht MUSS das Bild speichern wie im Editor; Pause MUSS dort die nummerierte Tile-Vorschau zeigen.
- **FR-015**: Das Backend DARF die Tile-Reihenfolge eines hochgeladenen Projekts NICHT verändern; die Darstellung im Backend MUSS die Sheet-Reihenfolge verwenden.

### Key Entities

- **Tile-Nummer**: 1-basierte Position eines Tiles in der Tilemap. 1 = Weiß, 2 = Schwarz (fest), danach alle verwendeten Tiles in Reihenfolge. Identisch mit dem Index in `frames.json` nach dem Speichern.
- **Tilemap-Reihe**: geordnete Liste aller Tiles (FR-003); Grundlage der Tilemap-Ansicht und aller Nummern.
- **Umordnungs-Schritt**: Tausch zweier benachbarter Tiles der Reihe mit vollständiger Umnummerierung aller Verweise.
- **Umordnungs-Eintrag (Undo)**: Folge der Schritte eines Markier-Vorgangs; Rückgängig = Schritte in umgekehrter Reihenfolge.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Nach beliebig vielen Umordnungs-Schritten zeigt jede Zelle jedes Frames und jeder Ebene pixelgleich dasselbe Bild wie vorher (100 % der Zellen).
- **SC-002**: Nach Umordnen, Speichern und Neuladen hat jedes Tile dieselbe Nummer wie vor dem Speichern (100 %).
- **SC-003**: Tilemap-Ansicht, Pause-Ansicht, Tile-Picker und Pipette nennen für dasselbe Tile immer dieselbe Nummer.
- **SC-004**: Ein Verschiebe-Schritt ist auf dem Gerät ohne wahrnehmbare Verzögerung sichtbar (unter einem Bildschirm-Refresh bei typischen Bildern, deutlich unter einer halben Sekunde bei 12 Frames).
- **SC-005**: Tile 1 und Tile 2 sind nach jeder Folge von Bedienschritten weiterhin Weiß und Schwarz.
- **SC-006**: Ein Markier-Vorgang lässt sich mit einer Schüttel-Bestätigung vollständig zurücknehmen.

## Assumptions

- Die Tilemap-Ansicht ist reine Anordnung: kein Löschen, Duplizieren oder Malen von Tiles dort (YAGNI; Malen bleibt in Tile/Zoom/Pixel View).
- Die Nummer eines Tiles ist erst „fest“, wenn das Tile verwendet wird; ein in keinem Frame mehr verwendetes Tile verschwindet weiterhin (Constitution II: keine ungenutzten Tiles speichern). Tilemaps, deren Tiles unabhängig von der Verwendung im Bild erhalten bleiben sollen, sind ein späteres Feature (z. B. über ein eigenes „Tileset“-Frame, das alle Tiles enthält).
- Die Pixel-Verschiebung (B + Pfeil im Zoom, Spec 010) erzeugt wie bisher neue Tiles am Ende; FR-011 gilt nur für den Zoom-Commit und das Rotation-Undo.
- Ein Bild aus dem Backend-Import (Spec 012) kommt in kanonischer Reihenfolge an und kann danach auf dem Gerät umgeordnet werden.
- UI-Texte bleiben Englisch (Constitution), Doku Deutsch.
- Kein neues Dateiformat: `frames.json` bleibt v1.1, `sheet.pdi` unverändert; die Reihenfolge steckt bereits in beiden.
