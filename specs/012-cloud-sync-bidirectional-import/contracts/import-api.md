# Contract: Bild-Import (`/import`)

**Feature**: 012 | **Date**: 2026-11-29

## I-01 `GET /import?uid={uid}&token={token}`

HTML-Seite (Anmeldung wie `GET /images`: Token aus Header, Query oder Cookie, Session-UID muss `uid` entsprechen, sonst Redirect auf `/login?uid=…`). Inhalt: Dateiauswahl (`accept="image/*"`), Zuschnitt (Cropper.js, `aspectRatio: 5/3`, `viewMode: 1`), Verfahren, Helligkeit, Kontrast, 1-Bit-Vorschau (400×240, 2× pixelig skaliert), Zähler „eindeutige Tiles“, Namensfeld, „Speichern“. Lädt nur `'self'`-Skripte (`/assets/vendor/cropperjs-1.6.2/cropper.min.js`, `/assets/js/dither.js`, `/assets/js/import.js`).

## I-02 `POST /import` (`multipart/form-data`)

| Feld | Pflicht | Regel |
|---|---|---|
| `uid` | ja | muss zur Session passen |
| `token` | ja (oder Header `X-Session-Token`) | gültige Session |
| `name` | ja | wird sanitisiert: Kleinbuchstaben, `[^a-z0-9-]` → `-`, Mehrfach-`-` zusammengefasst, Rand-`-` entfernt, max. 48 Zeichen, leer → `import` |
| `image` | ja | PNG, ≤ 300 KB, exakt 400×240 |

Server-Ablauf: Auth → Datei-Prüfung (`is_uploaded_file`, Größe, Signatur `\x89PNG\r\n\x1a\n`, `finfo` = `image/png`, `getimagesize` = 400×240 **vor** dem Dekodieren) → GD-Dekodierung mit harter 1-Bit-Quantisierung → TileSlicer → PdiEncoder → `UploadHandler::persistProject` (Row-Lock, Limit 12, freie ID mit Suffix `-2…`) → Antwort. Das hochgeladene PNG wird nicht gespeichert.

| Status | Body |
|---|---|
| **201** | `{"status":"success","image_id":"<uuid>","client_image_id":"hero-2","tile_count":57,"hash":"…"}` |
| **400** | ungültige Datei / Maße / fehlende Felder |
| **401** | keine/ungültige Session |
| **403** | Upload-Limit (12) erreicht |
| **413** | Datei > 300 KB |
| **405** | andere Methode als GET/POST |

Die Import-Seite sendet per `fetch` ohne `web=1` und wertet JSON aus; bei Erfolg leitet sie auf `/images?uid=…&token=…&import=ok` weiter.
