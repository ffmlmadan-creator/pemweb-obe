<?php
/**
 * Worker untuk tests/uji_idempotensi.sh: mengirim laporan dengan Idempotency-Key
 * yang SAMA dari koneksi database terpisah, mulai pada waktu yang sama.
 *
 *   TEST_DB_NAME=siperka_api_test php tests/uji_idempotensi_worker.php <kunci> <mulai_unix_ms>
 * Output: "BARU <id>" bila worker ini yang membuat laporan,
 *         "ULANG <id>" bila key sudah dipakai worker lain (hasilnya dipakai ulang).
 */
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    exit;
}
require_once dirname(__DIR__) . '/vendor/autoload.php';
date_default_timezone_set('Asia/Makassar');

use Siperka\Exceptions\KunciIdempotensiTerpakai;
use Siperka\Repositories\LaporanRepository;

$db = getenv('TEST_DB_NAME') ?: '';
if ($db === '' || $db === 'pemweb_obe' || !str_contains($db, 'test')) {
    fwrite(STDERR, "TOLAK: TEST_DB_NAME harus database uji\n");
    exit(2);
}
[$kunci, $mulaiMs] = [$argv[1] ?? '', (int) ($argv[2] ?? 0)];

$pdo = new PDO("mysql:host=127.0.0.1;dbname={$db};charset=utf8mb4", 'root', '', [
    PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
    PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
    PDO::ATTR_EMULATE_PREPARES => false,
]);
$pdo->exec("SET time_zone = '+08:00'");
$repo = new LaporanRepository($pdo);

$data = [
    'alat_id' => null, 'nama_pelapor' => 'UJI PARALEL KEY', 'identitas_nomor' => '2440302001',
    'email_pelapor' => 'paralel@uji.invalid', 'kategori_fasilitas' => 'jaringan', 'tingkat_urgensi' => 'tinggi',
    'jumlah_fasilitas' => 1, 'lokasi_gedung' => 'Lab Uji', 'tanggal_ditemukan' => date('Y-m-d'),
    'deskripsi_laporan' => 'Uji idempotensi paralel', 'bukti_kerusakan' => null,
];
$idem = ['kunci_hash' => hash('sha256', $kunci), 'sidik_payload' => hash('sha256', 'sidik-paralel')];

// Tunggu hingga waktu mulai bersama
while ((int) (microtime(true) * 1000) < $mulaiMs) {
    usleep(1000);
}

try {
    $hasil = $repo->buat($data, $idem);
    echo 'BARU ', $hasil['id'], PHP_EOL;
} catch (KunciIdempotensiTerpakai) {
    $t = $repo->cariIdempotensi($idem['kunci_hash']);
    echo 'ULANG ', $t['laporan_id'] ?? 'NULL', PHP_EOL;
} catch (Throwable $e) {
    echo 'ERROR ', $e->getMessage(), PHP_EOL;
}
