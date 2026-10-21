<?php
declare(strict_types=1);

require_once __DIR__ . '/middleware.php';

muatEnv(dirname(__DIR__));
siapkanHeaderJson();

$method = pastikanMethodDiizinkan(['GET', 'POST']);

if ($method === 'GET') {
    http_response_code(200);
    echo json_encode([
        'data' => [
            ['id' => 1, 'nama' => 'Router', 'jumlah' => 4],
            ['id' => 2, 'nama' => 'Multimeter', 'jumlah' => 6],
            ['id' => 3, 'nama' => 'Proyektor LCD Epson', 'jumlah' => 4],
            ['id' => 4, 'nama' => 'AC Split Daikin 2 PK', 'jumlah' => 6]
        ]
    ], JSON_UNESCAPED_UNICODE);
    exit;
}

if ($method === 'POST') {
    pastikanRequestJson();

    $rawBody = file_get_contents('php://input');
    try {
        $payload = json_decode(
            $rawBody !== false ? $rawBody : '',
            true,
            512,
            JSON_THROW_ON_ERROR
        );
    } catch (JsonException $e) {
        http_response_code(400);
        echo json_encode(['error' => 'Format JSON tidak valid'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    if (!is_array($payload) || array_is_list($payload)) {
        http_response_code(400);
        echo json_encode(['error' => 'Body JSON harus berupa object'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $nama = trim((string)($payload['nama'] ?? ''));
    $jumlah = filter_var($payload['jumlah'] ?? null, FILTER_VALIDATE_INT);
    $panjangNama = function_exists('mb_strlen') ? mb_strlen($nama, 'UTF-8') : strlen($nama);

    if ($panjangNama > 100) {
        http_response_code(422);
        echo json_encode(['error' => 'Nama maksimal 100 karakter'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    if ($nama === '' || $jumlah === false || $jumlah < 0) {
        http_response_code(422);
        echo json_encode(['error' => 'Data tidak valid'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    http_response_code(201);
    echo json_encode([
        'message' => 'Data diterima',
        'data' => compact('nama', 'jumlah')
    ], JSON_UNESCAPED_UNICODE);
    exit;
}