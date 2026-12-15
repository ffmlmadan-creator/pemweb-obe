<?php
/**
 * Respons JSON 404 untuk URL /api/... yang tidak ada (dipanggil via api/.htaccess),
 * menggantikan halaman HTML bawaan Apache.
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

kirimJson(404, ['error' => 'Endpoint tidak ditemukan']);
