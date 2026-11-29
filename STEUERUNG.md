# Hans Dither – Räume & Steuerung

Referenz für jeden Room der App: was er tut, was man dort machen kann, die
komplette Tastenbelegung (inkl. der tastenlosen **Schüttelgeste**) und die
Einträge im Playdate-Systemmenü („Kontextmenü", erreichbar über die
⊞-Menütaste).

Stand: `Source/pdxinfo` buildNumber 47 · bis Spec 018 (Server-Projekte wieder sichtbar, Sync-Fehler als Hinweis, Debug-Ansicht) enthalten.

---

## Navigationskarte

```
TitleRoom ──A──▶ SelectionRoom ──A auf Bild──▶ EditorRoom  (Tile View)
                       ▲                            │  ▲
                       │ „save + exit"              │  │ B halten + Kurbel vor / zurück
                       └────────────────────────────┘  │
                                                       ▼
                                                  ZoomRoom  (Zoom View)
                                                       │  ▲
                                     B halten + Kurbel  │  │ B halten + Kurbel zurück
                                     vor                ▼  │
                                                  PixelRoom  (Pixel View)

EditorRoom ──B halten + Kurbel zurück──▶ FrameManagementView ──B halten + Kurbel zurück──▶ TilemapView
     ▲                                        │      ▲                                           │
     └────────── B halten + Kurbel vor ───────┘      └──────────── B halten + Kurbel vor ─────────┘
```

Frame-Verwaltung und Tilemap-Ansicht reagieren auf die Kurbel-Geste erst,
nachdem B seit dem Betreten **einmal losgelassen** wurde – der Nachlauf der
Eintrittsgeste schiebt einen also nicht gleich zwei Ansichten weiter.

- **TitleRoom** ist eine Einbahnstraße – nur vorwärts.
- **SelectionRoom** ist die Basis-Ebene: B führt dort *nicht* zurück.
- Aus dem Editor geht es nur über **„save + exit"** zurück zur Auswahl.
- Innerhalb der Zoomkette (Tile → Zoom → Pixel) navigiert **B halten + Kurbel**
  in beide Richtungen.

---

## Durchgehende Konzepte

### Systemmenü = „Kontextmenü"
Die Playdate-⊞-Taste öffnet das Systemmenü. Jeder Room registriert beim
Betreten **seine eigenen** bis zu drei freien Slots (bzw. räumt sie leer).
Die Slots sind unten je Room aufgeführt.

### Pause-Bild
Wird die ⊞-Taste in Tile-/Zoom-/Pixel-View gedrückt, zeigt die rechte
Menühälfte automatisch ein generiertes Übersichtsbild: Anzahl referenzierter
Kacheln, Frame-Anzahl und die ersten bis zu 30 Kacheln **mit ihrer Nummer**
darunter (Spec 013). Das gilt auch in Frame-Verwaltung und Tilemap-Ansicht.

### Tile-Nummern
Jede Kachel hat eine Nummer: 1 = Weiß, 2 = Schwarz (fest), danach alle im
Bild verwendeten Kacheln in ihrer Reihenfolge. Es ist genau die Nummer, die
die Kachel nach dem Speichern in der Datei hat. Tilemap-Ansicht, Pause-Bild,
Tile-Picker („Tile N") und Pipette („Tile N picked") zeigen dieselbe Nummer.
Neue Kacheln kommen ans Ende; eine Kachel, die nirgends mehr vorkommt,
verschwindet, und die Nummern dahinter rücken auf. Wird eine Kachel, die nur
an einer Stelle vorkommt, im Zoom bearbeitet, behält sie ihre Nummer.

### „Dirty-Flag"-Rendering
Alle Räume zeichnen nur nach einer Zustandsänderung neu; der letzte
Framebuffer bleibt sonst stehen.

### Beschleunigungssensor
Läuft nur in Tile-, Zoom- und Pixel-View (Start beim Betreten, Stopp beim
Rücksprung zur Auswahl). In Title-/Selection-Screen und FrameManagementView
ist er aus (Batterie). Er wird ausschließlich für die Schüttelgeste
(nächster Abschnitt) ausgewertet.

---

## Die Schüttelgeste – Undo für riskante Operationen

Die einzige Eingabe der App, die **keine Taste** benutzt. Sie nimmt eine der
letzten bis zu **3 riskanten Operationen** zurück.

### Ausführen
Das Playdate **einmal kurz und deutlich nach links und wieder nach rechts
kippen** (Bewegung entlang der Längsachse, wie ein „Nein"-Schütteln). Es
zählt nur die *Sequenz* links→rechts – bloßes Rütteln oder eine einseitige
Bewegung löst nichts aus. Zwischen zwei Erkennungen liegt eine kurze
Abklingzeit (~1,2 s). Die genaue Bewegungsstärke wird noch auf echter
Hardware feinjustiert.

### Wo sie wirkt

| Room | Schüttelgeste |
|---|---|
| **Tile View** (EditorRoom) | aktiv |
| **Zoom View** (ZoomRoom) | aktiv – bei „(A) Ja" wird committet und in den Tile View gewechselt |
| **Pixel View** (PixelRoom) | aktiv – bei „(A) Ja" wird committet und in den Tile View gewechselt |
| **FrameManagementView** | **inaktiv** (B ist durch die Halte-Eintrittsgeste belegt); ein hier gelöschter Frame ist trotzdem rücknehmbar, sobald man zurück im Tile View ist |
| **TilemapView** | **inaktiv** (wie Frame-Verwaltung); eine Tile-Umordnung ist im Tile View rücknehmbar |
| Title- / SelectionRoom | inaktiv |

Während eines Lade- oder Speichervorgangs im Editor ist die Geste ebenfalls
gesperrt.

### Was passiert beim Schütteln

- **Gibt es eine rücknehmbare Operation** → modaler Dialog „Undo
  &lt;Operation&gt;?".
- **Gibt es keine** → nur eine kurze Statuszeile („Nothing to undo" bzw.
  „cannot undo – frame limit", wenn ein Frame-Undo an der 12-Frame-Grenze
  scheitert), **kein Dialog**.

### Der Dialog

| Eingabe | Wirkung |
|---|---|
| **A** | Ja – Operation rückgängig machen, Dialog schließen |
| **B** | Nein – Dialog schließen, nichts ändern |
| D-Pad / Kurbel / A-Strich | wirkungslos – der Dialog schluckt alle übrigen Eingaben, es passiert keine Editier-Aktion und kein Raumwechsel |
| erneutes Schütteln | wirkungslos |

### Rücknehmbare Operationen (der 3er-Verlauf)

| Operation | ausgelöst in / durch |
|---|---|
| **Clear Screen** | Tile View, Systemmenü „clear screen" |
| **Frame löschen** | FrameManagementView, Systemmenü „delete frame" + A |
| **90°-Pixel-Rotation** | Pixel View, volle Kurbeldrehung ohne B |
| **Pixel-Verschiebung** | Zoom View, B halten + D-Pad – **eine ganze B-Halte-Geste = ein Undo-Schritt** |
| **Tile-Umordnung** | Tilemap-Ansicht – **ein Markier-Vorgang (A … A) = ein Undo-Schritt**, Dialog „Undo Tile-Umordnung?" |

Normales Malen einzelner Pixel oder Kacheln wird **nicht** erfasst. Der
Verlauf hält nur die letzten 3 dieser Operationen (die vierte verdrängt die
älteste); es sind also bis zu 3 Undos hintereinander möglich. Beim Laden
eines anderen Bildes oder beim Verlassen des Editors ist der Verlauf leer.
Kein Redo.

---

## 1. TitleRoom – Startscreen

**Zweck:** Splash-Screen. Zeigt ein festes Dithering-Bild (Verlauf von Weiß
nach Schwarz) als Hintergrund, darüber Titel-, Build- und Versionszeile, unten
„Press A".

**Was man tun kann:** nur weiter zum Auswahlscreen.

| Eingabe | Wirkung |
|---|---|
| **A** | weiter zum SelectionRoom |
| alle anderen | keine |

**Systemmenü:** keine eigenen Einträge.

---

## 2. SelectionRoom – Bild-Auswahl (Hub der App)

**Zweck:** 3×3-Kreisraster aller gespeicherten Bilder plus ein „+ New
Image"-Eintrag. Endloses vertikales Scrollen. Der selektierte Eintrag zeigt
einen doppelten Ring und einen leicht hin- und herschwenkenden
Bildausschnitt; unten links steht sein Name.

**Was man tun kann:** Bild auswählen und öffnen, neues Bild anlegen, Bild
kopieren, Bild löschen, ein Bild per Kurbel **vorwärts** zum Backend hochladen,
per Kurbel **rückwärts** Bilder vom Backend herunterladen (Spec 012), ein
Server-Projekt per **A** laden und jederzeit den **Sync-Code** (QR, ID, PIN)
aufrufen (Spec 014).

### Verknüpfung und Sync im Hintergrund (Spec 014)

- **Statuszeile unten rechts**: `ID pd-…` (die vollständige Geräte-ID, so auf
  hans-dither.de eintippbar), sobald das Gerät verknüpft ist (mindestens ein
  erfolgreicher Upload oder Download); vorher `not linked yet`. Kurze Hinweise
  (z. B. `Uploaded: …`, `Network error - try again later`) ersetzen sie für
  ein paar Sekunden.
- **Hintergrund**: Upload und Download sperren nichts — weiter navigieren, ein
  Bild öffnen und malen geht sofort. Über der Statuszeile läuft dann eine
  Zeile mit Spinner, z. B. `/ uploading hero (+1)` (`+1` = ein weiterer Vorgang
  wartet). Vorgänge laufen nacheinander und auch im Editor weiter.
- **Abgleich**: Verknüpft lädt die App die Server-Liste beim Start, beim
  Betreten des Auswahlscreens (höchstens alle 60 s) und nach jedem Upload/
  Download. Offline passiert still nichts.
- **Server-Projekte** (nur auf dem Server, nicht lokal) stehen hinter den
  eigenen Bildern, vor „+ New Image“: grau gerasterter Kreis mit Pfeil,
  Namenszeile `… (on server, A: download)`. **A** lädt sie im Hintergrund.
- **Plaketten** an lokalen Bildern (unten rechts am Kreis, plus Text in der
  Namenszeile):

| Plakette | Text | Bedeutung |
|---|---|---|
| weiß, Pfeil hoch | `(not uploaded)` | noch nie hochgeladen |
| schwarz, Pfeil hoch | `(changed)` | seit dem letzten Sync lokal gespeichert |
| weiß, Pfeil runter | `(newer on server)` | Server-Stand neuer (Kurbel rückwärts bietet ihn an) |
| keine | — | synchron bzw. nicht verknüpft |

Ein Download ersetzt nie das gerade im Editor offene Bild (dann entsteht eine
Kopie).

### Schneller Sync und Messzeilen (Spec 017)

- Das Gerät merkt sich die Anmeldung beim Server bis zu 25 Minuten (nur im
  Speicher, nach einem Neustart neu). Folgende Uploads, Downloads und Abgleiche
  sparen sich den Login; alle Anfragen eines Vorgangs laufen über eine
  Verbindung. Bedienung und Hinweise bleiben gleich.
- Ist das Gerät verknüpft, schaltet das Betreten des Auswahlscreens das WLAN
  schon im Hintergrund ein (kein Dialog, keine Wartezeit).
- **Messzeilen** in der Konsole (Simulator: *Window → Console*; Gerät per USB
  am Rechner mit offenem Simulator, die Zeilen erscheinen blau): alle Zeilen,
  die mit `SYNC-` beginnen — `SYNC-HTTP` je Anfrage, `SYNC-TIMING` je Vorgang.
  Sie enthalten weder PIN noch Anmelde-Token noch die volle ID und dürfen
  weitergeschickt werden. Format: `specs/017-sync-beschleunigen/contracts/sync-timing.md`.

### Sync-Fehler und Debug-Ansicht (Spec 018)

- Scheitert der automatische Abgleich, erscheint unten rechts kurz ein Hinweis:
  `Server list: invalid data`, `Server list: HTTP <code>`,
  `Server timeout - list not loaded` oder ein Anmeldefehler. Ohne Netz
  (offline) bleibt es still; der Fehler steht dann in der Debug-Ansicht. Beim
  nächsten Betreten des Auswahlscreens wird sofort neu versucht.
- **Debug-Ansicht öffnen**: Systemmenü **„sync code“** → im Code-Screen (bzw.
  „Not linked yet“) **A** drücken. Ein vierter Menüeintrag ist nicht möglich
  (SDK: höchstens 3, alle belegt).
- Inhalt: verknüpft ja/nein und ID als `..xxxx`, letzter Vorgang mit Uhrzeit
  und Ergebnis bzw. Fehler, Anzahl lokal / Server / nur Server, Token gemerkt
  ja/nein, keep-alive an/aus, WLAN (Vorwärmen, Status), darunter die letzten
  20 `SYNC-HTTP`/`SYNC-TIMING`-Zeilen (neueste oben). Nie PIN, Token oder die
  volle ID.

| Eingabe | Wirkung |
|---|---|
| **D-Pad hoch/runter** | eine Zeile scrollen |
| **Kurbel** | scrollen (je 30° eine Zeile), keine Sync-Geste |
| **B** | Debug-Ansicht schließen (zurück zum Auswahlscreen) |

### Steuerung

| Eingabe | Wirkung |
|---|---|
| **D-Pad hoch/runter** | Auswahl eine Rasterzeile nach oben/unten |
| **D-Pad links/rechts** | Auswahl eine Spalte nach links/rechts (kein Zeilenumbruch) |
| **A** auf einem Bild | Editor mit diesem Bild öffnen |
| **A** auf „+ New Image" | Bildschirmtastatur für den Namen öffnen |
| **A** auf grauem Server-Projekt | Download im Hintergrund (Spec 014) |
| **B** | schließt einen offenen Dialog / bricht die Namenseingabe ab; sonst wirkungslos (kein Rücksprung zum Titel) |
| **Kurbel vorwärts (im Uhrzeigersinn), kumuliert 720°** (bei selektiertem Bild) | **Upload** dieses Bildes zum Backend |
| **Kurbel rückwärts (gegen den Uhrzeigersinn), kumuliert 720°** (bei jedem Eintrag, auch „+ New Image") | **Download**: Liste der Server-Bilder, die lokal fehlen oder neuer sind |

**Anzeige beim Kurbeln** (ab ca. 15°): eine Box in der Bildschirmmitte mit
einem Ring, der sich in Drehrichtung füllt, einem Pfeil **hoch** (`UPLOAD`)
bzw. **runter** (`DOWNLOAD`) und dem Fortschritt in Prozent. Zurückdrehen
leert den Ring erst wieder, bevor die andere Richtung zählt — kleines Wackeln
löst nichts aus. Auf „+ New Image" zählt nur rückwärts (es gibt nichts
hochzuladen). Bis zur ersten Kurbelbewegung erklärt ein Hinweis unten rechts
beide Richtungen.

### Namenseingabe (SDK-Tastatur)
Das Raster bleibt sichtbar, unten läuft die Eingabezeile mit. **OK** übernimmt
den Namen (bei Kollision automatisch Suffix `-1`, `-2`, …) und öffnet direkt
den Editor. **B** bricht ab.

### Lösch-Bestätigung

| Taste | Wirkung |
|---|---|
| **A** | Bild endgültig löschen |
| **B** | abbrechen |

### Sync-Code-Screen
Vollbild mit QR-Code (`https://www.hans-dither.de/?uid=…`), `PIN`, `ID: pd-…`
und „Scan or open hans-dither.de“. Aufruf jederzeit über das Systemmenü
**„sync code“**; automatisch nur einmal, wenn ein Upload das Gerät **erstmals**
verknüpft („Uploaded! PIN: …“). Nicht verknüpft: Hinweis „Not linked yet“ ohne
QR/PIN. **B** schließt; **A** öffnet die Debug-Ansicht (Spec 018); D-Pad und
Kurbel tun dort nichts. Die PIN wird nirgends geloggt.

### Download-Liste (nach Kurbel rückwärts, Spec 012)
Vollbild-Liste „Download from www.hans-dither.de“. Markierung rechts:
`NEW` (lokal noch nicht vorhanden), `UPDATED` (auf dem Server geändert, ersetzt
das lokale Bild) oder `UPDATED -> copy` (auf dem Server geändert, lokal aber
auch — es entsteht eine Kopie `<name>-copy`, das lokale Bild bleibt
unverändert). Ist nichts Neues da, erscheint nur kurz „Everything up to date“.

| Taste | Wirkung |
|---|---|
| **D-Pad hoch/runter** | Eintrag wählen (scrollt) |
| **A** | markiertes Bild herunterladen |
| **B** | Liste schließen, nichts ändern |

Die Liste öffnet sich, sobald sie im Hintergrund geladen ist (ist man inzwischen
woanders, erscheint stattdessen `N new on server - crank back`). Nach **A**
schließt sie sofort, der Download läuft im Hintergrund; danach Hinweis
`Downloaded: <name>` (bzw. `Downloaded as copy: …`), das Raster lädt neu und
selektiert das geladene Bild. Eigene Fotos kommen über
die Web-Seite „Bild importieren“ (www.hans-dither.de, nach dem Anmelden) auf
den Server. Dort liegt ein fester 5:3-Rahmen über dem Foto: ziehen
verschiebt, Mausrad/Zwei-Finger zoomen. **Einpassen** zeigt das ganze Foto
(auch Hochformat), **Füllen** füllt den Rahmen, **Zurücksetzen** stellt die
Startansicht her. Leere Fläche neben dem Bild wird rein **weiß** oder
**schwarz** gespeichert (Auswahl „Füllfarbe“, Standard Weiß; Spec 020).

### Systemmenü

| Eintrag | Wirkung |
|---|---|
| **sync code** | Sync-Code-Screen (QR, ID, PIN) bzw. „Not linked yet“ (Spec 014; ersetzt „new image“ – neues Bild über „+ New Image“) |
| **copy image** | dupliziert das selektierte Bild, selektiert die Kopie |
| **delete image** | öffnet die Lösch-Bestätigung für das selektierte Bild |

`copy`/`delete` wirken nur, wenn ein lokales Bild (kein „+ New Image“, kein graues Server-Projekt) selektiert ist.

---

## 3. EditorRoom – „Tile View" (Haupteditor)

**Zweck:** 25×15-Raster aus 16×16-Kacheln auf den vollen 400×240 Pixeln. Die
Hauptarbeitsfläche: Kacheln setzen/löschen, Ebenen und Animationsframes
wechseln, in die Zoomstufen einsteigen.

**Datenmodell:** Jeder Frame hat **fest 3 Ebenen**. Editiert wird immer nur die
**aktive Ebene** (Indikator in der Bauchbinde). Der „Nicht-Tinte"-Zustand ist
Weiß auf Ebene 1 und transparent auf den Ebenen 2–3.

**Was man tun kann:** malen/radieren, aktive Kachel per Pipette oder
Tile-Picker wählen, Ebene wechseln, Frame wechseln/anlegen, Zoomstufe öffnen,
Frame-Verwaltung öffnen, aktive Ebene leeren (Clear Screen), Gitter ein-/
ausblenden, speichern & verlassen, riskante Operation per Schütteln
zurücknehmen.

### Steuerung

| Eingabe | Wirkung |
|---|---|
| **D-Pad** (kurz / gehalten) | Cursor eine Kachel weiter; Halten wiederholt |
| **A** | Strich beginnen: die Cursor-Zelle toggelt zwischen *aktiver Kachel* und Weiß (Radierer). Ohne gewählte aktive Kachel: toggelt zwischen Weiß und Schwarz |
| **A gehalten + D-Pad** | malt denselben Strichwert in die überstrichenen Zellen weiter |
| **B (kurzer Tipp)** | Pipette: Kachel unter dem Cursor wird aktive Kachel; auf Weiß = Abwahl. Kurz „Tile N picked" |
| **B halten + hoch / runter** | aktive Ebene +1 / −1 (Umlauf 1→2→3→1) |
| **B halten + links / rechts** | Frame zurück / vor. **Rechts am letzten Frame** legt einen neuen Frame an (tiefe Kopie, max. 12) |
| **B halten + Kurbel vorwärts** | Zoom hinein → Zoom View |
| **B halten + Kurbel rückwärts** | Frame-Verwaltung öffnen |
| **Kurbel ohne B** | Tile-Picker-Overlay: je ca. 30° Netto-Drehung eine referenzierte Kachel weiter (Umlauf); blendet 1,5 s nach der letzten Drehung aus. Landet die Auswahl auf Weiß = Abwahl |
| **Schütteln (links-rechts)** | öffnet den Undo-Dialog für die letzte riskante Operation (Clear Screen / Frame löschen / Rotation / Pixel-Verschiebung); gibt es keine, erscheint nur eine kurze Meldung. Details: Abschnitt „Die Schüttelgeste" |

Während eines Lade-/Speichervorgangs sind alle Editier-Eingaben gesperrt –
auch die Schüttelgeste.

### Systemmenü

| Eintrag | Wirkung |
|---|---|
| **save + exit** | Bild speichern, zurück zur Auswahl |
| **clear screen** | leert die **aktive Ebene** des aktuellen Frames (trotz Namen nicht den ganzen Frame). Per Schütteln rücknehmbar |
| **show grid** | Häkchen: Kachel-Gitterlinien ein-/ausblenden |

---

## 4. ZoomRoom – „Zoom View" (mittlere Zoomstufe)

**Zweck:** 3×3-Kachel-Ausschnitt um die Editor-Cursorkachel, als 24×24-Zellen-
Malraster (jede Zelle = 2 native Pixel, dargestellt als vier
5×5-Subpixel-Quadranten). Für gröbere Pixelarbeit als der Pixel View, aber
feiner als der Tile View.

**Was man tun kann:** 2-Pixel-Zellen setzen/löschen, den Pixelinhalt einer
Kachel um 1 nativen Pixel in die Nachbarkachel schieben, tiefer in den Pixel
View zoomen, zurück in den Tile View committen, riskante Operation per
Schütteln zurücknehmen.

### Steuerung

| Eingabe | Wirkung |
|---|---|
| **D-Pad** (kurz / gehalten) | Zoom-Cursor eine Zelle weiter; Halten wiederholt |
| **A** | Strich beginnen: Zelle unter dem Cursor invertieren |
| **A gehalten + D-Pad** | malt denselben Strichwert weiter |
| **B halten + D-Pad** | **Pixel-Verschiebung**: der Inhalt der Cursor-Zelle wandert 1 nativen Pixel in Richtung der Pfeiltaste in die Nachbarkachel und bleibt dort (2-Kachel-Streifen, kein Wrap). Wiederholtes Drücken schiebt Spalte für Spalte weiter |
| **B loslassen** | schließt die laufende Verschiebe-Geste ab (= **ein** Undo-Schritt für die ganze Geste) |
| **B halten + Kurbel vorwärts** | Zoom hinein → Pixel View |
| **B halten + Kurbel rückwärts** | offene Zell-Edits committen, zurück in den Tile View |
| **Schütteln (links-rechts)** | Undo-Dialog; „(A) Ja" committet die offenen Edits und wechselt in den Tile View. Details: Abschnitt „Die Schüttelgeste" |

### Systemmenü
Keine eigenen Einträge – das Menü ist im Zoom View leer.

---

## 5. PixelRoom – „Pixel View" (innerste Zoomstufe)

**Zweck:** genau **eine** Kachel mit echten 16×16 Pixeln in einem großen
Malraster. Die feinste Bearbeitungsstufe, plus 90°-Rotation der Kachel.

**Was man tun kann:** einzelne Pixel setzen/radieren/transparent schalten, die
Kachel per Kurbel um 90° drehen, den ganzen Kachelinhalt invertieren, die
Bearbeitung optional auf *alle* Verwendungen dieser Kachel wirken lassen,
zurück in den Zoom View committen, Rotation per Schütteln zurücknehmen.

**3-Zustands-Malen:** Auf **Ebene 1** toggelt ein A-Strich Tinte ↔ Weiß. Auf
**Ebene 2–3** durchläuft er den Zyklus Tinte → Weiß → transparent → Tinte
(A auf Tinte radiert dort also direkt nach transparent).

### Steuerung

| Eingabe | Wirkung |
|---|---|
| **D-Pad** (kurz / gehalten) | Pixel-Cursor eine Zelle weiter; Halten wiederholt |
| **A** | Strich beginnen: Zustand der Cursor-Zelle einen Schritt weiterschalten (siehe 3-Zustands-Malen) |
| **A gehalten + D-Pad** | malt denselben Strichwert weiter |
| **B** | malt **nicht**. Einzelner B-Tipp: folgenlos |
| **B halten + Kurbel rückwärts** | offene Edits committen, Zoom heraus → Zoom View |
| **Kurbel ohne B** | Rotation: eine volle 360°-Drehung dreht die Kachel um 90° (Drehrichtung = Kurbelrichtung); Teildrehungen wirken nicht. Per Schütteln rücknehmbar |
| **Schütteln (links-rechts)** | Undo-Dialog (nimmt u. a. die Rotation zurück); „(A) Ja" committet und wechselt in den Tile View. Details: Abschnitt „Die Schüttelgeste" |

### Systemmenü

| Eintrag | Wirkung |
|---|---|
| **All Similar** | Häkchen: ist es gesetzt, wirken die Änderungen dieser Kachel **in-place auf alle Verwendungen** derselben Kachel über alle Frames hinweg (statt wie sonst eine neue, deduplizierte Kachel zu erzeugen) |
| **Invert** | vertauscht für die ganze Kachel der aktiven Ebene Tinte ↔ „Nicht-Tinte" (Weiß auf Ebene 1, transparent auf Ebene 2–3) |

---

## 6. FrameManagementView – Frame-Verwaltung

**Zweck:** Raster **aller** Animationsframes als Vorschaubilder. Frames neu
anordnen, löschen und duplizieren. **Keine** Ebenen-Verwaltung – Ebenen
sind eine feste 3er-Struktur pro Frame.

**Erreichbar aus:** Tile View, **B halten + Kurbel rückwärts**; aus der
Tilemap-Ansicht mit **B halten + Kurbel vorwärts**.

### Steuerung

| Eingabe | Wirkung |
|---|---|
| **D-Pad** | Raster-Cursor bewegen (hebt eine Markierung auf) |
| **A** | Frame unter dem Cursor markieren / Markierung aufheben (löscht nie) |
| **D-Pad** bei markiertem Frame | Frame verschieben (links/rechts = ±1, hoch/runter = eine Rasterzeile; an den Enden geklemmt) |
| **B halten + Kurbel vorwärts** | zurück in den Tile View (erst nach einem B-Loslassen seit dem Betreten) |
| **B halten + Kurbel rückwärts** | weiter in die **Tilemap-Ansicht** (erst nach einem B-Loslassen seit dem Betreten) |

Ein hier gelöschter Frame ist per **Schütteln im Tile View** wieder
herstellbar.

### Systemmenü
- **delete frame** – Cursor-Frame löschen, mit A/B-Bestätigung (nicht beim letzten Frame)
- **duplicate frame** – Kopie direkt dahinter (nicht bei 12 Frames)

---

## 7. TilemapView – Tilemap-Ansicht (Spec 013)

**Zweck:** alle Kacheln des Bildes als **nummeriertes Raster** sehen und ihre
Reihenfolge (= ihre Nummern) festlegen. Das Bild selbst ändert sich beim
Umordnen nicht: alle Frames und Ebenen werden automatisch umnummeriert.

**Erreichbar aus:** Frame-Verwaltung, **B halten + Kurbel rückwärts**.

**Anzeige:** 8 Kacheln pro Zeile, doppelt vergrößert, Nummer darunter;
Kopfzeile mit der Anzahl. Bei vielen Kacheln scrollt das Raster mit dem Cursor.

### Steuerung

| Eingabe | ohne Markierung | mit Markierung |
|---|---|---|
| **D-Pad links / rechts** | Cursor ±1 in der Zeile | Kachel eine Position früher / später |
| **D-Pad hoch / runter** | Cursor eine Zeile | Kachel 8 Positionen früher / später (an den Enden gestoppt) |
| **Kurbel ohne B** (je 30°) | Cursor ±1 | Kachel ±1 |
| **A** | Kachel markieren (bei 1 und 2: Hinweis „Tile 1 + 2 are fixed") | Markierung aufheben |
| **B halten + Kurbel vorwärts** | zurück in die Frame-Verwaltung (erst nach einem B-Loslassen seit dem Betreten) | dito, die Markierung endet |

Verschieben heißt **Einfügen**: die übersprungenen Kacheln rücken um eine
Position nach. Kachel 1 (Weiß) und 2 (Schwarz) bleiben fest; nichts lässt sich
vor Position 3 schieben. Die neue Reihenfolge bleibt beim Speichern erhalten.
Rückgängig: im Tile View schütteln („Undo Tile-Umordnung?").

### Systemmenü
Keine eigenen Einträge (die Einträge der Frame-Verwaltung sind hier aus).

---

## Kurzreferenz: „Wie komme ich …"

| Ziel | Weg |
|---|---|
| … vom Start in die Auswahl | **A** im TitleRoom |
| … von der Auswahl in den Editor | **A** auf einem Bild |
| … zurück aus dem Editor | Systemmenü **„save + exit"** |
| … in den Zoom View | Tile View: **B halten + Kurbel vorwärts** |
| … in den Pixel View | Zoom View: **B halten + Kurbel vorwärts** |
| … aus dem Pixel View heraus | **B halten + Kurbel rückwärts** |
| … aus dem Zoom View in den Tile View | **B halten + Kurbel rückwärts** |
| … in die Frame-Verwaltung | Tile View: **B halten + Kurbel rückwärts** |
| … in die Tilemap-Ansicht | Frame-Verwaltung: **B halten + Kurbel rückwärts** |
| … Kacheln umnummerieren | Tilemap-Ansicht: **A**, dann **D-Pad/Kurbel**, wieder **A** |
| … einen neuen Frame anlegen | Tile View: **B halten + rechts** am letzten Frame |
| … die Ebene wechseln | Tile View: **B halten + hoch/runter** |
| … eine Kachel als Pinsel wählen | Tile View: **B kurz** (Pipette) oder **Kurbel ohne B** (Picker) |
| … eine riskante Aktion zurücknehmen | **Schütteln** (links-rechts), dann **A** |
| … ein Bild ins Web hochladen | Auswahl: Bild selektieren, **Kurbel vorwärts 720°** |
| … Bilder aus dem Web holen | Auswahl: **Kurbel rückwärts 720°**, Bild wählen, **A** |

---

## Build aus der CI laden

Für einen Gerätetest muss niemand mehr lokal bauen. Jeder Push und jeder Pull
Request baut die App auf GitHub (Workflow **Playdate build**, Spec 016).

1. Auf GitHub unter **Actions** (im PR unter **Checks**) den Lauf öffnen und das
   Artefakt `HansDither-<commit>.pdx.zip` laden (Login nötig, 30 Tage verfügbar).
   Per CLI: `gh run download <run-id> -R merlinbecker/HansDither`
2. Das ZIP unverändert auf <https://play.date/account/sideload/> hochladen und am
   Playdate die Game Library aktualisieren. Ohne Internet am Gerät: ZIP
   entpacken, Playdate in den Data-Disk-Modus, `Hans Dither.pdx` nach `Games/`.
3. Welcher Build läuft, zeigt die Build-Zeile im TitleRoom (`buildNumber` aus
   `Source/pdxinfo`).
4. Tags `v*` hängen dasselbe ZIP an das GitHub Release des Tags.
