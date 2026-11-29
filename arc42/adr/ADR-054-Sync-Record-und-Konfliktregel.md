# ADR-054: Sync-Record per Inhalts-Hash und Kopie statt Überschreiben

## Status
✅ **Umgesetzt** (Spec 012) — `Source/SyncService.lua` (`classifyRemote`,
`resolveTarget`, `hasUnsyncedChanges`, `recordSync`, `installDownloadedProject`).

## Kontext
Der Download soll nur „neue oder neuere“ Server-Bilder anbieten und darf
lokale Arbeit nie verlieren. Geräteuhr (Playdate-Epoche 2000) und Serveruhr
sind nicht synchronisiert und nicht vergleichbar.

## Entscheidung
- Server liefert je Projekt `hash = sha1(pdi + "\n" + json)`.
- Gerät speichert nach jedem Upload/Download `sync/state.images[id] = {hash, lastEdited}`.
- Klassifikation: lokal fehlend → NEW; Hash ≠ Record → UPDATED; sonst nicht angeboten.
- Ungesicherte Änderungen: kein Record oder `lastEdited` ≠ Record.
  Dann Kopie `<name>-copy[-n]` (Regel von `ImageStore.copyImage`), sonst Ersetzen.
- Ablauf atomar aus Nutzersicht: Staging `saves/_incoming` → Lader-Validierung
  → Zielbild schreiben → Vorschau → Index zuletzt.

## Konsequenzen
- Konservativ: Öffnen + „save + exit“ zählt als Änderung (R-37).
- Keine DB-Migration, kein Uhrenvergleich.
- Headless-Tests für NEW/UPDATED/aktuell, Kopie, Ersetzen, Fehler ohne Spuren.
