# Quickstart: Build aus der CI laden

1. GitHub → Repo → Actions → Workflow „Playdate build“ → gewünschten Lauf öffnen (oder im PR unter „Checks“).
2. Unten bei „Artifacts“ `HansDither-<sha>.pdx.zip` herunterladen (Anmeldung bei GitHub nötig).
   CLI: `gh run download <run-id> -R merlinbecker/HansDither`
3. Aufs Gerät: https://play.date/account/sideload/ → ZIP hochladen → am Playdate Game Library aktualisieren.
   Alternativ per USB: ZIP entpacken, `Hans Dither.pdx` im Simulator öffnen → Device → Upload Game to Device, oder im Data-Disk-Modus nach `Games/` kopieren.
4. Release: Tag `v*` pushen (`git tag v0.5 && git push origin v0.5`) → Release `v0.5` erhält das ZIP.

Prüfung Q1–Q4:
- Q1 Push → Artefakt vorhanden, ZIP enthält nur `Hans Dither.pdx/`.
- Q2 Sideload startet die App, Build-Zeile zeigt die erwartete buildNumber.
- Q3 Fork-PR → Job „build“ übersprungen.
- Q4 Tag → Release mit Anhang (nur durch den Nutzer).
