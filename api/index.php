<?php
/**
 * SIPERKA - indeks API (GET /api/): hanya nama layanan.
 * Daftar endpoint lengkap: docs/api.md.
 */
declare(strict_types=1);

require_once __DIR__ . '/middleware.php';

muatEnv(dirname(__DIR__));
siapkanHeaderJson();
pastikanMethodDiizinkan(['GET']);

http_response_code(200);
echo json_encode([
    'service' => $_ENV['APP_NAME'] ?? 'SIPERKA UBT REST API',
    // Versi PHP, environment, dan path server sengaja tidak ditampilkan.
], JSON_UNESCAPED_UNICODE);
exit;