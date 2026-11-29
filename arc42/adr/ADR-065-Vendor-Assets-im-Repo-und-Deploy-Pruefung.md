# ADR-065: Browser-Bibliotheken im Repo, Asset-Prüfung in CI und Deploy

## Status
✅ **Umgesetzt** (Spec 019) — `backend/assets/vendor/cropperjs-1.6.2/`,
`.gitignore`, `backend/deploy.sh` (`ASSET_DIRS`, Vorabprüfung, MIME,
Nachprüfung), `backend/tests/run_tests.php` (Abschnitt „Assets“).
Prüfung nach dem nächsten Backend-Deployment offen.

## Kontext
`/import` lud Cropper.js nicht (404, danach „not a script MIME type“ wegen
`nosniff` und HTML-Fehlerseite). ADR-052/Spec 012 sahen Cropper.js 1.6.2 lokal
unter `backend/assets/vendor/` vor; die Dateien lagen aber nur im
Arbeitsverzeichnis. Die Root-`.gitignore`-Regel `vendor/` (Composer) traf
auch `backend/assets/vendor/`, also kamen sie nie ins Repo und damit nie in
den Deploy-Workflow (`deploy-backend.yml` checkt den Merge-Commit aus und
spiegelt `backend/` per `lftp mirror --reverse --delete`). Keine Prüfung
erkannte das.

## Entscheidung
- Cropper.js 1.6.2 wird unverändert aus dem npm-Tarball eingecheckt
  (Integrität gegen `dist.integrity` geprüft, sha256 je Datei in
  `SOURCE.txt`). Weiterhin kein CDN (CSP `'self'`, Datenschutz).
- `.gitignore`: Ausnahme `!backend/assets/vendor/`; `vendor/` bleibt für
  Composer.
- `deploy.sh`: `ASSET_DIRS="assets/css assets/js assets/vendor"`; vor dem
  Upload Abbruch, wenn eine von `public/`/`includes/` referenzierte
  `/assets/…`-Datei fehlt (schützt wegen `--delete` auch den Server-Stand);
  `.htaccess` setzt `AddType text/javascript .js`, `AddType text/css .css`;
  nach dem Upload HTTP-Prüfung der Cropper-URLs (Warnung, in Actions als
  `::warning::`).
- CI (`php-backend`): Jede `src=`/`href=`-Referenz auf `assets/` und jede
  CSS-`url()` muss als Datei im Repo liegen; jeder referenzierte
  `assets/<ordner>` steht in `ASSET_DIRS`; rsync/mirror laden `backend/`
  rekursiv ohne Exclude auf `assets`/`vendor`; der Deploy-Workflow checkt
  vollständig aus und ruft `deploy.sh` auf.

## Alternativen
- CDN (jsDelivr/cdnjs): verworfen, CSP und Datenschutz.
- npm-Build im Deploy: verworfen, Constitution IV (Einfachheit, Backend
  ohne Build-Schritt), zusätzliche Lieferkette.
- `.gitignore` auf `/vendor/` einschränken: möglich, aber unklar, wo Composer
  später liegt; die explizite Ausnahme ist enger.

## Konsequenzen
- Fremdcode liegt im Repo (37 KB + 4 KB); Updates nur bewusst mit neuer
  Spec, neuem Ordnernamen (`cropperjs-<version>`) und neuen Prüfsummen.
- Eine neue Seite mit fehlendem Asset fällt in der CI auf, nicht erst im
  Browser.
