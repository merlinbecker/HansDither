# Implementation Plan: Sync beschleunigen

**Branch**: `017-sync-beschleunigen` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/017-sync-beschleunigen/spec.md`

## Summary

Phase A (US1 + US3, wird gebaut): `SyncService` merkt sich das Session-Token 25 min im Speicher (`acquireToken`), meldet sich nur ohne gültiges Token oder nach 401 an und wiederholt dann genau einmal (`withSession`; T022 bleibt). `httpAndWait` nutzt eine Verbindung je Job mit `setKeepAlive(true)` und reicht sie an einen direkt folgenden Job weiter; schließt der Server sie oder scheitert ein wiederverwendeter Request ohne Antwort, wird neu aufgebaut und einmal wiederholt. Beim Betreten des Auswahlscreens wärmt `SyncService:prewarmWifi()` bei verknüpftem Gerät das WLAN vor (`playdate.network.setEnabled(true, cb)` im nächsten `tick()`). Jede Anfrage schreibt eine `SYNC-HTTP`-Zeile, jeder Job eine `SYNC-TIMING`-Zeile; PIN, Token und volle UID erscheinen in keinem Log (`maskUid`). Chunks über `table.concat`.

Phase B (US2, nur vorbereitet): Contract-Entwurf `GET /sync/bundle/{id}` und ETag an `GET /sync/images`. Kein Code, kein Backend, Bau nur bei Gerätezahlen > 1 s (siehe spec.md US2).

## Technical Context

**Language/Version**: Lua (Playdate SDK; CI: Lua 5.4)

**Primary Dependencies**: Playdate SDK `playdate.network.http` (`new`, `setKeepAlive`, `get`, `post`, `close`, Callbacks, `getProgress`), `playdate.network.setEnabled`, `getCurrentTimeMilliseconds`, `getSecondsSinceEpoch`

**Storage**: unverändert (`sync/state`). Token, Verbindung, Messwerte nur im Speicher.

**Testing**: `tests/headless_tests.lua` (strikte SDK-Mocks; Mock-Verbindung bekommt `setKeepAlive`/`getProgress`, `playdate.network` bekommt `setEnabled`) in der CI; lokal kein Lua/PHP auf dem Bau-Server. `pdc` über Workflow „Playdate build“ (Spec 016).

**Target Platform**: Playdate (Gerät + Simulator); Backend unverändert.

**Project Type**: Embedded-App (Playdate) + bestehendes Web-Backend

**Performance Goals**: Download mit gültigem Token: 2 Requests / 1 Verbindung (vorher 3/3); Upload + Abgleich: 2 / 1 (vorher 4/4). Pro Frame weiterhin nur ein `coroutine.resume` während des Wartens.

**Constraints**: höchstens 4 gleichzeitige Verbindungen (SDK); es ist immer höchstens eine offen. Keine Geheimnisse in Logs. ASCII in Logs.

**Scale/Scope**: ein Modul (`SyncService.lua`), ein Aufruf in `SelectionRoom:entered()`, Tests, Doku.

## Constitution Check

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | ✅ Nur dokumentierte SDK-APIs (`setKeepAlive`, `setEnabled`, `getProgress`), belegt in research.md R2/R4 aus `inside_playdate/Inside Playdate.md`. Fehlt eine API zur Laufzeit, Rückfall statt Absturz. |
| II. Native Formate & PDI | ✅ Kein Format, kein neues Feld in `sync/state`. |
| III. arc42 | ✅ Kap. 6, 8, 9 (ADR-062 Token-Cache + Verbindung je Job, ADR-063 WLAN vorwärmen + Messausgabe), 10, 11; STEUERUNG.md, README. |
| IV. Einfachheit | ✅ Kein Verbindungs-Pool, kein persistenter Token, kein Timer; zwei Schalter (`TOKEN_CACHE`, `KEEP_ALIVE`) als Notbremse. US2 bewusst zurückgestellt. |
| V. Testpflicht | ✅ Neue Headless-Tests (Token-Cache, Ablauf, 401-Retry für Upload/Liste/Download, Wiederverwendung und Neuaufbau per Mock, Rückfall ohne keep-alive, Timing-Zeilen, keine Geheimnisse im Log, WLAN-Vorwärmen). Alt-Tests laufen mit `TOKEN_CACHE = false`, `KEEP_ALIVE = false` (Verhalten von Spec 014) unverändert. `buildNumber` 45 → 46, `pdc` in der CI. |

**Post-Design-Re-Check**: ✅ keine Verletzungen.

## Architektur-Arbeitsprodukte (iSAQB-Preset)

| Checkpoint | Stand |
|---|---|
| Bausteinsicht (Kap. 5) | N/A — kein neuer Baustein, nur innerhalb von `SyncService` |
| Laufzeitsicht (Kap. 6) | Login-Kette mit Token-Cache, Verbindung je Job, Vorwärmen |
| Querschnitt (Kap. 8) | Sitzung, Logging ohne Geheimnisse, Messzeilen |
| Entscheidungen (Kap. 9) | ADR-062, ADR-063 |
| Qualität (Kap. 10) | Effizienz-Szenario (Requests/Verbindungen je Vorgang) |
| Risiken (Kap. 11) | neue Einträge R-49 … R-52 |
| Deployment (Kap. 7) | N/A — kein Backend-Deploy (US1); US2 Open (Projektinhaber, Auslöser: SYNC-TIMING > 1 s) |
| Sicherheit | Token nur RAM, UID-gebunden, nie Log; UID maskiert; Test |

## Phasen

- **Phase A (bauen)**: US1 + US3 nach tasks.md.
- **Phase B (nur vorbereitet)**: US2 — `contracts/sync-bundle.md`; Tasks als „zurückgestellt“ markiert.

## Project Structure

### Documentation (this feature)

```text
specs/017-sync-beschleunigen/
├── plan.md
├── research.md            # SDK-Belege keep-alive / setEnabled, Token-Lebensdauer
├── data-model.md
├── quickstart.md          # Konsolenzeilen holen, Gerätetest-Checkliste
├── contracts/
│   ├── sync-timing.md     # Format SYNC-HTTP / SYNC-TIMING, Maskierung
│   └── sync-bundle.md     # US2-Entwurf (nicht gebaut)
├── checklists/requirements.md
└── tasks.md
```

### Source Code (repository root)

```text
Source/
├── SyncService.lua     # Token-Cache, withSession, Job-Verbindung + keep-alive,
│                       # SYNC-HTTP/SYNC-TIMING, maskUid, prewarmWifi, table.concat
├── SelectionRoom.lua   # entered(): SyncService:prewarmWifi()
└── pdxinfo             # buildNumber 46
tests/headless_tests.lua
docs/arc42/…, docs/arc42/adr/ADR-062…, ADR-063…, STEUERUNG.md, README.md
```

**Structure Decision**: bestehende Struktur, keine neuen Module.

## Complexity Tracking

Keine Verletzungen.
