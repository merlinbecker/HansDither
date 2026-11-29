# Contract: Sync-UI im Auswahlscreen (Spec 014)

## SU-01 Statuszeile

- Position wie bisher (rechtsbündig, x = 396, y = crankIndicator.y − 32), nur wenn kein Sync-Modal offen ist.
- Text: `getTransientStatusMessage()` falls vorhanden, sonst `getStatusText()` = `ID <UID>` (verknüpft) bzw. `not linked yet`.
- Läuft ein Job: zusätzlich darüber (y − 16) `getJobStatusText()` = `<|/-\> <label>[ (+N)]`. Labels: `uploading <id>`, `loading server list`, `checking server`, `downloading <name>`.

## SU-02 Systemmenü

`sync code`, `copy image`, `delete image` (genau drei). `sync code` → `SelectionRoom:handleSyncCode()` → `SyncService:openSyncCode()`; wirkungslos bei Lösch-Bestätigung, Tastatur, Download-Liste oder offenem Code-Screen.

## SU-03 Code-Screen (`SyncService:drawResultModal`)

| Art | Inhalt |
|---|---|
| `upload` / `code` | QR (`https://www.hans-dither.de/?uid=<UID>`) oben mittig (y = 12); y = 150 `Uploaded! PIN: NNNN` bzw. `Sync code - PIN: NNNN`; y = 168 `ID: <UID>`; y = 186 `Scan or open hans-dither.de`; y = 214 `(B) close` |
| `unlinked` | `*Not linked yet*`, drei Zeilen Erklärung, `(B) close`; kein QR, keine PIN |

Eingaben: B schließt; alle anderen Tasten und die Kurbel wirkungslos.

## SU-04 Jobs

| API | Verhalten |
|---|---|
| `startSync(id)` | liest Dateien sofort, reiht `upload:<id>` ein (Duplikat → Hinweis `Already uploading <id>`) |
| `startDownload()` | reiht `list` ein; nach Erfolg Picker (falls Auswahlscreen aktiv und nichts modal), sonst Hinweis `N new on server - crank back`; läuft schon `list`, wird nur der Picker gewünscht |
| `downloadSelected()` / `downloadRemoteProject(p)` | reiht `download:<remoteId>` ein; Erfolg → Hinweis `Downloaded: <name>` / `Downloaded as copy: <name>`, `consumeLibraryChange()` liefert die ID |
| `refreshRemote(force)` | nur verknüpft und `AUTO_REFRESH`; Drossel 60 s ohne force; Erfolg → `remoteList`, `stateVersion + 1`; Netzwerkfehler still |
| `tick()` | ein Resume des laufenden Jobs, startet danach den nächsten |
| `isBusy()` | Job läuft (sperrt nichts) |
| `isModal()` | Download-Liste oder Code-Screen offen |

Upload-Erfolg: Code-Screen `upload` nur wenn vorher nicht verknüpft und `isSelectionActive()`; sonst Hinweis `Uploaded: <id>`. Nach jedem erfolgreichen Upload/Download `refreshRemote(true)`.

## SU-05 Raster

- Reihenfolge: lokale Bilder, Server-Einträge (`kind = "remote"`), `+ New Image`.
- Server-Eintrag: gerasterter Kreis, Pfeil runter; Namenszeile `<name> (on server, A: download)`; A → `downloadRemoteProject`; Kurbel vorwärts, Kopieren, Löschen wirkungslos.
- Plakette + Namenszusatz: `localOnly` → ` (not uploaded)`, `changed` → ` (changed)`, `serverNewer` → ` (newer on server)`.
- Ändert sich `getStateVersion()`, baut `update()` das Raster neu und selektiert denselben Eintrag (Art + ID; ein heruntergeladener Server-Eintrag wird als Bild wiedergefunden); nicht während Dialog oder Tastatur.

## SU-06 Hooks (main.lua)

- `SyncService.isSelectionActive()` → `currentRoom == SelectionRoom`
- `SyncService.isImageOpen(id)` → Editor-Kette aktiv und `EditorRoom:getImageData().id == id` (dann Download als Kopie)
- `playdate.update`: `SyncService:tick()`, wenn `currentRoom ~= SelectionRoom` (dort tickt `SelectionRoom:update()`).
