# Quickstart: Cropper.js auf /import prüfen (Spec 019)

## 1. Einspielen

```bash
git pull            # Stand mit backend/assets/vendor/cropperjs-1.6.2/
cd backend && ./deploy.sh
```

deploy.sh bricht vor dem Upload ab, wenn eine referenzierte Asset-Datei lokal fehlt („Asset fehlt: …“). Nach dem Upload meldet es für beide Cropper-Dateien `HTTP 200` und den `Content-Type`.

## 2. Prüfen per curl

```bash
BASE=https://www.hans-dither.de
curl -sI "$BASE/assets/vendor/cropperjs-1.6.2/cropper.min.js"  | grep -iE '^HTTP|^content-type'
curl -sI "$BASE/assets/vendor/cropperjs-1.6.2/cropper.min.css" | grep -iE '^HTTP|^content-type'
```

Erwartet: `HTTP/… 200` und `content-type: text/javascript` (bzw. `application/javascript`) für `.js`, `text/css` für `.css`.

Optional Integrität:

```bash
curl -s "$BASE/assets/vendor/cropperjs-1.6.2/cropper.min.js" | sha256sum
# 6290a3fa581b17ccf4692cf3ec617a74ae65de88d9140c72d492ae9b47707efb
```

## 3. Prüfen im Browser

1. `/assets/vendor/cropperjs-1.6.2/cropper.min.js` direkt öffnen: minifizierter JavaScript-Text, beginnt mit `/*!\n * Cropper.js v1.6.2`. Keine HTML-Seite.
2. `/` → UID und PIN eingeben → Projektliste → „+ Bild importieren“ (öffnet `/import?uid=…&token=…`).
3. Entwicklerwerkzeuge → Konsole und Netzwerk: kein 404, kein „Refused to execute … MIME type“; `cropper.min.js` und `cropper.min.css` mit Status 200.
4. Foto wählen: Über dem Bild erscheint der Zuschnittrahmen im Format 5:3 mit Ziehpunkten und kariertem Hintergrund; Verschieben und Zoomen (Mausrad/Pinch) funktionieren, die 400×240-Vorschau aktualisiert sich.
