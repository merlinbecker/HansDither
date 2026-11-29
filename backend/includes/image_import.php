<?php
/**
 * Hans Dither Backend - Bild-Import (Spec 012, contracts/import-api.md)
 *
 * Nimmt ein im Browser zugeschnittenes und gedithertes 400×240-PNG an und
 * baut daraus serverseitig verbindlich ein natives Projekt (research.md R5):
 * Validierung (Größe, Signatur, MIME, Maße vor dem Dekodieren) → harte
 * 1-Bit-Quantisierung → TileSlicer (eindeutige 16×16-Tiles) → PdiEncoder →
 * frames.json v1.1. Das hochgeladene PNG selbst wird nicht gespeichert.
 *
 * handlePost() ist von DB/HTTP entkoppelt (Callables) und damit ohne
 * Datenbank testbar; public/import.php verdrahtet die echten Abhängigkeiten.
 */

require_once __DIR__ . '/pdi_encoder.php';
require_once __DIR__ . '/tile_slicer.php';
require_once __DIR__ . '/validation.php';

class ImageImport {

    const MAX_BYTES = 300 * 1024;   // wie Spec 007 R2
    const WIDTH = 400;
    const HEIGHT = 240;
    const MAX_NAME = 48;            // Platz für Suffix "-NN" bis 64 Zeichen (client_image_id)
    const PNG_SIGNATURE = "\x89PNG\r\n\x1a\n";

    /**
     * Wie ImageStore.sanitizeName auf dem Gerät: a–z, 0–9, '-', gekürzt.
     */
    public static function sanitizeName(string $name): string {
        $s = strtolower($name);
        $s = preg_replace('/[^a-z0-9-]/', '-', $s);
        $s = preg_replace('/-+/', '-', $s);
        $s = trim(substr(trim($s, '-'), 0, self::MAX_NAME), '-');
        return $s === '' ? 'import' : $s;
    }

    private static function fail(string $error, int $code = 400): array {
        return ['valid' => false, 'error' => $error, 'http_code' => $code];
    }

    /**
     * Prüft eine hochgeladene PNG-Datei, ohne sie zu dekodieren.
     *
     * @param array $file $_FILES-Eintrag
     * @param callable|null $isUploaded fn(string tmp): bool (Standard: is_uploaded_file)
     */
    public static function validatePngUpload(array $file, ?callable $isUploaded = null): array {
        $isUploaded = $isUploaded ?? 'is_uploaded_file';
        if (($file['error'] ?? UPLOAD_ERR_OK) === UPLOAD_ERR_INI_SIZE || ($file['error'] ?? UPLOAD_ERR_OK) === UPLOAD_ERR_FORM_SIZE) {
            return self::fail('Datei zu groß (max. 300KB)', 413);
        }
        $tmp = $file['tmp_name'] ?? '';
        if ($tmp === '' || !$isUploaded($tmp) || !is_file($tmp)) {
            return self::fail('Keine Datei hochgeladen');
        }
        $size = filesize($tmp);
        if ($size === false || $size <= 0) {
            return self::fail('Ungültige Dateigröße');
        }
        if ($size > self::MAX_BYTES) {
            return self::fail('Datei zu groß (max. 300KB)', 413);
        }
        $head = file_get_contents($tmp, false, null, 0, 8);
        if ($head !== self::PNG_SIGNATURE) {
            return self::fail('Ungültiges Bild: kein PNG');
        }
        if (class_exists('finfo')) {
            $mime = (new finfo(FILEINFO_MIME_TYPE))->file($tmp);
            if ($mime !== 'image/png') {
                return self::fail('Ungültiges Bild: MIME-Typ ' . $mime);
            }
        }
        $info = @getimagesize($tmp);
        if ($info === false || ($info[2] ?? null) !== IMAGETYPE_PNG) {
            return self::fail('Ungültiges Bild: PNG nicht lesbar');
        }
        if ($info[0] !== self::WIDTH || $info[1] !== self::HEIGHT) {
            return self::fail('Bild muss genau 400×240 Pixel groß sein');
        }
        return ['valid' => true, 'error' => null];
    }

    /**
     * Dekodiert ein (validiertes) PNG zu 1-Bit-Zeilen: Luminanz < 128 →
     * schwarz ('0'), sonst weiß ('1'); überwiegend transparente Pixel → weiß.
     *
     * @return array|false 240 Zeilen à 400 Zeichen
     */
    public static function decodeToRows(string $path) {
        if (!function_exists('imagecreatefrompng')) {
            return false;
        }
        $img = @imagecreatefrompng($path);
        if (!$img) {
            return false;
        }
        if (imagesx($img) !== self::WIDTH || imagesy($img) !== self::HEIGHT) {
            imagedestroy($img);
            return false;
        }
        $truecolor = imageistruecolor($img);
        $rows = [];
        for ($y = 0; $y < self::HEIGHT; $y++) {
            $row = str_repeat('1', self::WIDTH);
            for ($x = 0; $x < self::WIDTH; $x++) {
                $c = imagecolorat($img, $x, $y);
                if ($truecolor) {
                    $a = ($c >> 24) & 0x7F;
                    $r = ($c >> 16) & 0xFF;
                    $g = ($c >> 8) & 0xFF;
                    $b = $c & 0xFF;
                } else {
                    $rgba = imagecolorsforindex($img, $c);
                    $a = $rgba['alpha'];
                    $r = $rgba['red'];
                    $g = $rgba['green'];
                    $b = $rgba['blue'];
                }
                if ($a >= 64) {
                    continue; // (überwiegend) transparent → weiß
                }
                if ((299 * $r + 587 * $g + 114 * $b) < 128000) {
                    $row[$x] = '0';
                }
            }
            $rows[] = $row;
        }
        imagedestroy($img);
        return $rows;
    }

    /**
     * Baut aus 1-Bit-Zeilen das native Projekt.
     *
     * @return array ['pdi' => string, 'json' => string, 'tileCount' => int]
     */
    public static function buildProject(array $rows, string $name): array {
        $sliced = TileSlicer::slice($rows);
        $pdi = PdiEncoder::encode(TileSlicer::sheetRows($sliced['tiles']));
        $frames = TileSlicer::framesJson($name, $sliced['positions'], $sliced['tileCount']);
        $check = Validation::validateFramesJsonSchema($frames);
        if (!$check['valid']) {
            throw new RuntimeException('Interner Fehler beim Projektbau: ' . $check['error']);
        }
        return [
            'pdi' => $pdi,
            'json' => json_encode($frames, JSON_UNESCAPED_SLASHES),
            'tileCount' => $sliced['tileCount'],
        ];
    }

    /**
     * POST /import (contracts/import-api.md I-02).
     *
     * @param array $deps 'validateToken' fn(string): array|false,
     *                    'persistProject' fn(string uid, string baseId, array rows): array
     *                        (UploadHandler::persistImport — wählt unter Row-Lock die freie
     *                        ID, baut damit das Projekt und speichert es),
     *                    'isUploaded' fn(string): bool (optional)
     * @return array ['status' => int, 'body' => array]
     */
    public static function handlePost(array $post, array $files, ?string $headerToken, array $deps): array {
        $uid = (string)($post['uid'] ?? '');
        $token = (string)($post['token'] ?? ($headerToken ?? ''));
        if ($uid === '' || $token === '') {
            return ['status' => 401, 'body' => ['error' => 'UID und Token erforderlich']];
        }
        $session = $deps['validateToken']($token);
        if (!$session || ($session['uid'] ?? null) !== $uid) {
            return ['status' => 401, 'body' => ['error' => 'Nicht autorisiert - Ungültiges Token']];
        }
        if (!isset($files['image']) || !is_array($files['image'])) {
            return ['status' => 400, 'body' => ['error' => 'Bilddatei erforderlich']];
        }
        $check = self::validatePngUpload($files['image'], $deps['isUploaded'] ?? null);
        if (!$check['valid']) {
            return ['status' => $check['http_code'], 'body' => ['error' => $check['error']]];
        }
        $rows = self::decodeToRows($files['image']['tmp_name']);
        if ($rows === false) {
            return ['status' => 400, 'body' => ['error' => 'Ungültiges Bild: konnte nicht dekodiert werden']];
        }
        $baseId = self::sanitizeName((string)($post['name'] ?? ''));
        // Projektname = endgültige ID (mit Suffix); der Persistenz-Callback
        // setzt ihn in frames.json, sobald die freie ID feststeht.
        $result = $deps['persistProject']($uid, $baseId, $rows);
        if (($result['status'] ?? 'error') !== 'success') {
            return ['status' => $result['http_code'] ?? 500, 'body' => ['error' => $result['error'] ?? 'Speichern fehlgeschlagen']];
        }
        return ['status' => 201, 'body' => [
            'status' => 'success',
            'image_id' => $result['image_id'],
            'client_image_id' => $result['client_image_id'],
            'tile_count' => $result['tile_count'] ?? null,
            'hash' => $result['hash'] ?? null,
        ]];
    }
}
