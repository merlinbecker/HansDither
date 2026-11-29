# Research: Spec 020

## R1 Cropper.js-Optionen für einen Ausschnitt größer als das Bild

- **Decision**: `viewMode: 0`, `dragMode: 'move'`, `cropBoxMovable: false`, `cropBoxResizable: false`, `toggleDragModeOnDblclick: false`, `autoCrop: true`; Rahmen in `ready` per `setCropBoxData` mittig auf 90 % der Arbeitsfläche (5:3), Bild per `setCanvasData` platzieren.
- **Rationale**: Nur `viewMode 0` lässt Rahmen und Bild unabhängig; `1`–`3` zwingen den Rahmen ins Bild bzw. das Bild über den Rahmen. Ein fester Rahmen, hinter dem das Bild bewegt wird, entspricht der Bedienung „ziehen = verschieben, Scrollen = zoomen“ von Spec 012. `getData()` liefert in `viewMode 0` Koordinaten auch negativ bzw. größer als das Bild (in Bildpixeln).
- **Alternatives**: `viewMode 1` + `autoCropArea` < 1: Rahmen bleibt im Bild, löst das Problem nicht. Bild vorher auf eine 5:3-Leinwand mit Rand legen: doppelte Dekodierung großer Fotos, Ränder wären im Editor Teil des Bildes und nicht als Füllfläche erkennbar.

## R2 Zoom-Grenze

- **Decision**: Handler `zoom` (Cropper 1.6.2: `event.detail.ratio`, `oldRatio`, `originalEvent`; `preventDefault()` verhindert den Schritt). Untergrenze `minRatio = 0.5 × min(Rahmenbreite / naturalWidth, Rahmenhöhe / naturalHeight)`. Liegt ein Schritt darunter, wird er verhindert und stattdessen einmal `zoomTo(minRatio, null, originalEvent)` ausgeführt (Guard gegen Rekursion), damit die Grenze genau erreicht wird. Die Knöpfe setzen das Bild per `setCanvasData` (löst kein `zoom` aus) und liegen immer über der Grenze.
- **Rationale**: In `viewMode 0` begrenzt Cropper das Herauszoomen nicht (`minCanvasWidth` 0). Die Option `minCanvasWidth` ist eine feste Pixelzahl und passt nicht zu Hoch-/Querformat.
- **Alternatives**: `minCanvasWidth/Height` dynamisch setzen – erfordert Neuaufbau des Croppers.

## R3 Zeichnen und Füllen

- **Decision**: Eigene Zeichnung statt `getCroppedCanvas`: `fillRect` mit Füllfarbe (bei „invertieren“ die Gegenfarbe, damit Mischpixel an der Kante passen), dann `drawImage(img, dx, dy, dw, dh)` mit der ganzen Bildfläche an der aus `getData()` berechneten Stelle; das Canvas schneidet ab. Nach `dither()` setzt `applyFill` alle Pixel außerhalb `[x0,x1)×[y0,y1)` auf das Füllbit. Ein Pixel gilt als Bild, wenn seine Mitte im Bild liegt: `x0 = ceil(dx − 0.5)`, `x1 = ceil(dx + dw − 0.5)`, begrenzt auf 0..400 (analog y).
- **Rationale**: `drawImage` mit Ziel-Rechteck vermeidet das browserabhängige Beschneiden des Quell-Rechtecks; die Geometrie ist eine reine Funktion und unter node testbar. Ein reines Weiß/Schwarz bleibt beim Error-Diffusion-Dithern zwar ohne Regler stabil, nicht aber mit Helligkeit/Kontrast/Invertieren – daher die Maske nach dem Dithern statt vor dem Dithern.
- **Alternatives**: Füllfläche vom Dithern ausnehmen (Fehler nicht hineinstreuen): gleiche Wirkung, aber Eingriff in alle Verfahren. `getCroppedCanvas({fillColor})`: rundet Ziel-Koordinaten intern ab, die Maske müsste diese Rundung nachbilden.

## R4 Server und Parität

- **Decision**: Server unverändert, kein `fill`-Parameter. Paritätstest: `node dither_test.js --parity` → JSON (Zeilen als `'0'/'1'`-Strings, `tileCount`, Fülllage); `run_tests.php` erzeugt mit GD je Fall ein Truecolor-PNG (wie `bitsToRgba` + `toBlob`), ruft `validatePngUpload`, `decodeToRows`, `buildProject` und vergleicht. Zusätzlich ohne node: GD-Bild „eingepasst“ (Bild mittig, Seiten weiß/schwarz) → Seiten-Tiles sind Basistile 1 bzw. 2.
- **Rationale**: Die Vorschau ist das Upload-Bild (Spec 012 R5); Parität heißt hier: Server liest bitgenau dasselbe und zählt dieselben Tiles. Node ist auf `ubuntu-latest` vorinstalliert.
- **Alternatives**: Dithering serverseitig nachbauen und Crop-Koordinaten senden: doppelter Code, Abweichungen durch Bildskalierung (GD vs. Browser) unvermeidbar, widerspricht ADR-052.
