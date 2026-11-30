# ADR-066: Import-Ausschnitt größer als das Bild, Füllung im Browser

## Status
✅ **Umgesetzt** (Spec 020) — `backend/assets/js/import.js`, `backend/assets/js/dither.js`
(`normalizeFill`, `fillBit`, `fitCrop`, `placement`, `applyFill`),
`backend/public/import.php`, `backend/assets/css/style.css`, Tests in
`backend/tests/dither_test.js` und `backend/tests/run_tests.php`.
Browser-Prüfung nach dem nächsten Backend-Deployment offen.

## Kontext
Auf `/import` lief Cropper.js mit `viewMode 1`: Der 5:3-Rahmen musste im Bild
liegen. Man konnte nur herauszoomen, bis die Bildbreite den Rahmen füllte;
ein Hochformatfoto passte nie ganz hinein. Gewünscht: ganzes Bild sichtbar
(und etwas kleiner), Knöpfe Einpassen/Füllen/Zurücksetzen, leere Fläche
wählbar weiß oder schwarz, ohne Ränder durch das Dithering.

Der Zuschnitt erreicht den Server nicht als Koordinaten: Der Browser rendert,
dithert und sendet die 400×240-Vorschau als 1-Bit-PNG; der Server
quantisiert hart und zerlegt (ADR-052, Spec 012 R5).

## Entscheidung
- Cropper.js `viewMode 0`, Rahmen fest (nicht verschieb-/skalierbar), mittig
  auf 90 % der 5:3-Arbeitsfläche; das Bild wird dahinter verschoben/gezoomt.
- Zoom-Untergrenze im Handler des Events `zoom`: `0.5 × min(Rahmen/Bild)`
  (halbe Einpassen-Größe); ein Schritt darüber hinaus landet per `zoomTo`
  genau auf der Grenze. Nach oben unverändert frei.
- Einpassen (contain) / Füllen (cover) setzen das Bild mittig per
  `setCanvasData`; Zurücksetzen = Startansicht (Füllen) + Füllfarbe Weiß.
- Zeichnen ohne `getCroppedCanvas`: Füllfarbe, dann `drawImage` mit dem aus
  `getData()` berechneten Ziel-Rechteck (`placement`, negative x/y und
  Breite > Bild erlaubt). Nach dem Dithern setzt `applyFill` jedes Pixel,
  dessen Mitte nicht im Bild liegt, auf das Füllbit — unabhängig von
  Verfahren, Helligkeit, Kontrast, Invertieren. Füllfarbe nur `white`/`black`.
- Server und `POST /import` unverändert; kein Parameter ohne Wirkung.
- Parität: `dither_test.js --parity` liefert Fälle als JSON; `run_tests.php`
  schreibt sie als PNG wie der Browser, dekodiert mit `decodeToRows` und
  vergleicht Zeilen und `tileCount` (in der CI Pflicht).

## Alternativen
- `viewMode 1` mit kleinerem `autoCropArea`: Rahmen bleibt im Bild — löst es nicht.
- Crop-Koordinaten und Füllfarbe an den Server, dort skalieren und dithern:
  zweiter Dither-Pfad in PHP, Skalierung GD ≠ Browser, WYSIWYG ginge verloren.
- Füllfläche vor dem Dithern rein lassen: reicht ohne Regler, nicht aber bei
  Helligkeit/Kontrast/Invertieren (Fläche würde grau/gemustert).
- `getCroppedCanvas({fillColor})`: rundet intern ab; die Maske müsste diese
  Rundung nachbilden.

## Konsequenzen
- Keine neue Datei, keine Abhängigkeit, CSP unverändert; Asset-Test (ADR-065) bleibt gültig.
- R-53: Glättung beim Verkleinern ist browserabhängig (nur Bildpixel; gespeichert wird die Vorschau).
