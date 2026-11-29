<?php
/**
 * Hans Dither Backend - Bild-Import (Spec 012, contracts/import-api.md)
 *
 * GET  /import  Seite: Foto wählen → Ausschnitt 5:3 (Cropper.js) → Dithering
 *               mit Live-Vorschau 400×240 (assets/js/dither.js) → Speichern
 * POST /import  nimmt das geditherte PNG an; Zerlegen, Dedup, PDI und
 *               frames.json entstehen verbindlich auf dem Server
 *               (includes/image_import.php, research.md R5)
 * Löst Tools/Importer (Pulp, 8×8) ab (research.md R4).
 */

require_once __DIR__ . '/../includes/config.php';
require_once __DIR__ . '/../includes/database.php';
require_once __DIR__ . '/../includes/auth.php';
require_once __DIR__ . '/../includes/upload_handler.php';
require_once __DIR__ . '/../includes/image_import.php';

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';

if ($method === 'POST') {
    $response = ImageImport::handlePost($_POST, $_FILES, $_SERVER['HTTP_X_SESSION_TOKEN'] ?? null, [
        'validateToken' => function (string $t) { return Auth::validateToken($t); },
        'persistProject' => function (string $uid, string $baseId, array $rows) {
            return UploadHandler::persistImport($uid, $baseId, $rows);
        },
    ]);
    header('Content-Type: application/json');
    http_response_code($response['status']);
    echo json_encode($response['body']);
    exit;
}

if ($method !== 'GET') {
    header('Content-Type: application/json');
    http_response_code(405);
    echo json_encode(['error' => 'Nur GET/POST erlaubt']);
    exit;
}

// Anmeldung wie /images (index.php handleImagesRequest)
$uid = trim($_GET['uid'] ?? '');
$token = $_SERVER['HTTP_X_SESSION_TOKEN'] ?? ($_GET['token'] ?? ($_COOKIE['session_token'] ?? ''));
$session = ($uid !== '' && $token !== '') ? Auth::validateToken($token) : false;
if (!$session || $session['uid'] !== $uid) {
    header('Location: ' . ($uid !== '' && Auth::isValidUid($uid) ? '/login?uid=' . urlencode($uid) : '/'));
    exit;
}
$imagesUrl = '/images?uid=' . urlencode($uid) . '&token=' . urlencode($token);
?>
<!DOCTYPE html>
<html lang="de">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Hans Dither - Bild importieren</title>
    <link rel="stylesheet" href="/assets/css/style.css">
    <link rel="stylesheet" href="/assets/vendor/cropperjs-1.6.2/cropper.min.css">
</head>
<body>
    <div class="container import-page"
         data-uid="<?php echo htmlspecialchars($uid); ?>"
         data-token="<?php echo htmlspecialchars($token); ?>"
         data-images-url="<?php echo htmlspecialchars($imagesUrl); ?>">
        <h1>Bild importieren</h1>
        <p>Wähle ein Foto, lege den Ausschnitt fest und probiere ein Dithering-Verfahren. Gespeichert wird ein Hans-Dither-Projekt (400×240, 1 Bit, eindeutige 16×16-Tiles), das du auf dem Playdate mit der Kurbel <strong>rückwärts</strong> (gegen den Uhrzeigersinn, zwei Umdrehungen) herunterlädst.</p>
        <p><a href="<?php echo htmlspecialchars($imagesUrl); ?>">Zurück zu meinen Projekten</a></p>

        <div id="import-error" class="error" hidden></div>

        <div class="form">
            <label for="import-file">1. Bild wählen</label>
            <input type="file" id="import-file" accept="image/*">
        </div>

        <div id="import-editor" hidden>
            <h2>2. Ausschnitt (5:3) — ziehen zum Verschieben, Scrollen/Zwei-Finger zum Zoomen</h2>
            <div class="crop-area"><img id="import-source" alt="Ausgangsbild"></div>
            <div class="crop-controls">
                <button type="button" data-fit="contain" title="Ganzes Bild im Rahmen">Einpassen</button>
                <button type="button" data-fit="cover" title="Rahmen ganz mit Bild füllen">Füllen</button>
                <button type="button" data-fit="reset" title="Startansicht, Füllfarbe Weiß">Zurücksetzen</button>
                <span class="fill-choice">Füllfarbe
                    <label><input type="radio" name="import-fill" value="white" checked> Weiß</label>
                    <label><input type="radio" name="import-fill" value="black"> Schwarz</label>
                </span>
            </div>
            <p class="crop-hint">Leere Fläche neben dem Bild (nach „Einpassen“ oder weitem Herauszoomen) wird rein in der Füllfarbe gespeichert.</p>

            <h2>3. Dithering</h2>
            <div class="dither-controls">
                <label>Verfahren
                    <select id="dither-method">
                        <option value="floyd-steinberg">Floyd–Steinberg</option>
                        <option value="atkinson" selected>Atkinson</option>
                        <option value="bayer4">Bayer 4×4</option>
                        <option value="bayer8">Bayer 8×8</option>
                        <option value="threshold">Schwelle</option>
                    </select>
                </label>
                <label>Helligkeit <input type="range" id="dither-brightness" min="-100" max="100" value="0"></label>
                <label>Kontrast <input type="range" id="dither-contrast" min="-100" max="100" value="0"></label>
                <label><input type="checkbox" id="dither-invert"> invertieren</label>
            </div>

            <div class="preview-wrap">
                <canvas id="dither-preview" width="400" height="240"></canvas>
            </div>
            <p class="tile-info"><span id="tile-count">–</span> eindeutige Tiles (inkl. Weiß/Schwarz). Weniger Tiles = ruhigeres Bild, leichter auf dem Gerät nachzubearbeiten.</p>

            <h2>4. Speichern</h2>
            <div class="form">
                <label for="import-name">Name (a–z, 0–9, „-“)</label>
                <input type="text" id="import-name" maxlength="48" placeholder="mein-bild" required>
                <button type="button" id="import-save">Als Projekt speichern</button>
            </div>
        </div>
    </div>
    <script src="/assets/vendor/cropperjs-1.6.2/cropper.min.js"></script>
    <script src="/assets/js/dither.js"></script>
    <script src="/assets/js/import.js"></script>
</body>
</html>
