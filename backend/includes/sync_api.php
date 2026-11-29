<?php
/**
 * Hans Dither Backend - Geräte-Sync-API (Spec 012, contracts/sync-api.md)
 *
 * Maschinen-Endpunkte für den Download aufs Playdate:
 *   GET /sync/images        Projektliste der angemeldeten UID inkl. Hash
 *   GET /sync/sheet/{id}    rohes sheet.pdi
 *   GET /sync/frames/{id}   rohes frames.json
 * Anmeldung nur per Header X-Session-Token. Getrennt von /download/* (Web,
 * Spec 009: PDI-Download für Menschen bleibt entfernt, 410).
 *
 * Die Logik ist von DB/HTTP entkoppelt: handle() bekommt alle Zugriffe als
 * Callables und liefert Status, Header und Body — so ohne Datenbank testbar
 * (backend/tests/run_tests.php). public/sync.php verdrahtet die echten
 * Abhängigkeiten.
 */

class SyncApi {

    const UUID_REGEX = '/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i';

    /**
     * Inhalts-Hash eines Projekts (research.md R8): SHA-1 über PDI + JSON.
     */
    public static function projectHash(string $pdiBytes, string $jsonBytes): string {
        return sha1($pdiBytes . "\n" . $jsonBytes);
    }

    /**
     * Listeneintrag für das Gerät (contracts/sync-api.md S-01).
     *
     * @param array $image DB-Zeile (id, client_image_id, uploaded_at, …)
     */
    public static function listEntry(array $image, string $pdiBytes, string $jsonBytes): array {
        $meta = json_decode($jsonBytes, true);
        $clientId = $image['client_image_id'] ?? null;
        $name = (is_array($meta) && isset($meta['name']) && is_string($meta['name']) && $meta['name'] !== '')
            ? $meta['name']
            : ($clientId ?? substr((string)$image['id'], 0, 8));
        $frameCount = (is_array($meta) && isset($meta['frames']) && is_array($meta['frames'])) ? count($meta['frames']) : 0;
        $lastEdited = isset($image['uploaded_at']) ? strtotime((string)$image['uploaded_at']) : false;
        return [
            'id' => $image['id'],
            'client_image_id' => $clientId,
            'name' => $name,
            'frame_count' => $frameCount,
            'hash' => self::projectHash($pdiBytes, $jsonBytes),
            'last_edited' => $lastEdited === false ? 0 : $lastEdited,
        ];
    }

    /**
     * Spec 018: JSON immer mit Content-Length. Ohne Länge antwortet Apache auf
     * keep-alive-Anfragen chunked; das Playdate-SDK erkennt das Antwortende
     * dann erst beim Timeout (specs/018-sync-sichtbar-debug/research.md R1).
     */
    private static function json(int $status, array $body): array {
        $encoded = json_encode($body);
        return [
            'status' => $status,
            'headers' => ['Content-Type' => 'application/json', 'Content-Length' => (string)strlen($encoded)],
            'body' => $encoded,
        ];
    }

    /**
     * Spec 018: Content-Length nur senden, wenn PHP die Ausgabe nicht selbst
     * komprimiert (sonst wäre die Länge falsch). mod_deflate entfernt die
     * Länge beim Komprimieren selbst.
     */
    public static function mayCompress(): bool {
        $z = ini_get('zlib.output_compression');
        return $z !== false && $z !== '' && $z !== '0' && strtolower((string)$z) !== 'off';
    }

    /** Spec 018: JSON-Antwort mit Content-Length ausgeben (Login, Pair, Upload). */
    public static function emitJson(string $encoded): void {
        if (!self::mayCompress()) {
            header('Content-Length: ' . strlen($encoded));
        }
        echo $encoded;
    }

    /**
     * Bearbeitet einen /sync-Request.
     *
     * @param array $deps 'validateToken' fn(string): array|false (Session mit 'uid'),
     *                    'getAllImages' fn(string uid): array,
     *                    'getImage' fn(string id, string uid): array|false,
     *                    'readFile' fn(string path): string|false
     * @return array ['status' => int, 'headers' => array, 'body' => string]
     */
    public static function handle(string $method, string $path, ?string $token, array $deps): array {
        $parts = explode('/', trim($path, '/'));
        if (($parts[0] ?? '') !== 'sync' || count($parts) < 2 || count($parts) > 3) {
            return self::json(404, ['error' => 'Route nicht gefunden']);
        }
        if ($method !== 'GET') {
            return self::json(405, ['error' => 'Nur GET erlaubt']);
        }
        if ($token === null || $token === '') {
            return self::json(401, ['error' => 'Token erforderlich']);
        }
        $session = $deps['validateToken']($token);
        if (!$session || empty($session['uid'])) {
            return self::json(401, ['error' => 'Ungültiges Token']);
        }
        $uid = $session['uid'];
        $kind = $parts[1];

        if ($kind === 'images' && count($parts) === 2) {
            $entries = [];
            foreach ($deps['getAllImages']($uid) as $image) {
                $pdi = $deps['readFile']($image['pdi_path']);
                $json = $deps['readFile']($image['json_path']);
                if ($pdi === false || $json === false) {
                    continue; // unvollständiges Projekt nicht anbieten
                }
                $entries[] = self::listEntry($image, $pdi, $json);
            }
            usort($entries, function ($a, $b) {
                return $b['last_edited'] <=> $a['last_edited'];
            });
            return self::json(200, ['status' => 'success', 'images' => $entries]);
        }

        if (($kind === 'sheet' || $kind === 'frames') && count($parts) === 3) {
            $id = $parts[2];
            if (!preg_match(self::UUID_REGEX, $id)) {
                return self::json(400, ['error' => 'Ungültige Image-ID']);
            }
            $image = $deps['getImage']($id, $uid);
            if (!$image) {
                return self::json(404, ['error' => 'Image nicht gefunden oder keine Berechtigung']);
            }
            $file = $kind === 'sheet' ? $image['pdi_path'] : $image['json_path'];
            $bytes = $deps['readFile']($file);
            if ($bytes === false) {
                return self::json(404, ['error' => 'Datei nicht gefunden']);
            }
            return [
                'status' => 200,
                'headers' => [
                    'Content-Type' => $kind === 'sheet' ? 'application/octet-stream' : 'application/json',
                    'Content-Length' => (string)strlen($bytes),
                    'Cache-Control' => 'no-cache, must-revalidate',
                ],
                'body' => $bytes,
            ];
        }

        return self::json(404, ['error' => 'Route nicht gefunden']);
    }
}
