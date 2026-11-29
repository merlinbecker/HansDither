<?php
/**
 * Hans Dither Backend - Frame-Komposition (Spec 012, FR-015)
 *
 * Setzt einen Animationsframe aus Sheet-Tiles zum 400×240-Bild zusammen —
 * für beide frames.json-Varianten:
 *   - v1.0: frames[f] = flaches Array mit 375 Tile-Indizes (Spec 001)
 *   - v1.1: frames[f] = {frameIndex, duration, layers:[{positions, visible}, ...]}
 *     (Spec 010 contracts/save-format.md): Ebenen von unten nach oben,
 *     Position 0 = "leer" (nur Ebene 2/3), transparente Tile-Pixel (PDI-Alpha)
 *     lassen die untere Ebene durchscheinen, Ebene 1 liegt auf Weiß.
 * Ungültige Indizes → Tile 1 (Weiß) auf Ebene 1, auf oberen Ebenen ignoriert.
 *
 * Reine Klasse ohne DB/Dateizugriff — ohne Datenbank testbar.
 */

class FrameComposer {

    const TILE = 16;
    const CANVAS_W = 400;
    const CANVAS_H = 240;

    /**
     * Schneidet die Tiles aus einem geparsten Sheet (PdiParser-Ergebnis).
     *
     * @return array ['color' => [n => rows[16]], 'alpha' => [n => rows[16]|null], 'count' => int]
     */
    public static function sliceTiles(array $sheet, int $tileCount): array {
        $ts = self::TILE;
        $perRow = max(1, intdiv($sheet['width'], $ts));
        $max = $perRow * intdiv($sheet['height'], $ts);
        if ($tileCount <= 0 || $tileCount > $max) {
            $tileCount = $max;
        }
        $color = [];
        $alpha = [];
        $alphaRows = $sheet['alpha'] ?? null;
        for ($n = 1; $n <= $tileCount; $n++) {
            $cx = (($n - 1) % $perRow) * $ts;
            $cy = intdiv($n - 1, $perRow) * $ts;
            $c = [];
            $a = [];
            $opaque = true;
            for ($y = 0; $y < $ts; $y++) {
                $c[] = substr($sheet['rows'][$cy + $y], $cx, $ts);
                if ($alphaRows !== null) {
                    $ar = substr($alphaRows[$cy + $y], $cx, $ts);
                    $a[] = $ar;
                    if (strpos($ar, '0') !== false) {
                        $opaque = false;
                    }
                }
            }
            $color[$n] = $c;
            $alpha[$n] = $opaque ? null : $a;
        }
        return ['color' => $color, 'alpha' => $alpha, 'count' => $tileCount];
    }

    /**
     * Normalisiert einen Frame (v1.0 oder v1.1) zu einer Ebenenliste.
     *
     * @return array|null [['positions' => int[], 'visible' => bool], ...] oder null bei ungültigem Frame
     */
    public static function layersOf($frame): ?array {
        if (!is_array($frame)) {
            return null;
        }
        if (isset($frame['layers']) && is_array($frame['layers'])) {
            $layers = [];
            foreach ($frame['layers'] as $layer) {
                if (is_array($layer) && isset($layer['positions']) && is_array($layer['positions'])) {
                    $layers[] = [
                        'positions' => array_values($layer['positions']),
                        'visible' => ($layer['visible'] ?? true) !== false,
                    ];
                }
            }
            return $layers ?: null;
        }
        if (isset($frame['positions']) && is_array($frame['positions'])) {
            return [['positions' => array_values($frame['positions']), 'visible' => true]];
        }
        return [['positions' => array_values($frame), 'visible' => true]];
    }

    /**
     * Komponiert einen Frame zu 240 Zeilen-Strings ('1' = weiß, '0' = schwarz).
     *
     * @param array $tiles Ergebnis von sliceTiles()
     * @return array|false
     */
    public static function compose(array $tiles, $frame, int $gridW = 25, int $gridH = 15) {
        $layers = self::layersOf($frame);
        if ($layers === null) {
            return false;
        }
        $ts = self::TILE;
        $rows = array_fill(0, self::CANVAS_H, str_repeat('1', self::CANVAS_W));
        $whiteTile = array_fill(0, $ts, str_repeat('1', $ts));

        foreach ($layers as $li => $layer) {
            if (!$layer['visible']) {
                continue;
            }
            for ($gy = 0; $gy < $gridH; $gy++) {
                for ($gx = 0; $gx < $gridW; $gx++) {
                    $px = $gx * $ts;
                    $py = $gy * $ts;
                    if ($px + $ts > self::CANVAS_W || $py + $ts > self::CANVAS_H) {
                        continue;
                    }
                    $idx = $layer['positions'][$gy * $gridW + $gx] ?? 1;
                    $idx = is_numeric($idx) ? (int)$idx : 1;
                    $valid = isset($tiles['color'][$idx]);
                    if (!$valid) {
                        if ($li > 0) {
                            continue; // 0 oder ungültig auf oberer Ebene: trägt nichts bei
                        }
                        $color = $whiteTile;
                        $alpha = null;
                    } else {
                        $color = $tiles['color'][$idx];
                        $alpha = $tiles['alpha'][$idx];
                    }
                    for ($y = 0; $y < $ts; $y++) {
                        if ($alpha === null) {
                            $rows[$py + $y] = substr_replace($rows[$py + $y], $color[$y], $px, $ts);
                            continue;
                        }
                        $line = $rows[$py + $y];
                        for ($x = 0; $x < $ts; $x++) {
                            if ($alpha[$y][$x] === '1') {
                                $line[$px + $x] = $color[$y][$x];
                            }
                        }
                        $rows[$py + $y] = $line;
                    }
                }
            }
        }
        return $rows;
    }
}
