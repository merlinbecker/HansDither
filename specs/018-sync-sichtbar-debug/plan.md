# Implementation Plan: Sync sichtbar machen und Debug-Ansicht

**Branch**: `018-sync-sichtbar-debug` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/018-sync-sichtbar-debug/spec.md`

## Summary

`requestOnce` in `Source/SyncService.lua` erkennt das Antwortende robust (Abschluss-Chunk, Ruhe + vollständiges JSON bei keep-alive ohne `Content-Length`, harte Grenze 20 s) und dekodiert Chunk-Rahmen im Body. `GET /sync/images` läuft ohne keep-alive; eine keep-alive-Antwort ohne `Content-Length` schaltet keep-alive für die App-Sitzung ab. `json.decode` läuft geschützt (`safeDecode`). Der automatische Abgleich wartet auf ein laufendes WLAN-Vorwärmen, setzt nach Fehlern die Drossel zurück und zeigt Parse-, Status-, Timeout- und Anmeldefehler als Hinweis. Neuer Debug-Zustand plus Ringpuffer (20 `SYNC-`-Zeilen) und eine Vollbild-Debug-Ansicht, erreichbar per A im Code-Screen. Backend: `Content-Length` an JSON-Antworten (optional, Deploy empfohlen).

## Technical Context

**Language/Version**: Lua (Playdate SDK; CI: Lua 5.4), PHP 8.1/8.3 (Backend)

**Primary Dependencies**: `playdate.network.http` (`getResponseHeaders`, Callbacks, `getProgress`), `playdate.network.getStatus`, `playdate.getTime`

**Storage**: unverändert; Debug-Zustand und Ringpuffer nur im Speicher

**Testing**: `tests/headless_tests.lua` (Mock-Verbindung bekommt `getResponseHeaders`), `backend/tests/run_tests.php`; `pdc` im Workflow „Playdate build“

**Constraints**: ASCII-only auf dem Display; nie PIN/Token/volle UID in Log oder Anzeige

**Scale/Scope**: `SyncService.lua`, `SelectionRoom.lua` (Kurbel an die Debug-Ansicht), `sync_api.php`, `index.php`, `upload.php`, Tests, Doku

## Constitution Check

| Prinzip | Bewertung |
|---|---|
| I. SDK-First | ✅ nur dokumentierte APIs (`getResponseHeaders`, `getStatus`, `getTime`); fehlt eine, Rückfall ohne Absturz |
| II. Native Formate | ✅ kein Format geändert |
| III. arc42 | ✅ ADR-064, R-50 aktualisiert, Kap. 6/8; STEUERUNG.md, README |
| IV. Einfachheit | ✅ kein eigener HTTP-Stack, nur Ende-Erkennung + Dekodierer; keine neue Abhängigkeit |
| V. Testpflicht | ✅ Regressionstest mit gemessener Antwort, Timeout-, Vorwärm-, Sichtbarkeits- und Geheimnis-Tests; buildNumber 47 |

**Post-Design-Re-Check**: ✅

## Architektur-Arbeitsprodukte (iSAQB-Preset)

| Checkpoint | Stand |
|---|---|
| Laufzeitsicht (Kap. 6) | Ende-Erkennung, Abgleich nach Vorwärmen, Debug-Ansicht |
| Querschnitt (Kap. 8) | Fehlersichtbarkeit, Debug-Ansicht ohne Geheimnisse |
| Entscheidungen (Kap. 9) | ADR-064 |
| Risiken (Kap. 11) | R-50 aktualisiert |
| Deployment (Kap. 7) | Backend-Deploy empfohlen, nicht nötig |

## Phasen

- **Phase A**: Transport (Ende-Erkennung, Dekodierer, Timeout, keep-alive-Regeln, safeDecode)
- **Phase B**: Abgleich (Vorwärmen abwarten, Drossel, sichtbare Fehler, Debug-Zustand)
- **Phase C**: Debug-Ansicht + Ringpuffer
- **Phase D**: Backend `Content-Length`
- **Phase E**: Tests, Doku, buildNumber
