# Implementation Plan: Playdate-Build in der CI (pdx als Download)

**Branch**: `016-ci-pdx-build` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/016-ci-pdx-build/spec.md`

## Summary

Neuer Workflow `.github/workflows/pdx-build.yml`: lädt das offizielle Linux-SDK (gepinnt, SHA-256-geprüft) nach `$RUNNER_TEMP`, baut `pdc Source "Hans Dither.pdx"`, zippt den Ordner zu `HansDither-<kurz-sha>.pdx.zip` und lädt genau diese Datei mit `actions/upload-artifact` (`archive: false`) hoch. Bei Tags `v*` hängt ein zweiter Job mit `contents: write` das ZIP per `gh release` an. Kein Cache, keine Secrets, keine Änderung an `Source/` oder `ci.yml`.

## Technical Context

**Language/Version**: GitHub-Actions-YAML, Bash; Lua-Quellen werden nur gebaut

**Primary Dependencies**: Playdate SDK 3.1.2 Linux (`bin/pdc`), `actions/checkout` v7.0.1 (`3d3c42e5aac5ba805825da76410c181273ba90b1`), `actions/upload-artifact` v7.0.2 (`cf430e030ddbb5b0abf93d22962f4752f3646cd9`), `actions/download-artifact` v8.0.2 (`9000827ccba6bdab643e8b6fd33ac0654aef8333`), vorinstalliertes `gh`, `zip`

**Storage**: Actions-Artefakte (30 Tage), GitHub Releases

**Testing**: Workflow-Lauf auf dem PR; lokal: gleicher Download + pdc + Inhaltsprüfung des ZIP; YAML-Syntax-Check

**Target Platform**: `ubuntu-latest` (x86_64; pdc braucht libpng16, zlib, libstdc++ — auf dem Runner vorhanden)

**Project Type**: CI/Build-Infrastruktur

**Performance Goals**: Artefakt < 5 min nach Push (Download ~34 MB + pdc wenige Sekunden)

**Constraints**: SDK-Lizenz 1.0 Abschnitt 2/3 (keine Weitergabe), öffentliches Repo (Cache wäre lesbar), minimale Token-Rechte

**Scale/Scope**: 1 Workflow-Datei, Doku (README, STEUERUNG.md, arc42 07/09/11, ADR-061)

## Constitution Check

| Prinzip | Bewertung |
|---------|-----------|
| I. SDK-First | Erfüllt: offizieller `pdc` aus dem offiziellen SDK, kein Nachbau |
| II. Native Formate & PDI | N/A: keine Formatänderung |
| III. arc42 | Erfüllt: Kap. 7, 9 (AD-061), 11 (T-B5, neues Risiko), ADR-061 im selben Branch |
| IV. Einfachheit | Erfüllt: eigener 10-Zeilen-Download statt Fremd-Action, kein Cache, kein Build-System |
| V. Testpflicht | Keine Änderung an `Source/*.lua` → Gates nicht ausgelöst, `buildNumber` bleibt. Gate 2 (pdc) läuft künftig zusätzlich automatisch je Push; lokal mit SDK 3.1.2 verifiziert |

Ergebnis: bestanden, keine Abweichungen.

## Project Structure

### Documentation (this feature)

```text
specs/016-ci-pdx-build/
├── spec.md
├── plan.md
├── research.md
├── quickstart.md
├── contracts/artifact.md
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
.github/workflows/pdx-build.yml        # neu
README.md                              # Abschnitt "Build aus der CI laden"
STEUERUNG.md                           # Abschnitt "Build aus der CI laden"
docs/arc42/07-verteilungssicht.md           # CI baut jetzt pdx
docs/arc42/09-architekturentscheidungen.md  # AD-061
docs/arc42/11-risiken-und-technische-schulden.md  # T-B5 erledigt, R-neu SDK-Quelle
docs/arc42/adr/ADR-061-pdx-Build-in-der-CI.md     # neu
```

**Structure Decision**: Eigene Workflow-Datei statt Job in `ci.yml`, damit Rechte (Release) und Trigger (Tags) getrennt bleiben und `ci.yml` unverändert bleibt.

## Workflow-Entwurf

- Trigger: `push` (branches `**`, tags `v*`), `pull_request`, `workflow_dispatch`.
- `permissions: contents: read` global; Job `release` setzt `contents: write`.
- `concurrency: pdx-build-${{ github.ref }}`, `cancel-in-progress` außer bei Tags.
- Job `build` (`if`: kein Fork-PR): checkout (`persist-credentials: false`) → SDK-Download nach `$RUNNER_TEMP/sdk`, `sha256sum -c` → `tar xzf` → `PLAYDATE_SDK_PATH` setzen → `pdc Source "Hans Dither.pdx"` → Prüfung `main.pdz` + `pdxinfo` vorhanden → `zip -r HansDither-<sha7>.pdx.zip "Hans Dither.pdx"` → Prüfung: ZIP enthält nur Einträge unter `Hans Dither.pdx/` → upload-artifact (`archive: false`, `retention-days: 30`, `if-no-files-found: error`) → Output `zip`-Name.
- Job `verify` (`needs: build`, nur Leserechte): lädt das Artefakt mit `actions/download-artifact` v8.0.2 (`9000827ccba6bdab643e8b6fd33ac0654aef8333`) wie ein Nutzer und prüft: genau eine Datei `HansDither-<sha7>.pdx.zip`, gültiges ZIP, alle Einträge unter `Hans Dither.pdx/`, kein Eintrag aus dem SDK (`CoreLibs/`, `bin/`, `C_API/`). Sichert FR-002/FR-005 und testet den Download-Pfad, den der Release-Job nutzt.
- Job `release` (`needs: verify`, `if: startsWith(github.ref, 'refs/tags/v')`, `contents: write`): gleicher Download, dann `gh release view <tag> || gh release create <tag> --verify-tag --generate-notes`, `gh release upload <tag> <zip> --clobber`. Baut nicht neu, checkt keinen Code aus.

## Complexity Tracking

Keine Verstöße.
