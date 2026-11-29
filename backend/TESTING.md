# Backend-API manuell testen (ohne Playdate)

Kompletter End-to-End-Durchlauf gegen das deployte Backend mit `curl`.
Reihenfolge entspricht dem echten Sync-Workflow: Pairing → Login → Upload →
Liste → Downloads (JSON/PNG/Tilemap/GIF — PDI-Download seit Spec 009
entfernt, siehe Abschnitt 8) → Logout.

> Diese Datei wird nicht deployt (`*.md` ist im deploy.sh-Upload ausgeschlossen).

## Deployment nach einem Merge

Der Workflow `.github/workflows/deploy-backend.yml` startet nur nach einem
Merge eines Pull Requests nach `main`. Er deployt erst nach Freigabe des
GitHub-Environments `production` und prueft anschliessend, dass
`https://www.hans-dither.de/sync/images` HTTP 401 liefert.

Vor dem ersten Merge unter **Settings → Environments** das Environment
`production` erstellen und als einzigen **Required Reviewer** `merlinbecker`
eintragen. **Prevent self-review** deaktivieren, damit der eigene Merge
freigegeben werden kann, und **Allow administrators to bypass configured
protection rules** deaktivieren. Den Deployment-Branch auf `main` beschraenken.
Ohne die benoetigte Reviewer-Regel bricht der Workflow vor dem Deployment ab.
Die Freigabe ist nach jedem Merge unter **Actions** erforderlich.

Im selben Environment folgende Secrets aus der lokalen `.deploy.env` anlegen:
`SFTP_HOST`, `SFTP_USER`, `SFTP_PASS`, `DB_HOST`, `DB_USER`, `DB_PASS`,
`DB_NAME` und `REMOTE_ROOT`. Optional: `SFTP_PORT` (Standard 21) und `DB_PORT`
(Standard 3306). Keine SSH-Werte eintragen: Der Workflow verwendet FTPS.
Bei FTPS muss das Datenbankschema bzw. muessen notwendige Migrationen
vorab manuell eingespielt werden; das Skript provisioniert die Datenbank
nur beim SSH-Deployment automatisch.

Wenn das FTP-Startverzeichnis selbst der gepruefte Domain-Webroot ist, das
Environment-Secret `REMOTE_ROOT` auf `/` und die **Environment-Variable**
`ALLOW_FTPS_ROOT` auf `true` setzen. Fuer ein lokales FTPS-Deployment
stattdessen `ALLOW_FTPS_ROOT=true` in `.deploy.env` setzen. Die Freigabe
gilt nicht fuer SSH. Im FTP-Startverzeichnis werden beim Spiegeln keine
entfernten Dateien geloescht; bestehende gleichnamige Dateien werden jedoch
ueberschrieben und veraltete Dateien muessen gegebenenfalls manuell entfernt
werden. Daher vorab unbedingt sicherstellen, dass das Startverzeichnis der
richtige Webroot ist.

## 0. Setup: Variablen und Testdateien

```bash
BASE="https://www.hans-dither.de"
UID_TEST="test-device-001"
PIN="1234"
```

**Testdateien erzeugen** (echtes Playdate-PDI-Format, kein Gerät nötig).
Erzeugt `sheet.pdi` mit 3 Tiles (weiß, schwarz, Schachbrett) und eine
`frames.json` mit 2 Animationsframes:

```bash
python3 - <<'EOF'
import json, struct, zlib

# --- sheet.pdi: 48x16 px = 3 Tiles à 16x16 (Spec 001: Tile 1 = weiß, 2 = schwarz) ---
w, h, stride = 48, 16, 6
rows = []
for y in range(h):
    bits = ""
    for x in range(w):
        if x < 16:   bit = 1                        # Tile 1: weiß
        elif x < 32: bit = 0                        # Tile 2: schwarz
        else:        bit = 1 if (x + y) % 2 == 0 else 0  # Tile 3: Schachbrett
        bits += str(bit)
    rows.append(bits.ljust(stride * 8, "0"))

color = b"".join(
    bytes(int(row[i:i+8], 2) for i in range(0, stride * 8, 8)) for row in rows
)
cell = struct.pack("<8H", w, h, stride, 0, 0, 0, 0, 0) + color

# komprimierte Variante (wie playdate.datastore.writeImage sie schreibt)
pdi = (b"Playdate IMG" + struct.pack("<I", 0x80000000)
       + struct.pack("<4I", len(cell), w, h, 0) + zlib.compress(cell))
open("sheet.pdi", "wb").write(pdi)

# --- frames.json: 25x15-Grid, 2 Frames ---
f1 = [1] * 375
f1[0], f1[1] = 2, 3          # oben links: schwarz + Schachbrett
f2 = [2] * 375               # Frame 2: komplett schwarz
json.dump({"version": 1, "name": "curl-test", "gridWidth": 25, "gridHeight": 15,
           "tileCount": 3, "frames": [f1, f2]}, open("frames.json", "w"))

# --- Negativ-Fixture: kein Playdate-Format ---
open("fake.pdi", "wb").write(b"PDI\x00" + b"A" * 64)
print("OK: sheet.pdi, frames.json, fake.pdi erzeugt")
EOF
```

---

## 1. Erreichbarkeit & Sicherheit (FR-001, S-08, T048/T049)

```bash
# Startseite erreichbar (200, HTML mit UID-Formular)
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/"

# HTTP → HTTPS Redirect (301)
curl -s -o /dev/null -w "%{http_code}\n" "http://www.hans-dither.de/"

# Secrets dürfen NICHT abrufbar sein (jeweils 403 oder 404 — niemals 200!)
for p in .deploy.env deploy.sh includes/config.php includes/database.php \
         storage/php_error.log uploads/ .gitignore; do
  printf "%-28s → %s\n" "$p" "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/$p")"
done
```

**Erwartung:** `/` = 200, HTTP-Redirect = 301, alle Secret-Pfade = 403/404.

---

## 2. Pairing — neue Verknüpfung (US1, E-02)

```bash
# Happy Path: unbekannte UID + 4-stellige PIN → 201
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/pair" \
  -d "uid=$UID_TEST" -d "pin=$PIN"
```

**Erwartung:** `{"status":"success", ...}` mit HTTP 201.

**Fehlerfälle (FR-004, SC-005, T055):**

```bash
# Leere UID → 400
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/pair" -d "uid=" -d "pin=1234"

# Nicht-numerische PIN → 400
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/pair" -d "uid=other-uid" -d "pin=abcd"

# PIN zu kurz/lang → 400
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/pair" -d "uid=other-uid" -d "pin=123"
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/pair" -d "uid=other-uid" -d "pin=12345"

# UID mit Sonderzeichen/Traversal → 400
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/pair" \
  --data-urlencode "uid=../../etc/passwd" -d "pin=1234"

# Bereits verknüpfte UID erneut → 409
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/pair" -d "uid=$UID_TEST" -d "pin=9999"
```

---

## 3. Login & Session-Token (US2, E-03)

```bash
# Login → 200 mit session_token
LOGIN=$(curl -s -X POST "$BASE/login" -d "uid=$UID_TEST" -d "pin=$PIN")
echo "$LOGIN"

# Token extrahieren (ohne jq)
TOKEN=$(echo "$LOGIN" | python3 -c "import sys,json; print(json.load(sys.stdin)['session_token'])")
echo "TOKEN=$TOKEN"
```

**Rate-Limiting (FR-007) — mit einer Wegwerf-UID testen, sonst sperrst du dich aus:**

```bash
curl -s -X POST "$BASE/pair" -d "uid=ratelimit-test" -d "pin=1111" > /dev/null
for i in 1 2 3 4; do
  curl -s -o /dev/null -w "Versuch $i: HTTP %{http_code}\n" \
    -X POST "$BASE/login" -d "uid=ratelimit-test" -d "pin=0000"
done
```

**Erwartung:** Versuch 1–2 = 400, Versuch 3 = 429 (Sperre greift), Versuch 4 = 429.
Nach 5 Minuten ist die UID wieder frei.

---

## 4. Upload (US2/004, E-04, FR-013)

```bash
# Happy Path: echtes PDI + JSON → 201 mit image_id
UPLOAD=$(curl -s -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" \
  -F "uid=$UID_TEST" \
  -F "pdi=@sheet.pdi" \
  -F "json=@frames.json")
echo "$UPLOAD"
IMAGE_ID=$(echo "$UPLOAD" | python3 -c "import sys,json; print(json.load(sys.stdin)['image_id'])")
echo "IMAGE_ID=$IMAGE_ID"
```

**Fehlerfälle:**

```bash
# Ohne Token → 401
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/upload.php" \
  -F "uid=$UID_TEST" -F "pdi=@sheet.pdi" -F "json=@frames.json"

# Ungültiges PDI (falsches Magic) → 400 "Ungültige PDI-Datei"
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" -F "uid=$UID_TEST" \
  -F "pdi=@fake.pdi" -F "json=@frames.json"

# Kaputtes JSON → 400
echo '{not json' > broken.json
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" -F "uid=$UID_TEST" \
  -F "pdi=@sheet.pdi" -F "json=@broken.json"

# Datei > 300KB → 413 (Spec 007 R2: Grenze von vorher 10MB auf 300KB gesenkt)
dd if=/dev/zero bs=1k count=301 2>/dev/null | \
  { printf 'Playdate IMG'; cat; } > big.pdi
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" -F "uid=$UID_TEST" \
  -F "pdi=@big.pdi" -F "json=@frames.json"
```

Weitere Größen-/Format-/Schema-Grenzfälle (Spec 007): siehe
`specs/007-backend-upload-hardening/quickstart.md`.

**Spec 009 — Upload mit `image_id` (Projektname-Bezeichner):**

```bash
# Wie beim echten Playdate-Sync: image_id ist der sanitisierte Projektname
# (ImageStore.sanitizeName()); Dateien werden danach benannt statt nach der
# internen UUID (siehe Abschnitt 8)
curl -s -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" -F "uid=$UID_TEST" -F "image_id=meinbild" \
  -F "pdi=@sheet.pdi" -F "json=@frames.json"
```

---

## 5. Images-Liste (US3, E-05)

```bash
# JSON-Variante (wie das Playdate/Skripte sie nutzen)
curl -s -H "Accept: application/json" -H "X-Session-Token: $TOKEN" \
  "$BASE/images?uid=$UID_TEST" | python3 -m json.tool

# HTML-Variante im Browser:
echo "$BASE/images?uid=$UID_TEST&token=$TOKEN"
```

**Erwartung:** `images`-Array mit `id`, `frame_count`, `json_url`, `png_url`,
`tilemap_url`, `gif_url` (Spec 009: `pdi_url` entfällt, siehe Abschnitt 8).

```bash
# Ohne/mit falschem Token → 401
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/images?uid=$UID_TEST"
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/images?uid=$UID_TEST&token=00000000-0000-4000-8000-000000000000"
```

---

## 6. Downloads: JSON, PNG (Frame 0), GIF (E-07 … E-09)

```bash
curl -s -o out.json "$BASE/download/json/$IMAGE_ID?token=$TOKEN"
curl -s -o out.png  "$BASE/download/png/$IMAGE_ID?token=$TOKEN"
curl -s -o out.gif  "$BASE/download/gif/$IMAGE_ID?token=$TOKEN"

file out.json out.png out.gif
```

**Erwartung:**
- `out.png`: `PNG image data, 400 x 240` — zeigt Frame 0 (oben links ein
  schwarzes und ein Schachbrett-Tile, Rest weiß)
- `out.gif`: `GIF image data ... 400 x 240` — animiert: Frame 0 wie PNG,
  Frame 1 komplett schwarz, Endlos-Loop (im Browser/Vorschau öffnen)

Der rohe PDI-Download (`/download/pdi/{id}`) ist seit Spec 009 entfernt —
siehe Abschnitt 8.

```bash
# Berechtigungen: fremde/unbekannte Image-ID → 404
curl -s -o /dev/null -w "%{http_code}\n" \
  "$BASE/download/png/00000000-0000-4000-8000-000000000000?token=$TOKEN"

# Ungültiges ID-Format → 400
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/download/png/../etc/passwd?token=$TOKEN"
```

---

## 7. Logout (Session-Invalidierung)

```bash
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/logout?token=$TOKEN"   # 302 → /

# Token ist danach ungültig → 401
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/images?uid=$UID_TEST&token=$TOKEN"
```

---

## 8. Spec 009: Projektbasierte Dateibenennung, Frame-/Tilemap-PNG, PDI-Download entfällt

Erweitert Abschnitt 4/6 um die Spec-009-Szenarien (vollständige Details:
`specs/009-tile-cleanup-png-export/quickstart.md` B1-B6).

```bash
# B1: Upload mit image_id -> Dateien tragen den Projektnamen statt der UUID
UPLOAD=$(curl -s -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" -F "uid=$UID_TEST" -F "image_id=meinbild" \
  -F "pdi=@sheet.pdi" -F "json=@frames.json")
IMAGE_ID=$(echo "$UPLOAD" | python3 -c "import sys,json; print(json.load(sys.stdin)['image_id'])")
# Auf Serverseite (SSH): uploads/$UID_TEST/meinbild.pdi + .json, NICHT $IMAGE_ID.pdi

# B2: Re-Sync ueberschreibt dieselben Dateien (kein Duplikat)
curl -s -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" -F "uid=$UID_TEST" -F "image_id=meinbild" \
  -F "pdi=@sheet.pdi" -F "json=@frames.json"
curl -s -H "Accept: application/json" -H "X-Session-Token: $TOKEN" \
  "$BASE/images?uid=$UID_TEST" | python3 -m json.tool   # weiterhin genau EIN Eintrag

# B3: Frame-PNGs einzeln abrufbar (0-basiert; die Testdaten haben 2 Frames: 0 und 1)
curl -s -o frame0.png "$BASE/download/png/$IMAGE_ID?token=$TOKEN"
curl -s -o frame1.png "$BASE/download/png/$IMAGE_ID?token=$TOKEN&frame=1"
curl -s -o /dev/null -w "%{http_code}\n" \
  "$BASE/download/png/$IMAGE_ID?token=$TOKEN&frame=99"   # -> 400 "Ungültiger Frame-Index"

# B4: Tilemap-PNG in SDK-Namenskonvention (<name>-table-16-16)
curl -s -D - -o tilemap.png "$BASE/download/tilemap/$IMAGE_ID?token=$TOKEN" | grep -i content-disposition

# B5: PDI-Route entfernt -> 410, kein pdi_url mehr in /images
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/download/pdi/$IMAGE_ID?token=$TOKEN"   # -> 410
curl -s -H "Accept: application/json" -H "X-Session-Token: $TOKEN" \
  "$BASE/images?uid=$UID_TEST" | grep -c pdi_url   # -> 0

# B6: Upload OHNE image_id faellt weiterhin auf die interne UUID zurueck
curl -s -X POST "$BASE/upload.php" \
  -H "X-Session-Token: $TOKEN" -F "uid=$UID_TEST" \
  -F "pdi=@sheet.pdi" -F "json=@frames.json"   # -> 201, nicht abgelehnt
```

**Erwartung:** B1 Dateinamen tragen `meinbild`; B2 kein Duplikat; B3 beide
Frames unterscheidbar, `frame=99` -> 400; B4 `Content-Disposition` nennt
`meinbild-table-16-16.png`; B5 `410` + kein `pdi_url` mehr; B6 Upload ohne
`image_id` weiterhin erfolgreich.

---

## 9. Aufräumen (optional)

> **SSH-Hinweis (all-inkl.com):** Der Login landet im Account-**Home**, nicht im
> Webroot. Erst in den Domain-Ordner wechseln: `cd hans-dither.de` — dort liegen
> `includes/`, `uploads/`, `storage/` etc.

Test-UIDs (`test-device-001`, `ratelimit-test`) samt Uploads per SSH entfernen:

```bash
ssh <user>@<host>
cd hans-dither.de                      # ← Webroot, nicht das Home!
mysql -h localhost -u <db-user> -p <db> \
  -e "DELETE FROM users WHERE uid IN ('test-device-001','ratelimit-test')"
rm -rf uploads/test-device-001 uploads/ratelimit-test
# FK ON DELETE CASCADE räumt images + sessions automatisch mit ab
```

---

## Checkliste

## 13. Spec 020: Ausschnitt einpassen, füllen, Füllfarbe (`/import`)

Automatisch (lokal und CI):

```bash
node backend/tests/dither_test.js            # Geometrie (fitCrop, placement), Füllmaske, alle Verfahren
node backend/tests/dither_test.js --parity   # nur JSON: 6 Paritätsfälle
php backend/tests/run_tests.php              # Abschnitte „Spec 020“: eingepasstes Bild weiß/schwarz,
                                             # Parität Vorschau/Server (ruft node; in der CI Pflicht)
```

Der Server bekommt weiterhin nur die fertige 1-Bit-Vorschau (keine
Crop-Koordinaten, keine Füllfarbe); Parität heißt: Er liest bitgenau
dieselben Pixel und zählt dieselben Tiles wie `dither.js`.

Im Browser nach dem Deploy: Hochformatfoto → „Einpassen“ (ganzes Bild,
Seiten rein weiß) → weiter herauszoomen (stoppt bei halber Einpassen-Größe)
→ „Schwarz“, Regler und „invertieren“ verstellen (Fläche bleibt rein
schwarz) → „Füllen“ → „Zurücksetzen“ → speichern; Projektbild zeigt dieselben
Flächen. Details: `specs/020-import-einpassen/quickstart.md`.

| # | Test | Erwartung | OK |
|---|------|-----------|----|
| 1 | Startseite / HTTPS-Redirect | 200 / 301 | ☐ |
| 1 | Secret-Pfade | alle 403/404 | ☐ |
| 2 | Pairing happy path | 201 | ☐ |
| 2 | Pairing-Validierung (PIN/UID) | 400 / 409 | ☐ |
| 3 | Login + Token | 200 + `session_token` | ☐ |
| 3 | Rate-Limit nach 3 Fehlversuchen | 429 | ☐ |
| 4 | Upload happy path | 201 + `image_id` | ☐ |
| 4 | Upload-Validierung | 401 / 400 / 413 | ☐ |
| 5 | Images-Liste (JSON + HTML) | 200, `frame_count`+4 URLs (kein `pdi_url`) | ☐ |
| 6 | PNG 400×240 (Frame 0) | korrekt gerendert | ☐ |
| 6 | GIF animiert (2 Frames, Loop) | korrekt gerendert | ☐ |
| 7 | Logout invalidiert Token | 302, danach 401 | ☐ |
| 8 | Upload mit `image_id` → Dateien tragen Projektnamen (B1) | Dateiname `meinbild.*` | ☐ |
| 8 | Re-Sync überschreibt, kein Duplikat (B2) | genau 1 Eintrag | ☐ |
| 8 | Frame-PNGs einzeln abrufbar (B3) | Frame 0/1 unterschiedlich, `frame=99` → 400 | ☐ |
| 8 | Tilemap-PNG in SDK-Namenskonvention (B4) | Dateiname `*-table-16-16.png` | ☐ |
| 8 | PDI-Route entfernt (B5) | 410, kein `pdi_url` mehr | ☐ |
| 8 | Upload ohne `image_id` (B6) | 201, Fallback auf UUID | ☐ |

Wenn alle Haken gesetzt sind, ist das Backend bereit für die Playdate-Anbindung
(Spec 004: Upload-Flow vom Gerät).

---

## 10. Spec 012: Geräte-Sync-API (`/sync/*`)

Automatisch (ohne Datenbank, in der CI): `php backend/tests/run_tests.php`
prüft PDI-Encoder/-Parser (Round-Trip), Tile-Zerlegung/Dedup,
Ebenen-Komposition, Validierung v1.0/v1.1, Import und die `/sync`-Logik mit
Fakes; `node backend/tests/dither_test.js` den Dithering-Kern. Gegen das
deployte Backend (nach `./deploy.sh`, neue Rewrite-Regeln!):

### 10.1 Liste

```bash
curl -s -H "X-Session-Token: $TOKEN" "$BASE/sync/images" | python3 -m json.tool
```

**Erwartung:** `images[]` mit `id`, `client_image_id`, `name`, `frame_count`,
`hash` (40 Hex), `last_edited` (Unix-Zeit). Ohne Header → `401`.

### 10.2 Dateien

```bash
curl -s -H "X-Session-Token: $TOKEN" -o dl.pdi  "$BASE/sync/sheet/$IMAGE_ID"
curl -s -H "X-Session-Token: $TOKEN" -o dl.json "$BASE/sync/frames/$IMAGE_ID"
cmp dl.pdi sheet.pdi && cmp dl.json frames.json && echo "bytegleich"
curl -s -o /dev/null -w "%{http_code}\n" -H "X-Session-Token: $TOKEN" "$BASE/sync/sheet/kaputt"   # 400
curl -s -o /dev/null -w "%{http_code}\n" "$BASE/download/pdi/$IMAGE_ID?token=$TOKEN"              # weiterhin 410
```

### 10.3 Upload-Hash und Konflikt-Test für das Gerät

```bash
# Upload liefert jetzt "hash" (S-04) — gleicher Wert wie in /sync/images
curl -s -X POST "$BASE/upload.php" -H "X-Session-Token: $TOKEN" \
  -F "uid=$UID_TEST" -F "image_id=meinbild" -F "pdi=@sheet.pdi" -F "json=@frames.json"

# Geänderten Stand unter derselben image_id hochladen (für quickstart.md Q8/Q9):
python3 - <<'PY'
import json; d = json.load(open("frames.json")); d["frames"][0][5] = 2
json.dump(d, open("frames2.json", "w"))
PY
curl -s -X POST "$BASE/upload.php" -H "X-Session-Token: $TOKEN" \
  -F "uid=$UID_TEST" -F "image_id=meinbild" -F "pdi=@sheet.pdi" -F "json=@frames2.json"
```

Für den Gerätetest die UID/PIN des Geräts verwenden (Simulator-Taste `4`
schreibt beide ins Log), `image_id` = lokaler Bildname.

### 10.4 frames.json v1.1 (Gerätformat seit Spec 010)

```bash
python3 - <<'PY'
import json
pos = [1]*375; pos[0] = 3
up = [0]*375; up[1] = 2
json.dump({"version": "1.1", "name": "v11", "gridWidth": 25, "gridHeight": 15, "tileCount": 3,
           "frames": [{"frameIndex": 0, "duration": 100, "layers": [
               {"layerIndex": 0, "name": "Layer 1", "positions": pos, "visible": True},
               {"layerIndex": 1, "name": "Layer 2", "positions": up, "visible": True}]}]},
          open("frames-v11.json", "w"))
PY
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/upload.php" -H "X-Session-Token: $TOKEN" \
  -F "uid=$UID_TEST" -F "image_id=v11" -F "pdi=@sheet.pdi" -F "json=@frames-v11.json"
```

**Erwartung:** `201` (vor Spec 012: `400 frames[0] hat 3 statt 375 Werte`);
das PNG zeigt oben links Schachbrett + schwarzes Tile der Ebene 2.

---

## 11. Spec 012: Bild-Import (`/import`)

Im Browser: anmelden → „+ Bild importieren“ → Foto wählen, Ausschnitt
verschieben/zoomen, Verfahren wechseln (Vorschau reagiert sofort),
speichern → Liste zeigt das Projekt; Tilemap-PNG enthält nur eindeutige
Tiles.

Per curl (beliebiges 400×240-PNG, z. B. `out.png` aus Abschnitt 6):

```bash
curl -s -w "\nHTTP %{http_code}\n" -X POST "$BASE/import" -H "X-Session-Token: $TOKEN" \
  -F "uid=$UID_TEST" -F "name=Mein Foto" -F "image=@out.png;type=image/png"
# -> 201 {"client_image_id":"mein-foto","tile_count":…,"hash":…}; zweiter Aufruf -> "mein-foto-2"

# Fehlerfälle
curl -s -o /dev/null -w "%{http_code}\n" -X POST "$BASE/import" -H "X-Session-Token: $TOKEN" \
  -F "uid=$UID_TEST" -F "name=x" -F "image=@sheet.pdi"            # 400 kein PNG
curl -s -o /dev/null -w "%{http_code}\n" -X POST "$BASE/import" \
  -F "uid=$UID_TEST" -F "name=x" -F "image=@out.png"              # 401 ohne Token
```

**Erwartung:** Bei 12 vorhandenen Projekten → `403`; Datei > 300 KB → `413`;
falsche Maße → `400`.

## 12. Spec 019: Statische Assets (Cropper.js auf `/import`)

Nach dem Deploy (Workflow „Backend deployment“ freigegeben bzw. lokal
`./deploy.sh`):

```bash
for f in cropper.min.js cropper.min.css; do
  curl -sI "$BASE/assets/vendor/cropperjs-1.6.2/$f" | grep -iE '^HTTP|^content-type'
done
# -> 200 + text/javascript (oder application/javascript) bzw. 200 + text/css
curl -s "$BASE/assets/vendor/cropperjs-1.6.2/cropper.min.js" | sha256sum
# -> 6290a3fa581b17ccf4692cf3ec617a74ae65de88d9140c72d492ae9b47707efb
```

Im Browser `/import` öffnen (über „+ Bild importieren“): Konsole ohne 404 und
ohne „Refused to execute … MIME type“; nach Fotoauswahl erscheint der
5:3-Zuschnittrahmen. In der CI prüft `run_tests.php` (Abschnitt „Assets“),
dass jede referenzierte Datei unter `assets/` im Repo liegt und vom Deploy
erfasst wird.

| # | Test | Erwartung | OK |
|---|------|-----------|----|
| 10 | `/sync/images` mit/ohne Token | 200 mit `hash` / 401 | ☐ |
| 10 | `/sync/sheet` + `/sync/frames` | bytegleich zum Upload | ☐ |
| 10 | Upload-Antwort | enthält `hash` | ☐ |
| 10 | v1.1-Upload | 201, PNG korrekt komponiert | ☐ |
| 11 | Import im Browser | Projekt in der Liste, eindeutige Tiles | ☐ |
| 11 | Import-Fehlerfälle | 400/401/403/413 | ☐ |
| 12 | Cropper.js-Dateien | 200, JS/CSS-MIME, sha256 passt | ☐ |
| 12 | `/import` im Browser | keine Konsolenfehler, Zuschnittrahmen | ☐ |
| 13 | Einpassen / weiter herauszoomen | ganzes Bild im Rahmen, Grenze bei halber Größe | ☐ |
| 13 | Füllfarbe Weiß/Schwarz, Regler, invertieren | Fläche rein, Projekt = Vorschau | ☐ |
| 13 | Füllen / Zurücksetzen | Rahmen voll / Startansicht + Weiß | ☐ |
