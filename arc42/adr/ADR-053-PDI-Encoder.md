# ADR-053: PDI-Encoder bildet `playdate.datastore.writeImage` nach

## Status
✅ **Umgesetzt** (Spec 012) — `backend/includes/pdi_encoder.php`;
`pdi_parser.php` liefert zusätzlich Alpha-Zeilen.

## Kontext
Für Web-Importe muss der Server ein `sheet.pdi` erzeugen, das das Gerät per
`playdate.datastore.readImage` lädt („kann nur kompilierte PDI-Dateien laden“).
Ein Gerätetest ist auf dem Bau-Server nicht möglich.

## Entscheidung
Format nach jaames/playdate-reverse-engineering `formats/pdi.md`:
`"Playdate IMG"`, Flags `0x80000000` (komprimiert), Bild-Header
`decompressed_size, width, height, 0`, zlib-Strom einer Zelle mit
`clip_width, clip_height, stride, 0, 0, 0, 0, flags`; **Stride = Vielfaches
von 4** („The stride is always a multiple of 4“), Bits MSB zuerst, 1 = weiß,
Füllbits 0; Alpha-Ebene nur bei Bedarf (`flags = 0x3`). Ausgeliefert wird die
komprimierte Variante, weil genau sie von echten Geräte-Uploads (writeImage)
bekannt ist und vom vorhandenen Parser seit Spec 005 korrekt gelesen wird.

## Konsequenzen
- Round-Trip-Tests Encoder ↔ Parser (Maße, Pixel, Alpha, Header-Bytes) in der CI.
- Auf dem Gerät validiert der reguläre Lader jeden Download vor dem
  Index-Eintrag; ein Formatfehler führt zu „Download failed: invalid data“
  statt zu einem kaputten Bild (R-35).
