<?php
// File: config/database.php
declare(strict_types=1);

// Memanfaatkan fungsi muatEnv bawaan SIPERKA dari middleware
require_once dirname(__DIR__) . '/api/middleware.php';
muatEnv(dirname(__DIR__));

function envRequired(string $key): string {
    $value = ambilNilaiEnv($key);
    if ($value === '') {
        throw new RuntimeException("Konfigurasi {$key} belum diisi pada .env");
    }
    return $value;
}

function db(): PDO {
    static $pdo = null;
    if ($pdo instanceof PDO) return $pdo;

    $host = envRequired('DB_HOST');
    $name = envRequired('DB_NAME');
    $user = envRequired('DB_USER');
    
    // DB_PASS boleh kosong pada instalasi lokal, tetapi wajib didefinisikan
    if (!array_key_exists('DB_PASS', $_ENV) && getenv('DB_PASS') === false) {
        throw new RuntimeException('Konfigurasi DB_PASS belum didefinisikan pada .env');
    }
    $pass = ambilNilaiEnv('DB_PASS');

    $dsn = "mysql:host={$host};dbname={$name};charset=utf8mb4";

    $pdo = new PDO($dsn, $user, $pass, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES => false,
        PDO::ATTR_TIMEOUT => 5, // detik; cegah request menggantung saat MySQL tidak tersedia
    ]);
    // Standar waktu aplikasi: Asia/Makassar (WITA, UTC+8, tanpa DST) - sama dengan
    // date_default_timezone_set() di api/helpers.php, sehingga CURRENT_TIMESTAMP,
    // NOW() dan tanggal "hari ini" di PHP selalu konsisten.
    $pdo->exec("SET time_zone = '+08:00'");
    
    return $pdo;
}