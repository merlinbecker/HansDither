# Implementation Plan: Geräte-ID, Sync-Code und Sync im Hintergrund

**Branch**: `014-sync-code-anzeige` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/014-sync-code-anzeige/spec.md`

## Summary

Der Auswahlscreen zeigt bei verknüpftem Gerät dauerhaft `ID <UID>` in der Statuszeile; der neue Systemmenü-Eintrag „sync code“ (ersetzt „new image“) öffnet den bestehenden QR-/PIN-Screen aus Spec 004 jederzeit (oder einen Hinweis „Not linked yet“). Zusätzlich werden alle Sync-Vorgänge zu **Hintergrund-Jobs**: `SyncService` bekommt eine kleine Job-Queue über dem bestehenden `RoomOperation`-Coroutine-Antrieb, ein stilles Overlay statt `loadingBar`, und `main.lua` treibt die Jobs auch außerhalb des Auswahlscreens an. Ein gedrosselter **Abgleich** lädt bei Verknüpfung die Server-Liste (Start, Betreten, nach jedem Sync); daraus entstehen ausgegraute Server-Einträge im Raster (A = Download) und Sync-Plaketten an lokalen Bildern. Die PIN wird nirgends geloggt (Dev-Dump bereinigt). Kein Backend-Umbau.

## Technical Context

**Language/Version**: Lua (Playdate SDK; CI: Lua 5.4)

**Primary Dependencies**: Playdate SDK CoreLibs (`graphics` inkl. `generateQRCode`, `setDitherPattern`, `ui.gridview`, `network.http`, `datastore`, `getSystemMenu`)

**Storage**: unverändert — `sync/state` (uid, pin, paired, crankUsed, pendingUpload, images{id→{hash,lastEdited}}). Server-Liste nur im Speicher.

**Testing**: `tests/headless_tests.lua` (strikte SDK-Mocks, gemocktes HTTP) in der CI; lokal auf dem Bau-Server nur Syntax-Prüfung (kein Lua-Interpreter verfügbar). `pdc`-Gate beim Nutzer.

**Target Platform**: Playdate (Gerät + Simulator); Backend unverändert.

**Project Type**: Embedded-App (Playdate) + bestehendes Web-Backend

**Performance Goals**: kein Frame mit mehr Arbeit als bisher während des Netzwerk-Wartens (ein `coroutine.resume`); Neuaufbau des Rasters nur bei geänderter `stateVersion`.

**Constraints**: max. 3 Systemmenü-Einträge; 400×240 1-Bit; ASCII-UI-Texte; PIN nie in Logs.

**Scale/Scope**: Upload-Limit 12 Bilder je UID (Spec 007) → Server-Liste klein.

## Constitution Check

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | ✅ QR über `gfx.generateQRCode` (bestehend), Ausgrauen über `gfx.setDitherPattern`, Menü über `getSystemMenu():addMenuItem`, Netzwerk über `playdate.network.http` mit Callbacks. Keine eigenen Widgets. |
| II. Native Formate & PDI | ✅ Kein neues Format, kein neues Feld in `sync/state`; Download-Pfad (Staging + regulärer Lader) unverändert. |
| III. arc42 | ✅ Kap. 5, 6, 8, 9 (ADR-059, ADR-060), 10, 11, 12; STEUERUNG.md, README. |
| IV. Einfachheit | ✅ Queue = Liste + ein laufender Job; kein Token-Cache, kein Timer, kein persistenter Server-Cache. „new image“ entfällt statt Menü-Untermenü. |
| V. Testpflicht | ✅ Headless-Tests für Statuszeile, Menü, Code-Screen, PIN-nie-im-Log, Hintergrund/Queue, Abgleich/Drossel, Server-Einträge, Plaketten, Editor-Schutz. `buildNumber` 44 → 45. `pdc` beim Nutzer (offen). |

**Post-Design-Re-Check**: ✅ keine Verletzungen.

## Project Structure

### Documentation (this feature)

```text
specs/014-sync-code-anzeige/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md          # inkl. Gerätetest-Checkliste
├── contracts/
│   └── sync-ui.md         # Statuszeile, Menü, Code-Screen, Jobs, Abgleich, Raster
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
Source/
├── SyncService.lua     # Job-Queue + stilles Overlay, isLinked/getStatusText, openSyncCode,
│                       # Code-Screen-Layout, refreshRemote, getRemoteOnlyProjects,
│                       # localSyncStatus, downloadRemoteProject, Hinweise statt Ergebnis-Screens,
│                       # Dev-Dump ohne PIN
├── SelectionRoom.lua   # Menü "sync code", Statuszeile + Fortschrittszeile, Server-Einträge,
│                       # Plaketten, Neuaufbau mit Selektion, isBusy sperrt nicht mehr
├── main.lua            # SyncService:tick() außerhalb des Auswahlscreens; Hooks isSelectionActive/isImageOpen
└── pdxinfo             # buildNumber 45
tests/headless_tests.lua
docs/arc42/…, docs/arc42/adr/ADR-059…, ADR-060…, STEUERUNG.md, README.md
```

**Structure Decision**: bestehende Struktur; keine neuen Module (die Queue ist klein genug für `SyncService`).

## Complexity Tracking

Keine Verletzungen.
