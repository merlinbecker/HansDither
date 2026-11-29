# Data Model: Spec 012

## Gerät

### `sync/state.json` (erweitert, Spec 004 data-model.md)

```lua
{
  uid = "pd-…", pin = "1234", paired = true, crankUsed = true,
  pendingUpload = { imageId = "…", attemptedAt = 123 } | nil,
  -- NEU (Spec 012): Sync-Record je lokaler Bild-ID
  images = {
    ["hero"] = { hash = "3f2a…(40 hex)", lastEdited = 849000000 },
  },
}
```

- Geschrieben nach jedem erfolgreichen Upload (Hash aus der Upload-Antwort, `lastEdited` aus dem lokalen Index) und Download (Hash aus der Liste, `lastEdited` des frisch geschriebenen Index-Eintrags).
- Fehlt `hash` in einer alten Server-Antwort, wird kein Record geschrieben (konservativ: Bild gilt als „nicht synchronisiert“ → Download legt eine Kopie an).

### Ungesicherte Änderungen

```
hasUnsyncedChanges(id) = localEntry(id) ~= nil and
                         (record(id) == nil or record(id).lastEdited ~= localEntry(id).lastEdited)
```

### Download-Kandidat

| Feld | Herkunft |
|---|---|
| `remote` | Eintrag aus `GET /sync/images` |
| `baseId` | `sanitizeName(remote.client_image_id or remote.name)` |
| `status` | `"new"` (kein lokales Bild `baseId`) oder `"updated"` (lokal vorhanden, `remote.hash ~= record.hash`) |
| `targetId`, `targetName`, `asCopy` | `resolveTarget`: kein lokales Bild → `baseId`; lokal ohne ungesicherte Änderungen → `baseId` (ersetzen); sonst Kopie `<name>-copy[-n]` |

Nicht angeboten: lokal vorhanden **und** `remote.hash == record.hash`.

### Geschriebene Dateien (Download)

| Datei | Schreibweg |
|---|---|
| `saves/<targetId>/sheet` | `playdate.file.open(…, kFileWrite)` + `write(bytes)` (Rohbytes vom Server, keine Endung — Spec 004 R22) |
| `saves/<targetId>/frames.json` | `playdate.datastore.write(framesTable, "saves/<targetId>/frames")`, `name` = `targetName` |
| `saves/<targetId>/preview` | `playdate.datastore.writeImage(ImageStoreCodec.createPreviewFromFrame(...))` |
| `saves/index.json` | `ImageStoreCodec.updateIndexAfterSave(targetId, targetName, frameCount, preview)` — zuletzt (C-06) |

## Server

### Tabelle `images` — unverändert (keine Migration)

`client_image_id` = Projekt-ID (Gerät: `image_id` beim Upload; Import: sanitisierter Name mit Suffix `-2…` bei Kollision).

### Abgeleitete Felder (on-the-fly)

| Feld | Berechnung |
|---|---|
| `name` | `frames.json.name`, sonst `client_image_id`, sonst Kurz-ID |
| `hash` | `sha1(pdi_bytes . "\n" . json_bytes)` |
| `last_edited` | `strtotime(uploaded_at)` (Unix-Sekunden, nur Anzeige/Sortierung) |
| `frame_count` | `count(frames)` |

### Import-Projekt

- `sheet.pdi`: Breite `min(tileCount, 25) × 16`, Höhe `ceil(tileCount / 25) × 16`, Tile *n* bei Zelle `((n−1) mod 25, ⌊(n−1)/25⌋)`, ohne Alpha, zlib-komprimiert.
- `frames.json` (v1.1):

```json
{ "version": "1.1", "name": "<id>", "gridWidth": 25, "gridHeight": 15, "tileCount": N,
  "frames": [ { "frameIndex": 0, "duration": 100,
    "layers": [ { "layerIndex": 0, "name": "Layer 1", "positions": [375 × 1..N], "visible": true } ] } ] }
```

- Tile-Reihenfolge: 1 = weiß, 2 = schwarz, danach in Lese-Reihenfolge (Zeile für Zeile, links → rechts) des ersten Vorkommens. Keine weitere Bedeutung der Reihenfolge (Spec 013 darf umordnen).
