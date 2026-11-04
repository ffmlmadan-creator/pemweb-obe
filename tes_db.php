<?php
require_once __DIR__ . '/config/database.php';
try {
    $koneksi = db();
    echo "<h1>Koneksi PDO SIPERKA Berhasil! Terhubung ke database: " . $_ENV['DB_NAME'] . "</h1>";
} catch (Exception $e) {
    echo "Gagal: " . $e->getMessage();
}