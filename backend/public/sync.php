<?php
/**
 * Hans Dither Backend - Front-Controller der Geräte-Sync-API (Spec 012)
 *
 * GET /sync/images, /sync/sheet/{id}, /sync/frames/{id} — Logik und
 * Statuscodes in includes/sync_api.php (contracts/sync-api.md).
 */

require_once __DIR__ . '/../includes/config.php';
require_once __DIR__ . '/../includes/database.php';
require_once __DIR__ . '/../includes/auth.php';
require_once __DIR__ . '/../includes/upload_handler.php';
require_once __DIR__ . '/../includes/sync_api.php';

$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH);
$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$token = $_SERVER['HTTP_X_SESSION_TOKEN'] ?? null;

$response = SyncApi::handle($method, (string)$path, $token, [
    'validateToken' => function (string $t) { return Auth::validateToken($t); },
    'getAllImages' => function (string $uid) { return UploadHandler::getAllImages($uid); },
    'getImage' => function (string $id, string $uid) { return UploadHandler::getImage($id, $uid); },
    'readFile' => function (string $file) {
        return is_file($file) ? file_get_contents($file) : false;
    },
]);

http_response_code($response['status']);
foreach ($response['headers'] as $name => $value) {
    if ($name === 'Content-Length' && SyncApi::mayCompress()) {
        continue; // Spec 018: Länge wäre nach PHP-Kompression falsch
    }
    header($name . ': ' . $value);
}
echo $response['body'];
