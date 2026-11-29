<?php
/**
 * Hans Dither Backend - Tests ohne Datenbank (Spec 012)
 *
 * Ausführen (vom Repo-Root): php backend/tests/run_tests.php
 * Exit-Code 0 = alle Tests bestanden, 1 = mindestens ein Fehlschlag.
 * Läuft in der CI (.github/workflows/ci.yml). Bewusst ohne PHPUnit
 * (Shared Hosting ohne Composer, Constitution IV) — ein paar Zeilen
 * check()-Helfer genügen, analog zu tests/headless_tests.lua.
 *
 * Getestet werden nur DB-freie Bausteine; Endpunkte über ihre von DB/HTTP
 * entkoppelten Handler (SyncApi::handle, ImageImport::handlePost) mit Fakes.
 */

error_reporting(E_ALL);
ini_set('display_errors', '1');

$base = __DIR__ . '/../includes';
require_once $base . '/pdi_parser.php';
require_once $base . '/pdi_encoder.php';
require_once $base . '/tile_slicer.php';
require_once $base . '/frame_composer.php';
require_once $base . '/validation.php';
require_once $base . '/image_import.php';
require_once $base . '/sync_api.php';

$failures = [];
function check(bool $cond, string $msg): void {
    global $failures;
    if ($cond) {
        echo "  OK   $msg\n";
    } else {
        $failures[] = $msg;
        echo "  FAIL $msg\n";
    }
}
function section(string $title): void {
    echo "\n== $title ==\n";
}

$tmpDir = sys_get_temp_dir() . '/hd-tests-' . getmypid();
@mkdir($tmpDir);

/** Zufällige 0/1-Zeilen (deterministisch) */
function randomRows(int $w, int $h, int $seed): array {
    mt_srand($seed);
    $rows = [];
    for ($y = 0; $y < $h; $y++) {
        $r = '';
        for ($x = 0; $x < $w; $x++) {
            $r .= mt_rand(0, 1) ? '1' : '0';
        }
        $rows[] = $r;
    }
    return $rows;
}

/** 400×240-Bild aus einer Funktion (x, y) → '0'|'1' */
function imageRows(callable $px): array {
    $rows = [];
    for ($y = 0; $y < 240; $y++) {
        $r = '';
        for ($x = 0; $x < 400; $x++) {
            $r .= $px($x, $y);
        }
        $rows[] = $r;
    }
    return $rows;
}

// ── PDI-Encoder ───────────────────────────────────────────────────────────────

section('PdiEncoder: Stride ist Vielfaches von 4 (pdi.md)');
check(PdiEncoder::strideFor(400) === 52, 'Breite 400 -> Stride 52');
check(PdiEncoder::strideFor(16) === 4, 'Breite 16 -> Stride 4');
check(PdiEncoder::strideFor(33) === 8, 'Breite 33 -> Stride 8');
check(PdiEncoder::strideFor(32) === 4, 'Breite 32 -> Stride 4');

section('PdiEncoder: Round-Trip gegen PdiParser (komprimiert, wie writeImage)');
foreach ([[400, 256, 1], [37, 13, 2], [16, 16, 3], [48, 16, 4]] as [$w, $h, $seed]) {
    $rows = randomRows($w, $h, $seed);
    $parsed = PdiParser::parse(PdiEncoder::encode($rows));
    check($parsed !== false && $parsed['width'] === $w && $parsed['height'] === $h, "{$w}x{$h}: Maße stimmen");
    check($parsed !== false && $parsed['rows'] === $rows, "{$w}x{$h}: Pixel identisch");
    check($parsed !== false && $parsed['alpha'] === null, "{$w}x{$h}: keine Alpha-Ebene");
}

section('PdiEncoder: Round-Trip unkomprimiert');
$rows = randomRows(40, 20, 9);
$parsed = PdiParser::parse(PdiEncoder::encode($rows, null, false));
check($parsed !== false && $parsed['rows'] === $rows, 'unkomprimierte PDI liest identisch zurück');

section('PdiEncoder: Header-Bytes entsprechen dem Geräteformat');
$rows = randomRows(400, 32, 5);
$pdi = PdiEncoder::encode($rows);
check(substr($pdi, 0, 12) === 'Playdate IMG', 'Magic "Playdate IMG"');
$flags = unpack('V', substr($pdi, 12, 4))[1];
check(($flags & 0x80000000) !== 0, 'Kompressions-Flag gesetzt');
$pre = unpack('V4', substr($pdi, 16, 16));
$cell = gzuncompress(substr($pdi, 32));
check($cell !== false && $pre[1] === strlen($cell), 'decompressed_size stimmt');
check($pre[2] === 400 && $pre[3] === 32 && $pre[4] === 0, 'width/height/reserved im Bild-Header');
$ch = unpack('v8', substr($cell, 0, 16));
check($ch[1] === 400 && $ch[2] === 32 && $ch[3] === 52, 'Cell: clip 400x32, stride 52');
check($ch[4] === 0 && $ch[5] === 0 && $ch[6] === 0 && $ch[7] === 0 && $ch[8] === 0, 'Cell: keine Ränder, keine Alpha');
check(strlen($cell) === 16 + 52 * 32, 'Cell-Länge = Header + stride*height');

section('PdiEncoder: Alpha-Ebene (Flag 0x3) round-trippt');
$color = randomRows(32, 16, 11);
$alpha = randomRows(32, 16, 12);
$parsed = PdiParser::parse(PdiEncoder::encode($color, $alpha));
check($parsed !== false && $parsed['alpha'] === $alpha, 'Alpha-Zeilen identisch');
$ok = true;
for ($y = 0; $y < 16; $y++) {
    for ($x = 0; $x < 32; $x++) {
        $expect = $alpha[$y][$x] === '1' ? $color[$y][$x] : '1';
        if ($parsed['rows'][$y][$x] !== $expect) { $ok = false; }
    }
}
check($ok, 'transparente Pixel lesen als weiß, deckende wie kodiert');

section('PdiEncoder: ungültige Eingaben werfen');
$threw = false;
try { PdiEncoder::encode([]); } catch (InvalidArgumentException $e) { $threw = true; }
check($threw, 'leeres Bild -> InvalidArgumentException');
$threw = false;
try { PdiEncoder::encode(['1111', '11']); } catch (InvalidArgumentException $e) { $threw = true; }
check($threw, 'ungleich lange Zeilen -> InvalidArgumentException');

// ── TileSlicer ────────────────────────────────────────────────────────────────

section('TileSlicer: Basistiles 1 = weiß, 2 = schwarz');
$white = TileSlicer::slice(imageRows(function () { return '1'; }));
check($white['tileCount'] === 2, 'weißes Bild: tileCount 2');
check(count(array_unique($white['positions'])) === 1 && $white['positions'][0] === 1, 'weißes Bild: alle Positionen 1');
$black = TileSlicer::slice(imageRows(function () { return '0'; }));
check($black['tileCount'] === 2 && $black['positions'][0] === 2 && count(array_unique($black['positions'])) === 1, 'schwarzes Bild: alle Positionen 2');
check(count($white['positions']) === 375, '375 Positionen (25x15)');

section('TileSlicer: Deduplizierung — keine doppelten Tiles (SC-003)');
// Schachbrett je Pixel: jede Zelle identisch -> genau 1 neues Tile
$checker = TileSlicer::slice(imageRows(function ($x, $y) { return (($x + $y) % 2) ? '0' : '1'; }));
check($checker['tileCount'] === 3, 'Pixel-Schachbrett: 1 eindeutiges Tile + 2 Basistiles');
check($checker['positions'][0] === 3 && count(array_unique($checker['positions'])) === 1, 'alle Zellen verweisen auf Tile 3');
// Zufallsbild: alle Tiles verschieden, Rekonstruktion exakt
$rnd = randomRows(400, 240, 42);
$sl = TileSlicer::slice($rnd);
check(count(array_unique($sl['tiles'])) === count($sl['tiles']), 'Tile-Inhalte sind paarweise verschieden');
check($sl['tileCount'] === 377, 'Zufallsbild: 375 + 2 Tiles');
// Muster mit 4 verschiedenen Zellen, mehrfach wiederholt
$pattern = TileSlicer::slice(imageRows(function ($x, $y) {
    $cell = (intdiv($x, 16) + intdiv($y, 16)) % 4;
    return (($x * 7 + $y * 3 + $cell * 5) % ($cell + 2) === 0) ? '0' : '1';
}));
$distinct = count(array_unique(array_slice($pattern['tiles'], 2)));
check($pattern['tileCount'] === 2 + $distinct, 'tileCount = Basistiles + verschiedene Muster');

section('TileSlicer: Reihenfolge des ersten Vorkommens, FNV-1a deterministisch');
$order = TileSlicer::slice(imageRows(function ($x, $y) {
    $gx = intdiv($x, 16);
    if ($gx === 0) { return ($x % 2) ? '0' : '1'; }   // Spalte 0: Muster A
    if ($gx === 1) { return ($y % 2) ? '0' : '1'; }   // Spalte 1: Muster B
    return '1';
}));
check($order['positions'][0] === 3 && $order['positions'][1] === 4 && $order['positions'][25] === 3, 'erstes Vorkommen bekommt Index 3, dann 4');
check(TileSlicer::fnv1a(str_repeat('1', 256)) === TileSlicer::fnv1a(str_repeat('1', 256)), 'FNV-1a deterministisch');
check(TileSlicer::fnv1a(str_repeat('1', 256)) !== TileSlicer::fnv1a(str_repeat('0', 256)), 'FNV-1a unterscheidet weiß/schwarz');
check(TileSlicer::fnv1a('') === '811c9dc5', 'FNV-1a Offset-Basis 0x811c9dc5 (wie Gerät: -2128831035)');

section('TileSlicer: Sheet-Layout (Spec 001: 25 Tiles pro Zeile)');
$sheet = TileSlicer::sheetRows($sl['tiles']);
check(count($sheet) === 256 && strlen($sheet[0]) === 400, '377 Tiles -> Sheet 400x256');
$small = TileSlicer::sheetRows($checker['tiles']);
check(count($small) === 16 && strlen($small[0]) === 48, '3 Tiles -> Sheet 48x16');
check(substr($small[0], 0, 16) === str_repeat('1', 16) && substr($small[0], 16, 16) === str_repeat('0', 16), 'Tile 1 weiß, Tile 2 schwarz im Sheet');
$n = 30; // Tile 30 liegt in Zelle (4, 1)
check(substr($sheet[16], 4 * 16, 16) === substr($sl['tiles'][$n], 0, 16), 'Tile 30 liegt in Zelle (4,1)');

section('TileSlicer: frames.json v1.1 ist schema-gültig');
$fj = TileSlicer::framesJson('hero', $sl['positions'], $sl['tileCount']);
check(Validation::validateFramesJsonSchema($fj)['valid'] === true, 'framesJson besteht validateFramesJsonSchema');
check($fj['version'] === '1.1' && count($fj['frames']) === 1 && count($fj['frames'][0]['layers']) === 1, 'v1.1: ein Frame, eine Ebene');

// ── Gesamtpipeline: Bild -> Projekt -> Parser -> Composer ─────────────────────

section('ImageImport::buildProject: Round-Trip Bild -> PDI/JSON -> gerendertes Bild');
foreach (['random' => $rnd, 'pattern' => imageRows(function ($x, $y) { return (($x >> 3) + ($y >> 2)) % 3 ? '1' : '0'; })] as $label => $img) {
    $project = ImageImport::buildProject($img, 'hero');
    $parsedSheet = PdiParser::parse($project['pdi']);
    $meta = json_decode($project['json'], true);
    $tiles = FrameComposer::sliceTiles($parsedSheet, $meta['tileCount']);
    $rendered = FrameComposer::compose($tiles, $meta['frames'][0]);
    check($rendered === $img, "$label: gerendertes Bild == Eingabe (SC-004)");
    check($meta['name'] === 'hero' && $meta['tileCount'] === $project['tileCount'], "$label: Name und tileCount im JSON");
}

// ── FrameComposer: Ebenen + Alpha ─────────────────────────────────────────────

section('FrameComposer: v1.1-Ebenen, Position 0 und Transparenz');
// Sheet: Tile1 weiß, Tile2 schwarz, Tile3 = linke Hälfte schwarz/deckend, rechte Hälfte transparent
$c = []; $a = [];
for ($y = 0; $y < 16; $y++) {
    $c[] = str_repeat('1', 16) . str_repeat('0', 16) . str_repeat('0', 8) . str_repeat('1', 8);
    $a[] = str_repeat('1', 32) . str_repeat('1', 8) . str_repeat('0', 8);
}
$tiles3 = FrameComposer::sliceTiles(PdiParser::parse(PdiEncoder::encode($c, $a)), 3);
check($tiles3['alpha'][1] === null && $tiles3['alpha'][3] !== null, 'nur Tile 3 trägt Alpha');
$base = array_fill(0, 375, 2);           // Ebene 1: alles schwarz
$upper = array_fill(0, 375, 0);          // Ebene 2: leer ...
$upper[0] = 1;                           // ... Zelle 0 weiß (deckend)
$upper[1] = 3;                           // ... Zelle 1 halb transparent
$frame = ['frameIndex' => 0, 'duration' => 100, 'layers' => [
    ['layerIndex' => 0, 'positions' => $base, 'visible' => true],
    ['layerIndex' => 1, 'positions' => $upper, 'visible' => true],
]];
$r = FrameComposer::compose($tiles3, $frame);
check($r[0][0] === '1' && $r[0][15] === '1', 'Zelle 0: weißes Tile der oberen Ebene deckt');
check($r[0][16] === '0' && $r[0][31] === '0', 'Zelle 1: transparente Hälfte zeigt schwarze Basis');
check($r[0][40] === '0', 'Zelle 2: Position 0 lässt Basis durchscheinen');
$frame['layers'][1]['visible'] = false;
$r = FrameComposer::compose($tiles3, $frame);
check($r[0][0] === '0', 'unsichtbare Ebene wird nicht gezeichnet');
$flat = FrameComposer::compose($tiles3, array_fill(0, 375, 2));
check($flat[239][399] === '0', 'v1.0 (flaches Array) wird weiterhin komponiert');
$bad = FrameComposer::compose($tiles3, array_fill(0, 375, 99));
check($bad[0][0] === '1', 'ungültiger Index auf Ebene 1 -> weiß');

// ── Spec 013: Tile-Reihenfolge des Sheets bleibt beim Rendern erhalten ───────

section('Spec 013: umgeordnetes Sheet rendert pixelgleich, Reihenfolge bleibt (FR-015)');
// Tile 3 = linke Hälfte schwarz, Tile 4 = obere Hälfte schwarz.
$tileRows = function (string $kind): array {
    $rows = [];
    for ($y = 0; $y < 16; $y++) {
        if ($kind === 'white') { $rows[] = str_repeat('1', 16); }
        elseif ($kind === 'black') { $rows[] = str_repeat('0', 16); }
        elseif ($kind === 'left') { $rows[] = str_repeat('0', 8) . str_repeat('1', 8); }
        else { $rows[] = $y < 8 ? str_repeat('0', 16) : str_repeat('1', 16); }
    }
    return $rows;
};
$sheetOf = function (array $kinds) use ($tileRows): array {
    $parts = array_map($tileRows, $kinds);
    $rows = [];
    for ($y = 0; $y < 16; $y++) {
        $line = '';
        foreach ($parts as $p) { $line .= $p[$y]; }
        $rows[] = $line;
    }
    return $rows;
};
$origPdi = PdiEncoder::encode($sheetOf(['white', 'black', 'left', 'top']));
$swapPdi = PdiEncoder::encode($sheetOf(['white', 'black', 'top', 'left']));
$origTiles = FrameComposer::sliceTiles(PdiParser::parse($origPdi), 4);
$swapTiles = FrameComposer::sliceTiles(PdiParser::parse($swapPdi), 4);
check($swapTiles['color'][3] === $origTiles['color'][4] && $swapTiles['color'][4] === $origTiles['color'][3],
    'sliceTiles liefert Tile n aus Sheet-Zelle n (keine Umsortierung)');
$posOrig = array_fill(0, 375, 1); $posOrig[0] = 3; $posOrig[1] = 4;
$posSwap = array_fill(0, 375, 1); $posSwap[0] = 4; $posSwap[1] = 3;
$mk = function ($pos) { return ['frameIndex' => 0, 'duration' => 100, 'layers' => [
    ['layerIndex' => 0, 'positions' => $pos, 'visible' => true]]]; };
check(FrameComposer::compose($origTiles, $mk($posOrig)) === FrameComposer::compose($swapTiles, $mk($posSwap)),
    'umgeordnetes Sheet + umnummerierte Positionen rendern pixelgleich');
check(SyncApi::projectHash($origPdi, json_encode($posOrig)) !== SyncApi::projectHash($swapPdi, json_encode($posSwap)),
    'Umordnen ändert den Inhalts-Hash (gewollt, Spec 013)');

// ── Validierung v1.0 / v1.1 ───────────────────────────────────────────────────

section('Validation: frames.json v1.0 und v1.1 (FR-015)');
$v10 = ['version' => 1, 'name' => 'a', 'gridWidth' => 25, 'gridHeight' => 15, 'tileCount' => 3, 'frames' => [array_fill(0, 375, 1)]];
check(Validation::validateFramesJsonSchema($v10)['valid'], 'v1.0 gültig');
$v11 = ['version' => '1.1', 'name' => 'a', 'gridWidth' => 25, 'gridHeight' => 15, 'tileCount' => 3, 'frames' => [
    ['frameIndex' => 0, 'duration' => 100, 'layers' => [
        ['layerIndex' => 0, 'name' => 'Layer 1', 'positions' => array_fill(0, 375, 1), 'visible' => true],
        ['layerIndex' => 1, 'name' => 'Layer 2', 'positions' => array_fill(0, 375, 0), 'visible' => true],
    ]],
]];
check(Validation::validateFramesJsonSchema($v11)['valid'], 'v1.1 mit 2 Ebenen (Position 0 oben) gültig');
$bad = $v11; $bad['frames'][0]['layers'][0]['positions'][5] = 0;
check(!Validation::validateFramesJsonSchema($bad)['valid'], 'Position 0 auf Ebene 1 ungültig');
$bad = $v11; $bad['frames'][0]['layers'][] = $v11['frames'][0]['layers'][1]; $bad['frames'][0]['layers'][] = $v11['frames'][0]['layers'][1];
check(!Validation::validateFramesJsonSchema($bad)['valid'], '4 Ebenen ungültig');
$bad = $v11; $bad['frames'][0]['layers'][1]['positions'] = [1, 2];
check(!Validation::validateFramesJsonSchema($bad)['valid'], 'falsche Positionsanzahl ungültig');
$bad = $v11; $bad['frames'][0]['layers'][1]['positions'][0] = 4;
check(!Validation::validateFramesJsonSchema($bad)['valid'], 'Index > tileCount ungültig');
$file = "$tmpDir/frames.json";
file_put_contents($file, json_encode($v11));
check(Validation::validateJsonFile($file)['valid'] === true, 'validateJsonFile akzeptiert v1.1 (Objekt-Frames, Upload vom Gerät)');
file_put_contents($file, json_encode($v10));
check(Validation::validateJsonFile($file)['valid'] === true, 'validateJsonFile akzeptiert v1.0 weiterhin');

// ── ImageImport: Name, PNG-Prüfung, Dekodierung ───────────────────────────────

section('ImageImport::sanitizeName (wie ImageStore.sanitizeName)');
check(ImageImport::sanitizeName('Mein Bild!') === 'mein-bild', '"Mein Bild!" -> mein-bild');
check(ImageImport::sanitizeName('--Hallo__Welt--') === 'hallo-welt', 'Mehrfach-/Rand-Striche entfernt');
check(ImageImport::sanitizeName('Über') === 'ber', 'Nicht-ASCII entfällt');
check(ImageImport::sanitizeName('???') === 'import', 'leer -> import');
check(strlen(ImageImport::sanitizeName(str_repeat('a', 100))) === 48, 'max. 48 Zeichen');
check(ImageImport::sanitizeName('../../etc') === 'etc', 'Pfadzeichen entfernt');

$gd = function_exists('imagecreatetruecolor');
check($gd, 'GD verfügbar (Voraussetzung wie Spec 005)');
$yes = function () { return true; };
$fileEntry = function (string $path) {
    return ['tmp_name' => $path, 'name' => basename($path), 'size' => filesize($path), 'error' => UPLOAD_ERR_OK];
};
if ($gd) {
    section('ImageImport::validatePngUpload (FR-017)');
    $img = imagecreatetruecolor(400, 240);
    $white = imagecolorallocate($img, 255, 255, 255);
    $black = imagecolorallocate($img, 0, 0, 0);
    $g127 = imagecolorallocate($img, 127, 127, 127);
    $g128 = imagecolorallocate($img, 128, 128, 128);
    imagefill($img, 0, 0, $white);
    imagefilledrectangle($img, 0, 0, 15, 15, $black);       // Zelle 0 schwarz
    imagesetpixel($img, 20, 0, $g127);                       // Luminanz 127 -> schwarz
    imagesetpixel($img, 21, 0, $g128);                       // Luminanz 128 -> weiß
    imagealphablending($img, false);
    imagesavealpha($img, true);
    imagesetpixel($img, 22, 0, imagecolorallocatealpha($img, 0, 0, 0, 127)); // transparent -> weiß
    $png = "$tmpDir/ok.png";
    imagepng($img, $png);
    imagedestroy($img);
    check(ImageImport::validatePngUpload($fileEntry($png), $yes)['valid'] === true, '400x240-PNG gültig');
    check(ImageImport::validatePngUpload($fileEntry($png), function () { return false; })['valid'] === false, 'nicht per HTTP hochgeladen -> abgelehnt');

    $wrong = imagecreatetruecolor(401, 240);
    imagepng($wrong, "$tmpDir/wrong.png");
    imagedestroy($wrong);
    $res = ImageImport::validatePngUpload($fileEntry("$tmpDir/wrong.png"), $yes);
    check($res['valid'] === false && $res['http_code'] === 400, '401x240 -> 400');

    $jpg = imagecreatetruecolor(400, 240);
    imagejpeg($jpg, "$tmpDir/photo.png");      // JPEG mit .png-Endung
    imagedestroy($jpg);
    check(ImageImport::validatePngUpload($fileEntry("$tmpDir/photo.png"), $yes)['valid'] === false, 'JPEG mit PNG-Endung -> abgelehnt (Signatur/MIME)');

    file_put_contents("$tmpDir/fake.png", "<?php echo 1; ?>");
    check(ImageImport::validatePngUpload($fileEntry("$tmpDir/fake.png"), $yes)['valid'] === false, 'PHP-Text als PNG -> abgelehnt');

    file_put_contents("$tmpDir/big.png", ImageImport::PNG_SIGNATURE . str_repeat("\0", 301 * 1024));
    $res = ImageImport::validatePngUpload($fileEntry("$tmpDir/big.png"), $yes);
    check($res['valid'] === false && $res['http_code'] === 413, '> 300 KB -> 413');

    section('ImageImport::decodeToRows (harte 1-Bit-Quantisierung)');
    $rows = ImageImport::decodeToRows($png);
    check(is_array($rows) && count($rows) === 240 && strlen($rows[0]) === 400, '240 Zeilen à 400');
    check($rows[0][0] === '0' && $rows[15][15] === '0' && $rows[16][16] === '1', 'schwarzes Rechteck erkannt');
    check($rows[0][20] === '0' && $rows[0][21] === '1', 'Luminanz 127 -> schwarz, 128 -> weiß');
    check($rows[0][22] === '1', 'transparentes Pixel -> weiß');

    section('ImageImport::handlePost (I-02) mit Fakes');
    $session = function ($t) { return $t === 'tok' ? ['uid' => 'pd-1'] : false; };
    $persisted = null;
    $deps = [
        'validateToken' => $session,
        'isUploaded' => $yes,
        'persistProject' => function ($uid, $baseId, $rows) use (&$persisted) {
            $persisted = [$uid, $baseId, $rows];
            $p = ImageImport::buildProject($rows, $baseId);
            return ['status' => 'success', 'image_id' => 'uuid-1', 'client_image_id' => $baseId,
                'tile_count' => $p['tileCount'], 'hash' => SyncApi::projectHash($p['pdi'], $p['json'])];
        },
    ];
    $files = ['image' => $fileEntry($png)];
    check(ImageImport::handlePost(['uid' => 'pd-1'], $files, null, $deps)['status'] === 401, 'ohne Token -> 401');
    check(ImageImport::handlePost(['uid' => 'pd-2', 'token' => 'tok'], $files, null, $deps)['status'] === 401, 'Token gehört anderer UID -> 401');
    check(ImageImport::handlePost(['uid' => 'pd-1', 'token' => 'tok'], [], null, $deps)['status'] === 400, 'ohne Datei -> 400');
    $bigFiles = ['image' => $fileEntry("$tmpDir/big.png")];
    check(ImageImport::handlePost(['uid' => 'pd-1', 'token' => 'tok'], $bigFiles, null, $deps)['status'] === 413, 'zu groß -> 413');
    check($persisted === null, 'abgelehnte Requests speichern nichts');
    $res = ImageImport::handlePost(['uid' => 'pd-1', 'token' => 'tok', 'name' => 'Mein Foto'], $files, null, $deps);
    check($res['status'] === 201 && $res['body']['client_image_id'] === 'mein-foto', 'gültiger Import -> 201, Name sanitisiert');
    check($persisted !== null && $persisted[0] === 'pd-1' && count($persisted[2]) === 240, 'persistProject bekommt UID und 1-Bit-Zeilen');
    check($res['body']['tile_count'] === 3, 'tile_count: weiß, schwarz + 1 Mischtile (Pixel 20-22 in Zelle 1)');
    $res = ImageImport::handlePost(['uid' => 'pd-1', 'name' => 'x'], $files, 'tok', $deps);
    check($res['status'] === 201, 'Token auch per X-Session-Token-Header');
    $limit = $deps;
    $limit['persistProject'] = function () { return ['status' => 'error', 'error' => 'Upload-Limit erreicht', 'http_code' => 403]; };
    check(ImageImport::handlePost(['uid' => 'pd-1', 'token' => 'tok'], $files, null, $limit)['status'] === 403, 'Upload-Limit -> 403');
}

// ── SyncApi (/sync/*) mit Fakes ───────────────────────────────────────────────

section('SyncApi::handle (contracts/sync-api.md)');
$uuidA = '11111111-1111-4111-8111-111111111111';
$uuidB = '22222222-2222-4222-8222-222222222222';
$store = [
    "/u/hero.pdi" => "Playdate IMG...hero",
    "/u/hero.json" => json_encode(['version' => '1.1', 'name' => 'hero', 'frames' => [1, 2, 3]]),
    "/u/old.pdi" => "Playdate IMG...old",
    "/u/old.json" => json_encode(['version' => 1, 'frames' => [1]]),
];
$images = [
    ['id' => $uuidA, 'client_image_id' => 'hero', 'pdi_path' => '/u/hero.pdi', 'json_path' => '/u/hero.json', 'uploaded_at' => '2026-11-01 10:00:00'],
    ['id' => $uuidB, 'client_image_id' => null, 'pdi_path' => '/u/old.pdi', 'json_path' => '/u/old.json', 'uploaded_at' => '2026-11-20 10:00:00'],
];
$deps = [
    'validateToken' => function ($t) { return $t === 'tok' ? ['uid' => 'pd-1'] : false; },
    'getAllImages' => function ($uid) use ($images) { return $uid === 'pd-1' ? $images : []; },
    'getImage' => function ($id, $uid) use ($images) {
        foreach ($images as $i) { if ($i['id'] === $id && $uid === 'pd-1') { return $i; } }
        return false;
    },
    'readFile' => function ($p) use ($store) { return $store[$p] ?? false; },
];
check(SyncApi::handle('GET', '/sync/images', null, $deps)['status'] === 401, 'ohne Token -> 401');
check(SyncApi::handle('GET', '/sync/images', 'bad', $deps)['status'] === 401, 'ungültiges Token -> 401');
check(SyncApi::handle('POST', '/sync/images', 'tok', $deps)['status'] === 405, 'POST -> 405');
check(SyncApi::handle('GET', '/sync/nope', 'tok', $deps)['status'] === 404, 'unbekannte Route -> 404');
$res = SyncApi::handle('GET', '/sync/images', 'tok', $deps);
$list = json_decode($res['body'], true);
// Spec 018: JSON mit Content-Length (sonst chunked bei keep-alive)
check(($res['headers']['Content-Length'] ?? null) === (string)strlen($res['body']), 'Liste: Content-Length = Body-Länge');
$err = SyncApi::handle('GET', '/sync/images', null, $deps);
check(($err['headers']['Content-Length'] ?? null) === (string)strlen($err['body']), 'Fehlerantwort: Content-Length gesetzt');
check($res['status'] === 200 && count($list['images']) === 2, 'Liste mit 2 Projekten');
check($list['images'][0]['id'] === $uuidB, 'sortiert nach last_edited absteigend');
$hero = $list['images'][1];
check($hero['name'] === 'hero' && $hero['client_image_id'] === 'hero' && $hero['frame_count'] === 3, 'Name, client_image_id, frame_count');
check($hero['hash'] === sha1($store['/u/hero.pdi'] . "\n" . $store['/u/hero.json']), 'hash = sha1(pdi + "\n" + json)');
check($list['images'][0]['client_image_id'] === null && $list['images'][0]['name'] === '22222222', 'ohne client_image_id/name: Kurz-ID als Name');
check(is_int($hero['last_edited']) && $hero['last_edited'] > 0, 'last_edited als Unix-Zeit');
$res = SyncApi::handle('GET', "/sync/sheet/$uuidA", 'tok', $deps);
check($res['status'] === 200 && $res['body'] === $store['/u/hero.pdi'] && $res['headers']['Content-Type'] === 'application/octet-stream', 'sheet: rohe Bytes, octet-stream');
check($res['headers']['Content-Length'] === (string)strlen($store['/u/hero.pdi']), 'sheet: Content-Length gesetzt');
$res = SyncApi::handle('GET', "/sync/frames/$uuidA", 'tok', $deps);
check($res['status'] === 200 && $res['body'] === $store['/u/hero.json'], 'frames: rohes JSON');
check(SyncApi::handle('GET', '/sync/sheet/not-a-uuid', 'tok', $deps)['status'] === 400, 'ungültige ID -> 400');
check(SyncApi::handle('GET', '/sync/sheet/../etc', 'tok', $deps)['status'] === 404, 'Pfad mit ../ -> 404 (keine Route)');
check(SyncApi::handle('GET', '/sync/sheet/33333333-3333-4333-8333-333333333333', 'tok', $deps)['status'] === 404, 'fremdes/unbekanntes Projekt -> 404');
$other = $deps;
$other['validateToken'] = function () { return ['uid' => 'pd-2']; };
check(SyncApi::handle('GET', "/sync/sheet/$uuidA", 'tok', $other)['status'] === 404, 'Projekt einer anderen UID -> 404');

// ── Assets (Spec 019) ─────────────────────────────────────────────────────────
// Jede von den Backend-Seiten referenzierte Datei unter assets/ muss im Repo
// liegen, und deploy.sh muss ihren assets/-Unterordner hochladen.
// Anlass: cropper.min.js/.css fehlten (Root-.gitignore "vendor/").

section('Assets: referenzierte Dateien liegen im Repo, deploy.sh lädt sie hoch');
$backendRoot = realpath(__DIR__ . '/..');

/** Dateien mit Endung aus $exts unter $dir (rekursiv), ohne $skip-Präfix */
function assetScanFiles(string $dir, array $exts, string $skip = ''): array {
    $out = [];
    if (!is_dir($dir)) {
        return $out;
    }
    $it = new RecursiveIteratorIterator(new RecursiveDirectoryIterator($dir, FilesystemIterator::SKIP_DOTS));
    foreach ($it as $f) {
        $p = $f->getPathname();
        if ($skip !== '' && strpos($p, $skip) === 0) {
            continue;
        }
        if (in_array(strtolower($f->getExtension()), $exts, true)) {
            $out[] = $p;
        }
    }
    sort($out);
    return $out;
}

/** Referenz → Pfad relativ zu backend/ oder null (extern, data:, ohne assets/) */
function assetResolve(string $ref, string $fromDir, string $root): ?string {
    $ref = trim($ref);
    if ($ref === '' || preg_match('#^(data:|https?:|//|mailto:|\#)#i', $ref) || strpos($ref, '<?') !== false) {
        return null;
    }
    $ref = preg_replace('/[?#].*$/', '', $ref);
    if ($ref === '') {
        return null;
    }
    if ($ref[0] === '/') {
        $path = $ref;
    } else {
        // relativ zur referenzierenden Datei (CSS-url) bzw. zum Webroot (Seiten)
        $rel = substr($fromDir, strlen($root));
        $path = $rel . '/' . $ref;
    }
    $parts = [];
    foreach (explode('/', $path) as $seg) {
        if ($seg === '' || $seg === '.') { continue; }
        if ($seg === '..') { array_pop($parts); continue; }
        $parts[] = $seg;
    }
    $norm = implode('/', $parts);
    return strpos($norm, 'assets/') === 0 ? $norm : null;
}

$assetRefs = []; // relpath => [Quelle, ...]
$pageFiles = array_merge(
    assetScanFiles("$backendRoot/public", ['php', 'html', 'htm', 'js']),
    assetScanFiles("$backendRoot/includes", ['php', 'html', 'htm', 'js']),
    assetScanFiles("$backendRoot/assets/js", ['js'])
);
foreach ($pageFiles as $file) {
    $src = file_get_contents($file);
    preg_match_all('/\b(?:src|href)\s*=\s*["\']([^"\']*assets\/[^"\']*)["\']/i', $src, $m);
    foreach ($m[1] as $ref) {
        $rel = assetResolve($ref, $backendRoot, $backendRoot);
        if ($rel !== null) {
            $assetRefs[$rel][] = substr($file, strlen($backendRoot) + 1);
        }
    }
}
foreach (assetScanFiles("$backendRoot/assets", ['css']) as $file) {
    preg_match_all('/url\(\s*["\']?([^"\')]+)["\']?\s*\)/i', file_get_contents($file), $m);
    foreach ($m[1] as $ref) {
        $rel = assetResolve($ref, dirname($file), $backendRoot);
        if ($rel !== null) {
            $assetRefs[$rel][] = substr($file, strlen($backendRoot) + 1);
        }
    }
}
ksort($assetRefs);

check(isset($assetRefs['assets/vendor/cropperjs-1.6.2/cropper.min.js'], $assetRefs['assets/vendor/cropperjs-1.6.2/cropper.min.css']),
    'Scanner findet die Cropper-Referenzen aus public/import.php');
foreach ($assetRefs as $rel => $from) {
    check(is_file("$backendRoot/$rel"), "$rel liegt im Repo (referenziert in " . implode(', ', array_unique($from)) . ')');
}

$deploy = (string)file_get_contents("$backendRoot/deploy.sh");
$assetDirs = [];
if (preg_match('/^ASSET_DIRS="([^"]*)"/m', $deploy, $m)) {
    $assetDirs = preg_split('/\s+/', trim($m[1]));
}
check($assetDirs !== [], 'deploy.sh definiert ASSET_DIRS');
check((bool)preg_match('/^mkdir -p [^\n]*\$ASSET_DIRS/m', $deploy), 'deploy.sh legt ASSET_DIRS per mkdir -p an');
check((bool)preg_match('#^\s+\./ "\$SSH_TARGET:\$REMOTE_TARGET/"$#m', $deploy), 'rsync lädt backend/ rekursiv hoch (./)');
check((bool)preg_match('/^mirror --reverse [^\n]* \. \.$/m', $deploy), 'lftp mirror lädt backend/ rekursiv hoch (. .)');
check(!preg_match('/exclude(?:-glob)?[= ][\'"]?[^\s\'"]*(assets|vendor)/i', $deploy), 'Upload schließt assets/ und vendor/ nicht aus');
$refDirs = [];
foreach (array_keys($assetRefs) as $rel) {
    $seg = explode('/', $rel);
    $refDirs[$seg[0] . '/' . $seg[1]] = true;
}
foreach (array_keys($refDirs) as $dir) {
    check(in_array($dir, $assetDirs, true), "deploy.sh ASSET_DIRS enthält $dir");
}

// Produktiv-Deploy läuft über .github/workflows/deploy-backend.yml: voller
// Checkout des Merge-Commits, dann backend/deploy.sh (lftp mirror . .).
$wf = (string)@file_get_contents("$backendRoot/../.github/workflows/deploy-backend.yml");
check($wf !== '', 'deploy-backend.yml vorhanden');
check((bool)preg_match('/uses:\s*actions\/checkout@/', $wf), 'Workflow checkt das Repo aus');
check(!preg_match('/sparse-checkout|filter:/i', $wf), 'Workflow-Checkout ohne sparse-checkout/filter (assets/ vollständig)');
check((bool)preg_match('/working-directory:\s*backend\b/', $wf) && strpos($wf, './deploy.sh') !== false, 'Workflow ruft backend/deploy.sh auf');
check(!preg_match('/(exclude|sparse|rm\s+-[a-z]*|git\s+rm)[^\n]*(assets|vendor)/i', $wf), 'Workflow entfernt/schließt assets/ bzw. vendor/ nicht aus');

// ── Spec 020: Ausschnitt außerhalb des Bildes, Füllfarbe, Parität ────────────
// Der Server bekommt die fertige 1-Bit-Vorschau als PNG (keine Crop-Koordinaten,
// keine Füllfarbe). Geprüft wird: Er liest bitgenau dieselben Pixel und zählt
// dieselben Tiles wie dither.js; Füllflächen werden zu den Basistiles 1/2.

/** 1-Bit-Zeilen als PNG schreiben, wie der Browser die Vorschau sendet (bitsToRgba + toBlob) */
function rowsToPng(array $rows, string $path): void {
    $img = imagecreatetruecolor(400, 240);
    $w = imagecolorallocate($img, 255, 255, 255);
    $b = imagecolorallocate($img, 0, 0, 0);
    foreach ($rows as $y => $row) {
        for ($x = 0; $x < 400; $x++) {
            imagesetpixel($img, $x, $y, $row[$x] === '1' ? $w : $b);
        }
    }
    imagepng($img, $path);
    imagedestroy($img);
}

/** Tile-Indizes der Spalten $cols (alle 15 Tile-Zeilen) */
function tileColumns(array $positions, array $cols): array {
    $out = [];
    for ($ty = 0; $ty < 15; $ty++) {
        foreach ($cols as $tx) { $out[] = $positions[$ty * 25 + $tx]; }
    }
    return array_values(array_unique($out));
}

if ($gd) {
    section('Spec 020: eingepasstes Hochformat, Füllung weiß/schwarz (ohne node)');
    foreach (['white' => '1', 'black' => '0'] as $fill => $bit) {
        // Bild 144x240 mittig (x 128..271, wie fitCrop contain bei 600x1000), Rest Füllfläche
        $rows = imageRows(function ($x, $y) use ($bit) {
            if ($x < 128 || $x >= 272) { return $bit; }
            return (($x * 7 + $y * 3) % 5) < 2 ? '0' : '1';
        });
        $path = "$tmpDir/fit-$fill.png";
        rowsToPng($rows, $path);
        check(ImageImport::validatePngUpload($fileEntry($path), $yes)['valid'] === true, "$fill: PNG gültig (400x240)");
        $decoded = ImageImport::decodeToRows($path);
        check($decoded === $rows, "$fill: Server liest bitgenau dasselbe Bild");
        $sliced = TileSlicer::slice($decoded);
        $want = $bit === '1' ? 1 : 2;
        check(tileColumns($sliced['positions'], range(0, 7)) === [$want] && tileColumns($sliced['positions'], range(17, 24)) === [$want],
            "$fill: Seitenflächen (je 8 Tile-Spalten) nur Basistile $want");
    }

    section('Spec 020: Parität Vorschau (dither.js) / Server');
    $node = trim((string)@shell_exec('command -v node 2>/dev/null'));
    $inCi = getenv('CI') === 'true';
    if ($node === '') {
        if ($inCi) {
            check(false, 'node in der CI verfügbar (Paritätstest Pflicht)');
        } else {
            echo "  SKIP node nicht gefunden — Paritätstest läuft in der CI\n";
        }
    } else {
        $out = [];
        $code = 1;
        exec(escapeshellarg($node) . ' ' . escapeshellarg(__DIR__ . '/dither_test.js') . ' --parity', $out, $code);
        $json = json_decode(implode("\n", $out), true);
        check($code === 0 && is_array($json) && count($json['cases'] ?? []) === 6, 'dither_test.js --parity liefert 6 Fälle');
        foreach (($json['cases'] ?? []) as $i => $c) {
            $path = "$tmpDir/parity-$i.png";
            rowsToPng($c['rows'], $path);
            $valid = ImageImport::validatePngUpload($fileEntry($path), $yes)['valid'] === true;
            $decoded = ImageImport::decodeToRows($path);
            $project = is_array($decoded) ? ImageImport::buildProject($decoded, 'paritaet') : null;
            check($valid && $decoded === $c['rows'], $c['name'] . ': Server liest bitgenau die Vorschau');
            check($project !== null && $project['tileCount'] === $c['tileCount'],
                $c['name'] . ': tileCount Server ' . ($project['tileCount'] ?? '-') . ' = Vorschau ' . $c['tileCount']);
            // Füllfläche: jede Zeile außerhalb [x0,x1)×[y0,y1) hat nur das Füllbit
            $bit = $c['fill'] === 'black' ? '0' : '1';
            $pure = true;
            foreach ($c['rows'] as $y => $row) {
                for ($x = 0; $x < 400; $x++) {
                    $inside = $y >= $c['y0'] && $y < $c['y1'] && $x >= $c['x0'] && $x < $c['x1'];
                    if (!$inside && $row[$x] !== $bit) { $pure = false; break 2; }
                }
            }
            check($pure && $c['x0'] <= $c['x1'] && ($c['x0'] > 0 || $c['y0'] > 0 || $c['x1'] < 400 || $c['y1'] < 240),
                $c['name'] . ': Ausschnitt außerhalb des Bildes, Füllfläche rein ' . $c['fill']);
        }
    }
}

// ── Ergebnis ──────────────────────────────────────────────────────────────────

array_map('unlink', glob("$tmpDir/*") ?: []);
@rmdir($tmpDir);

echo "\n";
if ($failures) {
    echo count($failures) . " TEST(S) FEHLGESCHLAGEN:\n";
    foreach ($failures as $f) { echo "  - $f\n"; }
    exit(1);
}
echo "ALLE BACKEND-TESTS BESTANDEN\n";
