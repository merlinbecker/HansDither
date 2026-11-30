# ADR-059: Sync-Code über das Systemmenü, Geräte-ID in der Statuszeile

## Status
✅ **Umgesetzt** (Spec 014) — `Source/SyncService.lua` (`isLinked`,
`getStatusText`, `openSyncCode`, `drawResultModal`), `Source/SelectionRoom.lua`
(`buildSystemMenu`, `handleSyncCode`, `drawSyncStatus`).

## Kontext
Nach dem ersten Gerätetest wusste der Nutzer nicht, unter welcher ID sein
Playdate bei hans-dither.de liegt. QR-Code und PIN (Spec 004) erschienen nur
direkt nach einem erfolgreichen Upload. Das Systemmenü des Auswahlscreens hat
die SDK-Höchstzahl von drei eigenen Einträgen bereits ausgeschöpft
(„new image“, „copy image“, „delete image“).

## Entscheidung
- Die Statuszeile zeigt bei verknüpftem Gerät (`paired` und `uid` in
  `sync/state`) `ID <UID>` vollständig, sonst `not linked yet`.
- „sync code“ ersetzt „new image“ (gleichwertig zu A auf „+ New Image“). Er
  öffnet denselben Vollbild-Screen wie nach dem Upload (gleicher QR-Cache),
  Überschrift „Sync code - PIN: NNNN“, dazu `ID: <UID>` und „Scan or open
  hans-dither.de“; nicht verknüpft: Hinweis „Not linked yet“ ohne QR/PIN.
- Weder Statuszeile noch Menü erzeugen UID oder PIN.
- Die PIN erscheint nur auf dem Display; kein Log (der Simulator-Dump „4“
  zeigt nur `pin=set|nil`).

## Begründung
Kein vierter Slot verfügbar; „new image“ war redundant. Eine nur lokal
erzeugte UID kennt das Backend nicht — sie anzuzeigen würde in die Irre
führen. Die vollständige UID lässt sich auf der Startseite eintippen.

## Konsequenzen
- Wer „new image“ gewohnt war, nutzt „+ New Image“ im Raster.
- Das Pause-Bild bleibt ohne PIN (nicht bei jedem ⊞ sichtbar).
- Backend unverändert.
