# ADR-060: Sync-Jobs im Hintergrund, Abgleich mit dem Server, Server-Projekte im Raster

## Status
✅ **Umgesetzt** (Spec 014) — `Source/SyncService.lua` (Job-Queue,
`refreshRemote`, `getRemoteOnlyProjects`, `localSyncStatus`,
`downloadRemoteProject`), `Source/SelectionRoom.lua`, `Source/main.lua`.

## Kontext
Befund (Spec 014): Die HTTP-Aufrufe waren schon nicht blockierend
(`playdate.network.http` mit Callbacks, Coroutine yieldet pro Frame). Die
Bedienung blockierten (a) das Vollbild-Overlay `loadingBar`, (b)
`isBusy()` als Modal im Auswahlscreen, (c) `tick()` nur im Auswahlscreen
(Vorgang fror im Editor ein), (d) modale Ergebnis-Screens. Der Nutzer wünscht
Sync im Hintergrund, einen Abgleich lokal/Server und sichtbare Server-Projekte.

## Entscheidung
- **Jobs**: `SyncService` reiht Vorgänge (Upload, Liste, Download, Abgleich)
  in eine FIFO-Queue; genau einer läuft über `RoomOperation` mit stillem
  Overlay. Duplikat-Schutz über Kennungen (`upload:<id>`, `download:<id>`,
  `list`). `main.lua` tickt außerhalb des Auswahlscreens. Fortschritt als
  Zeile mit ASCII-Spinner, Ergebnisse/Fehler als Hinweis (Anzeigedauer ab
  erstem Anzeigen). Vollbild nach Upload nur beim ersten Verknüpfen.
- **Abgleich**: Nur verknüpft. `GET /sync/images` beim ersten Betreten des
  Auswahlscreens (= Start), bei jedem weiteren Betreten frühestens nach 60 s,
  und nach jedem erfolgreichen Sync. Liste nur im Speicher; Netzwerkfehler
  still.
- **Raster**: Server-Projekte ohne lokales Gegenstück erscheinen ausgegraut
  mit Pfeil vor „+ New Image“; A lädt im Hintergrund. Lokale Bilder tragen
  Plaketten (nicht hochgeladen / geändert / Server neuer) aus Sync-Record,
  `lastEdited` und Server-Hash.
- **Nebenläufigkeit**: Upload liest die Dateien beim Start; ein Download
  ersetzt nie das im Editor offene Bild (dann Kopie, Hook `isImageOpen`).

## Begründung
Minimaler Umbau auf dem bestehenden Coroutine-Antrieb, keine parallelen
Verbindungen (keine Threads, kleine Requests), kein Timer (Akku, Serverlast),
kein neues Feld in `sync/state` (Constitution II/IV).

## Konsequenzen
- Jeder Job meldet sich neu an (kein Token-Cache) — R-43.
- Kurze synchrone Datei-Schritte (Lesen vor Upload, Prüfladen/Schreiben
  nach Download) bleiben in einem Frame — R-44.
- Lokal gelöschte, aber hochgeladene Bilder erscheinen wieder als
  Server-Projekt (Löschen auf dem Server weiter offen, T-B3).
- Spec-004/012-Tests erwarten Hinweise statt Ergebnis-Screens.
