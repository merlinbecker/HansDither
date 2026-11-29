# Research: Spec 014 — Geräte-ID, Sync-Code, Sync im Hintergrund

## R1 — Wo steht die ID, was heißt „verknüpft“?

- **Decision**: Statuszeile unten rechts zeigt `ID <UID>`, wenn `paired == true` und `uid` gesetzt; sonst `not linked yet`.
- **Rationale**: `paired` wird erst nach einem erfolgreichen Login gesetzt (Upload- oder Download-Kette). Eine nur lokal erzeugte UID kennt das Backend nicht; sie anzuzeigen würde ins Leere führen. Die volle UID ist nötig, weil die Startseite von hans-dither.de ein Eingabefeld „Playdate UID“ hat.
- **Alternatives considered**: gekürzte UID (im Web nicht nutzbar); UID schon beim ersten Start erzeugen (würde einen Zustand anlegen, ohne dass der Nutzer synchronisiert — verworfen, FR-003).

## R2 — Menü-Slot für „sync code“

- **Decision**: „sync code“ ersetzt „new image“.
- **Rationale**: Das SDK erlaubt drei eigene Einträge; „new image“ ist identisch mit A auf „+ New Image“, das immer im Raster steht. „copy image“/„delete image“ gibt es nur im Menü.
- **Alternatives considered**: Checkmark-/Options-Eintrag (unpassend); Pause-Bild mit QR (PIN wäre bei jedem ⊞ sichtbar — verworfen); Kurbel-Geste (beide Richtungen sind belegt).

## R3 — Blockiert der Sync? (Befund)

- **Decision**: Netzwerk bleibt wie es ist (callback-getrieben, Coroutine yieldet pro Frame). Behoben werden die UI-Sperren: `loadingBar` → stilles Overlay; `isBusy()` zählt nicht mehr als Modal; `main.lua` tickt Jobs außerhalb des Auswahlscreens; Ergebnis-Screens → Hinweise (außer beim ersten Verknüpfen).
- **Rationale**: Messung am Code: `httpAndWait` nutzt `setRequestCallback`/`setRequestCompleteCallback` und `coroutine.yield`, kein blockierendes `read()`. Die gefühlte Blockade kam ausschließlich aus Modals und dem nur im Auswahlscreen laufenden `tick()`.
- **Restliche synchrone Stücke**: `readFileBytes` vor dem Upload, `runLoad` (Prüfladen) und Schreiben nach dem Download. Einmalig pro Bild, kurz; Zerlegen würde den Lader (Spec 001) verkomplizieren. Akzeptiert.

## R4 — Job-Modell

- **Decision**: Eine FIFO-Queue in `SyncService`; ein Job = `{label, phase, factory, onDone, key}`; `RoomOperation` mit stillem Overlay. Duplikat-Schutz über `key` (`upload:<id>`, `download:<remoteId>`, `list`).
- **Rationale**: Playdate hat keine Threads; parallele HTTP-Verbindungen bringen bei 1–2 kleinen Requests nichts und erschweren Fehlerbehandlung. Die bestehenden Ketten (Login → Pair → Upload, Login → Liste, Sheet → Frames → Install) bleiben unverändert.
- **Alternatives considered**: parallele Jobs (komplex, Re-Pair-Konflikte); Token-Cache (würde die Login-Kette und viele Tests ändern; Logins sind günstig) — verschoben.

## R5 — Abgleich

- **Decision**: `refreshRemote(force)`; Anlässe: `SelectionRoom:entered()` (gedrosselt 60 s, erstes Betreten = Start) und nach jedem erfolgreichen Upload/Download (force). Liste nur im Speicher; Netzwerkfehler still.
- **Rationale**: Deckt die drei verlangten Anlässe ohne Hintergrund-Timer ab (Akku/Serverlast). Persistieren der Liste würde veraltete „nur auf dem Server“-Einträge offline anzeigen.
- **Alternatives considered**: periodischer Timer (verworfen); Liste in `sync/state` (verworfen, Begründung oben).

## R6 — Darstellung im Raster

- **Decision**: Server-Einträge (`kind = "remote"`) hinter den lokalen Bildern, vor „+ New Image“; Kreis mit `setDitherPattern(0.75)` gerastert, weißer Innenkreis mit Pfeil runter. Plaketten (r = 8) unten rechts am Kreis: weiß/Pfeil hoch = nur lokal, schwarz/Pfeil hoch = geändert, weiß/Pfeil runter = Server neuer; dazu Text in der Namenszeile.
- **Rationale**: „+ New Image“ bleibt letzter Eintrag (bekannte Position); Plakette + Text sind ohne Farbe lesbar.

## R7 — Editor und Download gleichzeitig

- **Decision**: Hook `SyncService.isImageOpen(id)` (gesetzt in `main.lua`); `resolveTarget` legt dann immer eine Kopie an. Upload liest die Dateien beim Start (`startSync`), nicht erst nach dem Login.
- **Rationale**: Jobs laufen jetzt auch im Editor weiter; ohne Schutz würde der Editor beim nächsten Speichern einen gerade heruntergeladenen Stand überschreiben bzw. der Upload einen halb gespeicherten lesen.

## R8 — PIN und Logs

- **Decision**: Kein Codepfad gibt die PIN aus. Der Simulator-Trigger „4“ (`devDumpState`) schrieb sie bisher ins Log → zeigt nur noch `pin=set|nil`. Ein Headless-Test fängt `print` über Code-Screen, Dev-Dump, Upload mit Re-Pair und Download ab und prüft, dass die PIN nie vorkommt.

## R9 — Backend

- **Decision**: keine Änderung, kein Deploy. `GET /sync/images` liefert alles Nötige (id, client_image_id, name, hash, last_edited); Startseite akzeptiert `?uid=` und das UID-Formular.
