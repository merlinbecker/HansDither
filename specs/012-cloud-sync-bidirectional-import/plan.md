# Implementation Plan: Cloud-Sync in beide Richtungen und Bild-Import im Backend

**Branch**: `feature/0.4` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/012-cloud-sync-bidirectional-import/spec.md`

## Summary

(1) Gerät: Die Kurbel im Auswahlscreen wird vorzeichenbehaftet ausgewertet — vorwärts 720° = Upload (bestehend), rückwärts 720° = Download (neu) — mit einer gut lesbaren Gesten-Anzeige (Ring, Pfeil, Beschriftung). Der Download lädt die Server-Liste, bietet nur neue/geänderte Projekte an (Hash-Vergleich mit einem lokalen Sync-Record), holt `sheet` (PDI) + `frames.json`, prüft sie mit dem regulären Lader, erzeugt die Vorschau und trägt das Bild in den Index ein; bei ungesicherten lokalen Änderungen entsteht eine Kopie. (2) Backend: drei Maschinen-Endpunkte unter `/sync/`, Hash in der Upload-Antwort, v1.1-Unterstützung in Validierung/Rendering, eine Import-Seite mit Cropper.js und Browser-Dithering, serverseitiges Zerlegen/Dedup und ein PDI-Encoder. (3) `Tools/Importer` (Pulp, 8×8) wird durch die Import-Seite abgelöst.

## Technical Context

**Language/Version**: Lua (Playdate SDK, Standard-Lua-Syntax für Headless-Tests unter Lua 5.4); PHP 8.1–8.3 (all-inkl: PHP 8.x, ohne Framework); Browser-JavaScript (ES2017, ohne Build-Schritt).

**Primary Dependencies**: Playdate SDK (`network.http`, `file`, `datastore`, `graphics`), PHP-Erweiterungen GD, zlib, fileinfo (alle bereits Voraussetzung bzw. Standard), **Cropper.js 1.6.2 (MIT, lokal vendored)** als einzige neue Fremdabhängigkeit.

**Storage**: Gerät: `saves/<id>/{sheet, frames.json, preview}`, `saves/index.json`, `sync/state.json` (+ `images`-Map). Server: MySQL-Tabelle `images` (unverändert, **keine Migration**), Dateien `uploads/<uid>/<id>.{pdi,json}`.

**Testing**: `lua tests/headless_tests.lua` (strikte SDK-Mocks; neu: HTTP-GET-Mock, Datei-Schreib-Mock, vollständiger JSON-Decoder im Mock), `php backend/tests/run_tests.php` (neu, ohne DB: Encoder, Slicer, Composer, Validierung, Import, Sync-API mit Fakes), `node backend/tests/dither_test.js` (Dithering-Kern), alles in der CI (`.github/workflows/ci.yml`). `pdc`-Build und Gerätetest: lokal beim Nutzer (quickstart.md).

**Target Platform**: Playdate (Gerät/Simulator), all-inkl Shared Hosting, aktuelle Desktop-/Mobile-Browser.

**Constraints**: Download max. 12 Projekte (Spec 007); PDI ≤ 300 KB; Import 400×240 PNG ≤ 300 KB; UI-Texte ASCII; CSP `script-src 'self'`.

## Constitution Check

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | PASS — Netzwerk (`network.http`), Dateien (`file`), PDI lesen (`datastore.readImage`), Vorschau (`ImageStoreCodec.createPreviewFromFrame`, tilemap), Zeichnen (`drawArc`, `fillTriangle`, `crankIndicator`). Eigencode nur für Multipart (bestehend), JSON-Liste-Klassifikation und Konfliktregel (keine SDK-Entsprechung). Dokumentiert in arc42 Kap. 4/9. |
| II. Native Formate & PDI | PASS — Download/Import erzeugen exakt `sheet.pdi` + `frames.json` (v1.1), 16×16-Tiles, FNV-1a-Dedup, Tile 1 weiß / 2 schwarz. Der Pulp-Importer verschwindet. |
| III. arc42 | PASS — Kap. 3–12 + ADR-050…055 im selben Branch. |
| IV. Einfachheit | PASS — keine DB-Migration, Hash on-the-fly, eine neue Lib, Wiederverwendung von RoomOperation/loadingBar/Anmeldekette/Row-Lock. Bewusst weggelassen: Löschen vom Gerät, Mehrfachauswahl, Server-Dithering. |
| V. Testpflicht | PASS mit offenem Punkt — Headless-Tests in der CI; `buildNumber` 42 → 43; **pdc-Build kann auf dem Bau-Server nicht laufen** (kein SDK) → als offener Punkt ausgewiesen, Nutzer baut lokal. |

## Project Structure

### Documentation (this feature)

```text
specs/012-cloud-sync-bidirectional-import/
├── spec.md, plan.md, research.md, data-model.md, quickstart.md, tasks.md
├── contracts/
│   ├── sync-api.md          # /sync/* + Upload-Hash
│   ├── import-api.md        # /import (GET/POST)
│   └── device-gesture-ui.md # Kurbel-Geste, Liste, Ergebnis-Screen
└── checklists/requirements.md
```

### Source Code

```text
Source/
├── SelectionRoom.lua      # vorzeichenbehafteter Akkumulator, Gesten-Anzeige, Input an SyncService
├── SyncService.lua        # Download-Kette, Liste, Konfliktregel, Sync-Record, GET-Header
└── pdxinfo                # buildNumber 43
backend/
├── includes/
│   ├── pdi_encoder.php    # NEU: PDI schreiben (komprimiert, Stride %4)
│   ├── pdi_parser.php     # + Alpha-Zeilen
│   ├── tile_slicer.php    # NEU: 400×240 → eindeutige 16×16-Tiles, Sheet, frames.json v1.1
│   ├── frame_composer.php # NEU: Ebenen-Komposition (v1.0/v1.1) für PNG/GIF
│   ├── image_import.php   # NEU: PNG-Validierung + 1-Bit-Dekodierung + Projektbau
│   ├── sync_api.php       # NEU: reine Logik der /sync-Endpunkte (Fakes in Tests)
│   ├── upload_handler.php # persistProject() gemeinsam für Upload + Import, Hash
│   ├── renderer.php       # nutzt FrameComposer
│   └── validation.php     # frames.json v1.1
├── public/
│   ├── sync.php           # NEU: Front-Controller /sync/*
│   ├── import.php         # NEU: /import Seite + POST
│   ├── index.php          # Link „Bild importieren“, Name in der Liste
│   └── upload.php         # Hash in der Antwort
├── assets/js/dither.js    # NEU: Dithering-Kern (Browser + node-Test)
├── assets/js/import.js    # NEU: Seite (Cropper, Vorschau, Senden)
├── assets/vendor/cropperjs-1.6.2/  # NEU: cropper.min.js/.css + LICENSE
├── tests/run_tests.php    # NEU
├── tests/dither_test.js   # NEU
└── deploy.sh              # Rewrite-Regeln /sync, /import
tests/headless_tests.lua   # neue Sektionen Spec 012
Tools/Importer/            # entfernt bis auf README (Verweis)
```

**Structure Decision**: Bestehende Struktur, nur additive Module. Reine Logik (Encoder, Slicer, Composer, Import, Sync-API) ist von DB/HTTP getrennt, damit sie ohne Datenbank testbar ist.

## Phasen

- **Phase A — Backend-Kern** (FR-015, FR-018, FR-019): PdiEncoder, PdiParser-Alpha, TileSlicer, FrameComposer, Validierung v1.1, PHP-Testrunner in CI.
- **Phase B — Backend-Endpunkte** (FR-012–FR-014, FR-016–FR-017, FR-022): `persistProject`, `/sync/*`, Upload-Hash, `/import` (Server), Routen in deploy.sh.
- **Phase C — Web-Import** (FR-020, FR-021): Cropper.js vendored, dither.js + node-Test, import.js/Seite; Tools/Importer abgelöst.
- **Phase D — Gerät** (FR-001–FR-011): Gesten-Logik, Anzeige, Download-Kette, Konfliktregel, Sync-Record, Tests.
- **Phase E — Doku**: arc42, ADRs, STEUERUNG.md, README, TESTING.md, quickstart.md (Gerätetest-Checkliste).

## Risiken

- **Gerät liest Server-PDI nicht** (Encoder-Detail): abgefedert durch exaktes Nachbilden der writeImage-Ausgabe, Round-Trip-Tests und den Lader als Validierung vor dem Index-Eintrag (Fehler → sauberer Abbruch). Gerätetest-Schritt Q3 prüft genau das.
- **Speicher/Laufzeit beim Download**: max. ~300 KB je Datei, `read()` in Callback-Häppchen; ein Projekt pro Vorgang.
- **Kein pdc in der CI**: Syntaxfehler, die nur `pdc` findet, fängt Lua 5.4 weitgehend ab (Standard-Lua-Syntax, Constitution V).

## Complexity Tracking

Keine Verstöße. Einzige neue Fremdabhängigkeit (Cropper.js) ist in research.md R6 begründet.
