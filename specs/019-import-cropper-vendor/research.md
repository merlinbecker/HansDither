# Research: Cropper.js auf /import ausliefern (Spec 019)

## R1 Ursache

- **Decision**: Fehlende Dateien im Repo wegen `.gitignore`-Regel `vendor/` (Z. 27, Composer-Muster). `git check-ignore -v backend/assets/vendor/cropperjs-1.6.2/cropper.min.js` → `.gitignore:27:vendor/`.
- **Rationale**: Spec 012 hat die Dateien lokal abgelegt (T026 abgehakt), `git status` zeigte sie nie. deploy.sh lädt `backend/` vollständig hoch; im Klon des Nutzers fehlt der Ordner, also kommt er nie an (und `--delete` würde eine Kopie auf dem Server entfernen).
- **Alternatives considered**: Fehler in deploy.sh-Excludes (geprüft: `*.md`, `.git*`, `uploads/` u. a. treffen `assets/vendor` nicht), Rewrite-Regel fängt `/assets` ab (geprüft: keine Regel für `assets/`).

## R2 Bezug und Prüfung Cropper.js 1.6.2

- Quelle: `https://registry.npmjs.org/cropperjs/-/cropperjs-1.6.2.tgz`, in ein leeres Scratch-Verzeichnis entpackt (`tar --no-same-owner`), keine Skripte ausgeführt.
- `dist.integrity` aus `https://registry.npmjs.org/cropperjs/1.6.2`:
  `sha512-nhymn9GdnV3CqiEHJVai54TULFAE3VshJTXSqSJKa8yXAKyBKDWdhHarnlIPrshJ0WMFTGuFvG02YjLXfPiuOA==`
- Berechnet über den Tarball (`openssl dgst -sha512 -binary | base64`): identisch.
- `dist.shasum` (sha1): `d1a5d627d880581cca41b7901f06923500e4201b`, identisch.
- Übernommen (unverändert), sha256:

| Datei | Quelle im Tarball | sha256 |
|---|---|---|
| `cropper.min.js` | `package/dist/cropper.min.js` | `6290a3fa581b17ccf4692cf3ec617a74ae65de88d9140c72d492ae9b47707efb` |
| `cropper.min.css` | `package/dist/cropper.min.css` | `23679f552ce73499f817de22b5dcdd9e1e5a1e50cd9d77e34bbd31bf65a85186` |
| `LICENSE` | `package/LICENSE` | `eb917650781dcf06a60b97cba9b05bf583931ec2d311d8a5548a8dca90a57e0f` |

- Kein CDN: CSP `script-src 'self'`, keine Drittanbieter-Requests (Datenschutz), siehe Spec 012 R6.

## R3 MIME-Typen und CSP

- Statische Dateien unter `assets/` liefert Apache direkt; MIME aus `mime.types` des Hosts. Zur Absicherung setzt die `.htaccess` jetzt `AddType text/javascript .js` (RFC 9239) und `AddType text/css .css`.
- CSP (aus `includes/config.php`, nur an PHP-Antworten): `default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:`. `/assets/vendor/…` ist same-origin → erlaubt. Cropper nutzt `url(data:…)` für das Raster-Hintergrundbild; `img-src … data:` erlaubt das.
- Die Meldung „not a script MIME type“ entsteht, weil `ErrorDocument 404 /index.php` HTML liefert und `nosniff` aktiv ist; mit vorhandener Datei entfällt sie.

## R4 deploy.sh

- **Decision**: `ASSET_DIRS="assets/css assets/js assets/vendor"` als einzige Liste; `mkdir -p … $ASSET_DIRS …`. Vorabprüfung extrahiert `src="/assets/…"`/`href="/assets/…"` aus `public/` und `includes/` und bricht bei fehlender Datei ab. Nach dem Upload: `curl -sI` auf die beiden Cropper-URLs, Warnung bei Status ≠ 200 oder falschem `Content-Type`.
- **Rationale**: Der Upload selbst ist bereits rekursiv (`rsync ./`, `mirror . .`); fehlend war nur der Inhalt. Die Vorabprüfung verhindert, dass ein unvollständiger Klon per `--delete` den Server-Stand beschädigt.

## R5 Test

- **Decision**: Abschnitt in `backend/tests/run_tests.php` (CI-Job `php-backend`, PHP 8.1/8.3). Keine neue Abhängigkeit.
- Gegenprobe: Commit nur mit dem Test auf dem Stand von main → CI rot; mit Fix → grün (Lauf-IDs in tasks.md).

## R6 Weitere fehlende Assets

- Referenzen: `/assets/css/style.css` (index.php, import.php), `/assets/js/dither.js`, `/assets/js/import.js`, Cropper (import.php). Nur Cropper fehlte. `assets/js/app.js` ist ungenutzt; `style.css` hat kein `url()`.
