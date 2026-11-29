# Research: Spec 016 ci-pdx-build

## R1 Lizenz
- Entscheidung: SDK je Lauf auf dem flüchtigen Runner installieren und nutzen ist zulässig (Lizenz 1.0 Abschnitt 1). Weitergabe in jeder Form (Commit, Artefakt, Release, öffentlich lesbarer Cache) ist ausgeschlossen (Abschnitt 2, 3).
- Quelle: https://play.date/dev/sdk-license (Stand 2022-02-25, abgerufen 2026-11-29).
- Verworfen: Cache, Mirror, SDK im Repo.

## R2 Download-URL
- Entscheidung: versionierte URL `https://download.panic.com/playdate_sdk/Linux/PlaydateSDK-3.1.2.tar.gz` + SHA-256 `7e3d912611e82f79007afd2a3a9e68a19c8bfc7025b5f761805f21368470d793`.
- Begründung: `PlaydateSDK-latest.tar.gz` (auf https://play.date/dev/ verlinkt) leitet per 302 auf die versionierte Datei; Pinning macht Builds reproduzierbar und erlaubt eine Prüfsumme. Update = zwei Werte ändern.

## R3 pdc unter Linux
- `bin/pdc` (x86_64), Abhängigkeiten laut `ldd`: libpng16, libz, libstdc++, libm, libgcc_s, libc. `setup.sh` nur für Desktop-Integration des Simulators (sudo), für pdc nicht nötig. Lokaler Testbau mit 3.1.2 erfolgreich (`main.pdz`, `pdxinfo` mit buildNumber 44).

## R4 Marketplace-Action
- `pd-rs/get-playdate-sdk` 0.5.0 = `38c4f4c035ff34e9af069933ed99d4e8e8202b6b`, letzter Push 2025-09-13, nicht archiviert. Cached per Default (`cache: "true"`), installiert per Default gcc-arm-none-eabi.
- Entscheidung: nicht genutzt; eigener Schritt ist kürzer, ohne Fremdcode mit Token-Zugriff, ohne Cache.

## R5 actions/cache
- GitHub-Doku: PR-Läufe können Caches der Basis lesen, „Anyone with read access can create a pull request … and access the contents of a cache.“ (https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching). Öffentliches Repo → Weitergabe → nicht zulässig.

## R6 Artefakt-Format
- `actions/upload-artifact` v7 kann mit `archive: false` eine Einzeldatei ohne Zusatz-ZIP hochladen; der Artefaktname ist dann der Dateiname. Sideload akzeptiert „zipped .pdx“ (https://help.play.date/games/sideloading/).

## R7 Fork-PRs
- Build-Job nur, wenn `github.event.pull_request.head.repo.full_name == github.repository` oder kein PR. Fork-Beiträge werden nach dem Merge im Push-Lauf gebaut.
