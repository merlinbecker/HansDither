<?php
/**
 * Hans Dither Backend - Playdate PDI-Encoder (Spec 012)
 *
 * Schreibt Bilder im Playdate-SDK-Format (.pdi) so, wie
 * playdate.datastore.writeImage() sie erzeugt — damit das Gerät eine vom
 * Server gebaute Datei per playdate.datastore.readImage() laden kann
 * (Spec 012 research.md R3). Gegenstück zu PdiParser.
 *
 * Format (jaames/playdate-reverse-engineering, formats/pdi.md; Little Endian):
 *   - 12 Bytes Magic "Playdate IMG", uint32 Flags (0x80000000 = zlib-komprimiert)
 *   - komprimiert: uint32 ×4 (decompressed_size, width, height, 0), danach zlib-Strom
 *   - Cell: uint16 ×8 (clip_width, clip_height, stride, clip_left, clip_right,
 *     clip_top, clip_bottom, flags); flags & 0x3 = Alpha-Ebene vorhanden
 *   - Farbbits MSB zuerst, 1 = weiß, 0 = schwarz; optional Alpha (1 = deckend)
 *   - "The stride is always a multiple of 4" → stride = ceil(width / 32) * 4
 *
 * Keine Rand-Beschneidung (clip_left/right/top/bottom = 0): die Sheets des
 * Editors sind randlos voll belegt, ein Beschneiden spart hier nichts.
 */

class PdiEncoder {

    const MAGIC = 'Playdate IMG';
    const FLAG_COMPRESSED = 0x80000000;
    const CELL_FLAG_ALPHA = 0x3;

    /**
     * Bytes pro Bildzeile (auf 32 Bit ausgerichtet, siehe Format oben)
     */
    public static function strideFor(int $width): int {
        return intdiv($width + 31, 32) * 4;
    }

    /**
     * Kodiert Pixelzeilen zu einer PDI-Datei.
     *
     * @param array $rows Zeilen-Strings, ein Zeichen je Pixel ('1' = weiß, '0' = schwarz);
     *                    alle Zeilen gleich lang
     * @param array|null $alphaRows optional, gleiche Maße ('1' = deckend, '0' = transparent)
     * @param bool $compress zlib-komprimiert wie writeImage (Standard) oder roh
     * @return string Binärinhalt der .pdi-Datei
     * @throws InvalidArgumentException bei leeren/ungleichmäßigen Zeilen
     */
    public static function encode(array $rows, ?array $alphaRows = null, bool $compress = true): string {
        $height = count($rows);
        if ($height === 0) {
            throw new InvalidArgumentException('PDI: keine Zeilen');
        }
        $width = strlen($rows[0]);
        if ($width === 0 || $width > 0xFFFF || $height > 0xFFFF) {
            throw new InvalidArgumentException('PDI: ungültige Maße');
        }
        if ($alphaRows !== null && count($alphaRows) !== $height) {
            throw new InvalidArgumentException('PDI: Alpha-Zeilen passen nicht');
        }

        $stride = self::strideFor($width);
        $color = self::packBits($rows, $width, $stride);
        $cellFlags = 0;
        $alpha = '';
        if ($alphaRows !== null) {
            $alpha = self::packBits($alphaRows, $width, $stride);
            $cellFlags = self::CELL_FLAG_ALPHA;
        }

        $cell = pack('v8', $width, $height, $stride, 0, 0, 0, 0, $cellFlags) . $color . $alpha;

        if (!$compress) {
            return self::MAGIC . pack('V', 0) . $cell;
        }

        $compressed = gzcompress($cell, 9);
        if ($compressed === false) {
            throw new RuntimeException('PDI: zlib-Kompression fehlgeschlagen');
        }
        return self::MAGIC . pack('V', self::FLAG_COMPRESSED)
            . pack('V4', strlen($cell), $width, $height, 0)
            . $compressed;
    }

    /**
     * Packt '0'/'1'-Zeilen MSB-zuerst in Bytes; Füllbits am Zeilenende = 0.
     */
    private static function packBits(array $rows, int $width, int $stride): string {
        $out = '';
        foreach ($rows as $y => $row) {
            if (strlen($row) !== $width) {
                throw new InvalidArgumentException("PDI: Zeile $y hat falsche Länge");
            }
            $bytes = array_fill(0, $stride, 0);
            for ($x = 0; $x < $width; $x++) {
                if ($row[$x] === '1') {
                    $bytes[$x >> 3] |= 0x80 >> ($x & 7);
                }
            }
            $out .= pack('C*', ...$bytes);
        }
        return $out;
    }
}
