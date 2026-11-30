# ADR-061: `pdc`-Build in der CI, SDK je Lauf von Panic, kein Cache

## Status
✅ **Umgesetzt** (Spec 016) — `.github/workflows/pdx-build.yml`.

## Kontext
Der Nutzer will Geräte-Builds nicht mehr lokal bauen. Bisher lief `pdc` nicht
in der CI (ADR-055, T-B5), weil das SDK als „nicht frei installierbar“ galt.
Prüfung am 2026-11-29:

- Lizenz (https://play.date/dev/sdk-license, Version 1.0): Abschnitt 1 erlaubt
  „Install and use the SDK … for the sole purpose of developing programs“ für
  Playdate. Abschnitt 2 verbietet „Distribute or transfer the SDK to others“,
  Abschnitt 3 erlaubt das Verteilen eigener Programme, solange das SDK nicht
  mitverteilt wird. Automatisierter Download ist nicht geregelt.
- Panic verlinkt auf https://play.date/dev/ die stabile URL
  `https://download.panic.com/playdate_sdk/Linux/PlaydateSDK-latest.tar.gz`
  (302 auf `PlaydateSDK-<version>.tar.gz`).
- Das Linux-SDK enthält `bin/pdc` (x86_64; libpng16, zlib, libstdc++).
- Actions-Cache: „Anyone with read access can create a pull request on a
  repository and access the contents of a cache.“
  (https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching).
  Das Repo ist öffentlich.
- `pd-rs/get-playdate-sdk` (0.5.0 = `38c4f4c035ff34e9af069933ed99d4e8e8202b6b`)
  cached per Default und installiert gcc-arm-none-eabi.

## Entscheidung
- SDK je Lauf direkt von download.panic.com, gepinnt auf 3.1.2 mit SHA-256,
  entpackt nur nach `$RUNNER_TEMP`. Kein Cache, kein Mirror, kein Commit.
- Eigener Download-Schritt statt Marketplace-Action.
- Job `build`: `pdc Source "Hans Dither.pdx"`, ZIP `HansDither-<sha7>.pdx.zip`,
  Upload mit `actions/upload-artifact` (`archive: false`, 30 Tage).
- Job `verify`: lädt das Artefakt und prüft, dass nur `Hans Dither.pdx/`
  (ohne SDK-Dateien) enthalten ist.
- Job `release`: nur bei Tags `v*`, einziger Job mit `contents: write`, hängt
  das ZIP an das Release (`--clobber`). Der Workflow legt keine Tags an.
- Globale Rechte `contents: read`, Actions per Commit-SHA gepinnt,
  `persist-credentials: false`, keine Secrets, Fork-PRs bauen nicht.

## Konsequenzen
- T-B5 erledigt; Gate 2 der Constitution läuft je Push automatisch. Die
  `buildNumber`-Erhöhung bleibt Teil der Code-Änderung.
- Pro Lauf ca. 34 MB Download von Panic.
- SDK-Update: `SDK_VERSION` und `SDK_SHA256` gemeinsam ändern und die Lizenz
  erneut lesen (R-016a).
- Ändert Panic die Lizenz so, dass CI-Nutzung ausgeschlossen ist, wird der
  Workflow abgeschaltet und der Build wieder lokal gemacht.
