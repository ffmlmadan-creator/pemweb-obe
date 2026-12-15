<?php
/**
 * Worker untuk tests/uji_paralel.sh - menerbitkan kode inventaris dari satu
 * koneksi database. Banyak worker dijalankan bersamaan untuk menguji race.
 *
 *   TEST_DB_NAME=siperka_api_test php tests/uji_paralel_worker.php <jumlah> <normal|campur>
 *
 * Mode "campur": setiap percobaan genap sengaja dibuat gagal di database
 * (kategori di luar ENUM) untuk memastikan kegagalan transaksi tidak
 * menghabiskan / menggandakan nomor.
 * Output stdout: satu kode per baris untuk setiap INSERT yang berhasil.
 */
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    exit;
}
require_once dirname(__DIR__) . '/vendor/autoload.php';

use Siperka\Repositories\AlatRepository;

$db = getenv('TEST_DB_NAME') ?: '';
if ($db === '' || $db === 'pemweb_obe' || !str_contains($db, 'test')) {
    fwrite(STDERR, "TOLAK: TEST_DB_NAME harus database uji\n");
    exit(2);
}
$jumlah = (int) ($argv[1] ?? 10);
$mode = $argv[2] ?? 'normal';

$pdo = new PDO("mysql:host=127.0.0.1;dbname={$db};charset=utf8mb4", 'root', '', [
    PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
    PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
    PDO::ATTR_EMULATE_PREPARES => false,
]);
$repo = new AlatRepository($pdo);

for ($i = 1; $i <= $jumlah; $i++) {
    $gagalSengaja = $mode === 'campur' && $i % 2 === 0;
    $data = ['nama' => 'PARALEL-UJI', 'kategori' => $gagalSengaja ? 'Mebel' : 'Komputer',
             'jumlah' => 1, 'kondisi' => 'Baik', 'lokasi' => 'Uji paralel'];
    try {
        echo $repo->buat($data)['kode_inventaris'], PHP_EOL;
    } catch (PDOException $e) {
        // kegagalan yang disengaja (1265) dicatat terpisah; selain itu = kegagalan nyata
        fwrite(STDERR, ($gagalSengaja && ($e->errorInfo[1] ?? 0) === 1265 ? 'GAGAL_SENGAJA' : 'ERROR ' . $e->getMessage()) . PHP_EOL);
    }
}
