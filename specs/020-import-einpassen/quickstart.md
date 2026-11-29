# Quickstart: Einpassen, Füllen, Füllfarbe auf /import prüfen (Spec 020)

## 1. Automatisch (CI oder lokal)

```bash
node backend/tests/dither_test.js            # Geometrie, Füllmaske, alle Verfahren
node backend/tests/dither_test.js --parity   # JSON für den Paritätstest
php backend/tests/run_tests.php              # u. a. „Spec 020: Parität Vorschau/Server“
```

Erwartet: `ALLE DITHER-TESTS BESTANDEN` bzw. `ALLE BACKEND-TESTS BESTANDEN`; im PHP-Lauf kein `SKIP` beim Paritätstest (CI setzt `CI=true`, fehlendes node wäre dort ein Fehler).

## 2. Einspielen

Wie Spec 019: PR nach `main` mergen, in GitHub → Actions den Lauf **„Backend deployment“** im Environment **production** freigeben. Keine neue Datei; die Asset-Prüfung von deploy.sh bleibt grün. Danach im Browser einmal neu laden ohne Cache (Strg/Cmd+Umschalt+R), damit das neue `import.js`/`dither.js` geladen wird.

## 3. Prüfen im Browser

1. `/` → UID und PIN → Projektliste → „+ Bild importieren“.
2. **Hochformatfoto** wählen. Startansicht: Rahmen 5:3 mittig, Bild füllt ihn (wie bisher). Unter dem Bild die Knöpfe „Einpassen“, „Füllen“, „Zurücksetzen“ und „Füllfarbe: Weiß / Schwarz“.
3. „Einpassen“: Das ganze Foto liegt im Rahmen; in der 400×240-Vorschau sind die Flächen links und rechts rein weiß, ohne Punktmuster an der Kante.
4. Mausrad/Pinch weiter heraus: Das Bild wird noch kleiner und hält bei etwa der halben Einpassen-Größe an. Ziehen verschiebt das Bild, auch teilweise aus dem Rahmen.
5. „Schwarz“ wählen: Die Flächen werden rein schwarz. Helligkeit ganz nach rechts, Kontrast ganz nach links, „invertieren“ an, jedes Verfahren durchprobieren: Die Fläche bleibt rein schwarz; nur das Bild ändert sich.
6. „Füllen“: Bild füllt den Rahmen wieder, keine Fläche.
7. „Zurücksetzen“: Startansicht, Füllfarbe wieder Weiß.
8. Einpassen + Schwarz, Name eingeben, „Als Projekt speichern“ → Projektliste (`&import=ok`). Das Vorschaubild des neuen Projekts zeigt dieselben schwarzen Seiten wie die Vorschau; auf dem Playdate nach dem Abgleich ebenso.
9. **Querformat/Panorama**: „Einpassen“ lässt Fläche oben und unten.
10. Konsole: keine Fehler, keine CSP-Meldung.
