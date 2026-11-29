# Quickstart: Cropper.js auf /import prüfen (Spec 019)

## 1. Einspielen

Deployt wird über den Workflow `.github/workflows/deploy-backend.yml`, nicht lokal:

1. PR `019-import-cropper-vendor` nach `main` mergen.
2. In GitHub → Actions den Lauf **„Backend deployment“** öffnen und im Environment **production** freigeben („Review deployments“ → Approve).
3. Im Log des Schritts „Backend deployen“ prüfen:
   - kein `❌ FEHLER: Asset fehlt: …` (sonst bricht der Lauf vor dem Upload ab),
   - `✅ assets/vendor/cropperjs-1.6.2/cropper.min.js ausgeliefert (200 text/javascript…)` und dasselbe für `cropper.min.css` (`text/css`). Bei Abweichung steht eine Warnung (gelbes Annotation-Symbol) am Lauf.

Lokal geht weiterhin `cd backend && ./deploy.sh` (mit eigener `.deploy.env`).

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
