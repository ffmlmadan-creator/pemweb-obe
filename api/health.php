<?php
declare(strict_types=1);

require_once __DIR__ . '/middleware.php';

muatEnv(dirname(__DIR__));
siapkanHeaderJson();
pastikanMethodDiizinkan(['GET']);

http_response_code(200);
echo json_encode(['status' => 'ok'], JSON_UNESCAPED_UNICODE);
exit;