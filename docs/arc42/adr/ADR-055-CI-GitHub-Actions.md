# ADR-055: CI mit GitHub Actions als Testlauf (ohne Deployment)

## Status
✅ **Umgesetzt** (Spec 012, Schritt 0) — `.github/workflows/ci.yml`.

## Kontext
Der Bau-Server hat weder Lua noch PHP noch das Playdate-SDK. Constitution V
verlangt grüne Headless-Tests vor jedem Commit.

## Entscheidung
Drei Jobs je Push/PR: (1) Lua 5.4 → `tests/headless_tests.lua`, letzte Zeile
muss „ALLE TESTS BESTANDEN“ sein (Exit-Code ≠ 0 bei Fehlschlag); (2) PHP 8.1
und 8.3 (all-inkl: PHP 8.x) → `php -l` für `backend/**/*.php`, Secret-Check,
`backend/tests/run_tests.php`; (3) node 22 → `node --check` + Dither-Tests.
**Kein Deployment** — das spielt der Nutzer mit `deploy.sh` selbst ein.

## Konsequenzen
- `pdc`-Build (Gate 2) bleibt lokal beim Nutzer (T-B5).
- Idee „Deploy per CI“ als T-B4 in Kap. 11 festgehalten.
