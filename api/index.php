<?php
declare(strict_types=1);

require_once __DIR__ . '/middleware.php';

muatEnv(dirname(__DIR__));
siapkanHeaderJson();
pastikanMethodDiizinkan(['GET']);

http_response_code(200);
echo json_encode([
    'service' => $_ENV['APP_NAME'] ?? 'SIPERKA UBT REST API',
    'environment' => $_ENV['APP_ENV'] ?? 'local',
    'php_version' => PHP_VERSION,
    'endpoints' => [
        'health' => '/pemweb-obe/api/health.php',
        'alats' => '/pemweb-obe/api/alats.php'
    ]
], JSON_UNESCAPED_UNICODE);
exit;