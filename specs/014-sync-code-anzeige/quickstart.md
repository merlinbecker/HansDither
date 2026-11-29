# Quickstart / Validierung: Spec 014

## Automatisch (CI)

- Push auf `014-sync-code-anzeige` → GitHub Actions (`.github/workflows/ci.yml`): `lua5.4 tests/headless_tests.lua` endet mit „ALLE TESTS BESTANDEN“; PHP-Lint/-Tests und JS-Checks unverändert grün.
- Relevante Abschnitte: „Spec 014: …“ am Ende von `tests/headless_tests.lua`; angepasste Erwartungen in den Spec-004-/012-Abschnitten (Hinweis statt Ergebnis-Screen).
- Lokal auf dem Bau-Server (kein Lua-Interpreter): Syntax-Prüfung aller Lua-Dateien, `node --check` + `node backend/tests/dither_test.js`.

## Lokal beim Nutzer (Gate 2)

```sh
pdc Source "Hans Dither.pdx"   # buildNumber 45
```

## Backend

Keine Änderung, kein Deploy.

## Gerätetest-Checkliste

Vorbereitung: Gerät, das schon einmal hochgeladen hat (verknüpft); auf hans-dither.de mindestens ein Bild importiert, das nicht auf dem Gerät liegt. Für Punkt 1 zusätzlich ein frisch installiertes Gerät bzw. Simulator (Simulator-Taste „0“ löscht den Sync-Zustand).

1. [ ] **Nicht verknüpft**: Auswahlscreen zeigt unten rechts `not linked yet`, keine Plaketten, keine grauen Einträge. ⊞ → „sync code“ → „Not linked yet“ mit Erklärung, kein QR, keine PIN; B schließt.
2. [ ] ⊞ im Auswahlscreen: Einträge **sync code, copy image, delete image** („new image“ gibt es nicht mehr; „+ New Image“ im Raster funktioniert weiter).
3. [ ] **Verknüpft**: unten rechts steht `ID pd-…` (vollständig, gut lesbar, nicht vom Raster verdeckt); bleibt beim Navigieren stehen.
4. [ ] ⊞ → „sync code“ → QR, `Sync code - PIN: NNNN`, `ID: pd-…`, `Scan or open hans-dither.de`. A/D-Pad/Kurbel tun nichts. B schließt, Selektion unverändert.
5. [ ] QR mit dem Handy scannen → Login-Seite mit dieser UID; PIN eingeben → eigene Bilder. Alternativ auf der Startseite die angezeigte ID eintippen.
6. [ ] **Abgleich beim Start**: App neu starten → nach wenigen Sekunden erscheint das nur auf dem Server liegende Bild **ausgegraut mit Pfeil** vor „+ New Image“; Namenszeile `… (on server, A: download)`. Kurz sichtbar: Zeile `checking server` über der ID.
7. [ ] A auf dem grauen Eintrag → **kein Vollbild**, Zeile `downloading …`; sofort weiternavigieren klappt. Danach Hinweis `Downloaded: …`, der Eintrag ist ein normales Bild mit Vorschau.
8. [ ] **Kennzeichnung**: neues Bild anlegen, speichern, zurück → Plakette weiß/Pfeil hoch + `(not uploaded)`. Hochladen (Kurbel vorwärts) → Plakette weg. Bild öffnen, ändern, „save + exit“ → schwarze Plakette + `(changed)`. Auf dem Server ein Bild ersetzen (Import mit gleichem Namen) bzw. von einem zweiten Gerät hochladen → nach dem Abgleich `(newer on server)`.
9. [ ] **Upload im Hintergrund**: Kurbel vorwärts auf einem Bild → kein Vollbild-Spinner, Zeile `uploading …`. Sofort ein anderes Bild mit A öffnen und malen → flüssig. Zurück → Hinweis `Uploaded: …` (kein QR-Screen, weil schon verknüpft).
10. [ ] Zwei Uploads kurz nacheinander (zwei Bilder) → Zeile zeigt `(+1)`; beide kommen an. Denselben Upload zweimal → `Already uploading …`.
11. [ ] **Kurbel rückwärts** → Liste öffnet sich nach dem Laden (ohne Vollbild-Warten davor); A lädt im Hintergrund, Liste schließt sofort, danach `Downloaded: …`.
12. [ ] Download eines Bildes starten (graues Bild, A) und sofort ein anderes Bild öffnen → Download läuft weiter; zurück → Hinweis + neues Bild im Raster.
13. [ ] **Offline** (WLAN aus): App starten → keine Fehlermeldung durch den Abgleich, graue Einträge bleiben ggf. aus; Upload → Hinweis `Network error - try again later`, Bedienung frei.
14. [ ] Erstes Verknüpfen (frischer Zustand, Upload) → QR-Screen `Uploaded! PIN: …` mit `ID: …` erscheint einmal; danach steht die ID in der Statuszeile.
15. [ ] Simulator: Taste „4“ → Log zeigt `pin=set`, **nie** die PIN; im gesamten Simulator-Log taucht die PIN nicht auf.
16. [ ] Titelbildschirm und Editor unverändert.
