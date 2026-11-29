# ADR-051: Eigene Geräte-Endpunkte `/sync/*` statt Wiederbelebung von `/download/pdi`

## Status
✅ **Umgesetzt** (Spec 012) — `backend/includes/sync_api.php`,
`backend/public/sync.php`, Rewrite-Regeln in `backend/deploy.sh`.

## Kontext
Der Download aufs Playdate braucht die Rohdateien `sheet.pdi` und
`frames.json` sowie eine Liste mit einem Änderungsmerkmal. Spec 009 hat den
PDI-Download aus der Nutzeroberfläche entfernt (`/download/pdi` → 410), weil
er für Menschen nutzlos ist; `/images` (JSON) enthält kein `pdi_url` mehr.

## Entscheidung
Drei Maschinen-Endpunkte unter eigenem Namensraum: `GET /sync/images`
(Liste mit `client_image_id`, `name`, `frame_count`, `hash`, `last_edited`),
`GET /sync/sheet/{id}`, `GET /sync/frames/{id}`; Anmeldung nur per Header
`X-Session-Token` (das Gerät hat ihn aus `/login`). Die Logik
(`SyncApi::handle`) bekommt DB-/Dateizugriffe als Callables und ist ohne
Datenbank testbar. Upload-Antwort enthält zusätzlich `hash`.

## Begründung
- Trennung der Zwecke: Spec-009-Entscheidung und ihre Tests (B5) bleiben
  gültig; Geräte-API kann sich unabhängig entwickeln.
- Kein Token in der URL (nur Header) für die Geräte-Endpunkte.
- Keine DB-Migration: Name und Hash werden aus den Dateien abgeleitet.

## Konsequenzen
- Neue Rewrite-Regeln werden erst nach `deploy.sh` aktiv.
- Hash-Berechnung je Listenabruf (≤ 12 Projekte, unkritisch; T-B2).
