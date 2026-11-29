# Contract: Geräte-Sync-API (`/sync/*`) und Upload-Hash

**Feature**: 012 | **Date**: 2026-11-29 | Ergänzt `specs/004-backend-sync/contracts/sync-protocol.md` und `specs/009-…/contracts/backend-api-amendment.md`.

Alle Endpunkte: Anmeldung ausschließlich über Header `X-Session-Token: <token>` (aus `POST /login`, Spec 004 Schritt A). Die UID ergibt sich aus der Session. Antworten auf Fehler: JSON `{"error": "…"}`.

## S-01 `GET /sync/images`

**200** `application/json`

```json
{ "status": "success",
  "images": [
    { "id": "8c1e…-uuid", "client_image_id": "hero", "name": "hero",
      "frame_count": 3, "hash": "3f2a…40hex", "last_edited": 1764400000 }
  ] }
```

- Sortierung: `last_edited` absteigend. `client_image_id` kann `null` sein (Alt-Uploads ohne `image_id`).
- **401** ohne/mit ungültigem Token. **405** bei anderer Methode.

## S-02 `GET /sync/sheet/{id}` · S-03 `GET /sync/frames/{id}`

- `{id}` = Server-UUID (`^[a-f0-9-]{36}$`, sonst **400**).
- **200**: S-02 `application/octet-stream` (rohes `sheet.pdi`, wie gespeichert), S-03 `application/json` (rohes `frames.json`). `Content-Length` gesetzt (das Gerät verlässt sich auf das Request-Complete-Callback).
- **401** Token fehlt/ungültig, **404** Projekt gehört nicht zur UID oder Datei fehlt.

## S-04 Upload-Antwort (E-04, additiv)

`POST /upload` liefert bei **201** zusätzlich `"hash": "<sha1>"` des gespeicherten Stands (gleiche Formel wie S-01). Ältere Clients ignorieren das Feld.

## Geräte-Ablauf (Download)

1. Login (+ Auto-Pair/Self-Heal) — identisch zu Spec 004.
2. `GET /sync/images` → Klassifikation (data-model.md).
3. Nutzer wählt → `GET /sync/sheet/{id}`, `GET /sync/frames/{id}`. Bei **401** genau ein Re-Login und Wiederholung.
4. Prüfen: Sheet beginnt mit `Playdate IMG`; JSON dekodiert zu einer Tabelle mit `frames`.
5. Schreiben, mit `ImageStoreCodec.newLoadOperation` validieren, Vorschau, Index, Sync-Record.

| Ergebnis | Anzeige (ASCII) |
|---|---|
| keine Kandidaten | `Everything up to date` |
| Netzwerk | `Network error - try again later` |
| 429 / Pairing | wie Upload (Spec 004) |
| ungültige Daten | `Download failed: invalid data` |
| Erfolg | Ergebnis-Screen `Downloaded: <name>` (+ `saved as copy`) |
