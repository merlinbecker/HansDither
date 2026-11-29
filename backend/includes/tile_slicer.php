<?php
/**
 * Hans Dither Backend - Tile-Zerlegung und Deduplizierung (Spec 012)
 *
 * Zerlegt ein 400×240-1-Bit-Bild in das native Speicherformat (Spec 001,
 * Constitution II): 25×15 Zellen à 16×16 px, eindeutige Tiles per FNV-1a-Hash
 * mit Inhaltsvergleich (wie ImageStoreCodec.hashTile/imagesVisiblyEqual auf
 * dem Gerät), Tile 1 = Voll-Weiß und Tile 2 = Voll-Schwarz immer vorhanden,
 * weitere Tiles in Lese-Reihenfolge ihres ersten Vorkommens. Die Reihenfolge
 * trägt keine weitere Bedeutung (Spec 013 darf Tiles später umordnen).
 *
 * Reine Klasse ohne DB/Dateizugriff — ohne Datenbank testbar.
 */

class TileSlicer {

    const TILE = 16;
    const GRID_W = 25;
    const GRID_H = 15;
    const SCREEN_W = 400;
    const SCREEN_H = 240;

    /**
     * FNV-1a (32 Bit) über die Pixelklassen eines Tiles — identisch zum
     * Geräte-Hash (Klasse 0 = weiß, 1 = schwarz, 2 = transparent).
     *
     * @param string $tile 256 Zeichen ('1' = weiß, '0' = schwarz), zeilenweise
     */
    public static function fnv1a(string $tile): string {
        $hash = 2166136261;
        $len = strlen($tile);
        for ($i = 0; $i < $len; $i++) {
            $class = $tile[$i] === '0' ? 1 : 0;
            $hash = (($hash ^ $class) * 16777619) & 0xFFFFFFFF;
        }
        return sprintf('%08x', $hash);
    }

    /**
     * Zerlegt ein Bild in eindeutige Tiles.
     *
     * @param array $rows 240 Zeilen-Strings à 400 Zeichen ('1' = weiß, '0' = schwarz)
     * @return array ['tiles' => [1 => string(256), ...], 'positions' => int[375], 'tileCount' => int]
     * @throws InvalidArgumentException bei falschen Maßen
     */
    public static function slice(array $rows): array {
        if (count($rows) !== self::SCREEN_H) {
            throw new InvalidArgumentException('Bild muss 240 Zeilen haben');
        }
        foreach ($rows as $row) {
            if (strlen($row) !== self::SCREEN_W) {
                throw new InvalidArgumentException('Bild muss 400 Pixel breit sein');
            }
        }

        $white = str_repeat('1', self::TILE * self::TILE);
        $black = str_repeat('0', self::TILE * self::TILE);
        $tiles = [1 => $white, 2 => $black];
        $byHash = [
            self::fnv1a($white) => [1],
            self::fnv1a($black) => [2],
        ];

        $positions = [];
        for ($gy = 0; $gy < self::GRID_H; $gy++) {
            for ($gx = 0; $gx < self::GRID_W; $gx++) {
                $tile = '';
                for ($y = 0; $y < self::TILE; $y++) {
                    $tile .= substr($rows[$gy * self::TILE + $y], $gx * self::TILE, self::TILE);
                }
                $hash = self::fnv1a($tile);
                $index = null;
                foreach ($byHash[$hash] ?? [] as $candidate) {
                    if ($tiles[$candidate] === $tile) { // Inhaltsvergleich gegen Hash-Kollisionen
                        $index = $candidate;
                        break;
                    }
                }
                if ($index === null) {
                    $index = count($tiles) + 1;
                    $tiles[$index] = $tile;
                    $byHash[$hash][] = $index;
                }
                $positions[] = $index;
            }
        }

        return ['tiles' => $tiles, 'positions' => $positions, 'tileCount' => count($tiles)];
    }

    /**
     * Baut das Sheet (Spec 001: 25 Tiles pro Zeile) als Pixelzeilen.
     * Nicht belegte Zellen der letzten Reihe bleiben weiß.
     *
     * @param array $tiles [1 => string(256), ...] lückenlos ab 1
     * @return array Zeilen-Strings
     */
    public static function sheetRows(array $tiles): array {
        $count = count($tiles);
        $cols = min($count, self::GRID_W);
        $sheetRows = intdiv($count + self::GRID_W - 1, self::GRID_W);
        $rows = array_fill(0, $sheetRows * self::TILE, str_repeat('1', $cols * self::TILE));
        for ($n = 1; $n <= $count; $n++) {
            $cx = (($n - 1) % self::GRID_W) * self::TILE;
            $cy = intdiv($n - 1, self::GRID_W) * self::TILE;
            for ($y = 0; $y < self::TILE; $y++) {
                $rows[$cy + $y] = substr_replace($rows[$cy + $y], substr($tiles[$n], $y * self::TILE, self::TILE), $cx, self::TILE);
            }
        }
        return $rows;
    }

    /**
     * frames.json v1.1 (Spec 010 contracts/save-format.md) mit einem Frame
     * und einer Basisebene.
     */
    public static function framesJson(string $name, array $positions, int $tileCount): array {
        return [
            'version' => '1.1',
            'name' => $name,
            'gridWidth' => self::GRID_W,
            'gridHeight' => self::GRID_H,
            'tileCount' => $tileCount,
            'frames' => [[
                'frameIndex' => 0,
                'duration' => 100,
                'layers' => [[
                    'layerIndex' => 0,
                    'name' => 'Layer 1',
                    'positions' => array_values($positions),
                    'visible' => true,
                ]],
            ]],
        ];
    }
}
