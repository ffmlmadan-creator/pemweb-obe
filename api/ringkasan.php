<?php
/**
 * SIPERKA - ringkasan dashboard admin
 *
 *   GET /api/ringkasan.php   admin   {data: {total, per_status: {...}, teknisi_aktif}}
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Layanan\AlurLaporan;
use Siperka\Repositories\LaporanRepository;

jalankanApi([
    'GET' => static function (): never {
        wajibkanRole(['admin']);
        $pdo = koneksiDb();
        $perStatus = (new LaporanRepository($pdo))->ringkasan();
        kirimJson(200, ['data' => [
            'total' => array_sum($perStatus),
            'per_status' => $perStatus,
            'teknisi_aktif' => count((new AlurLaporan($pdo, daftarEmailInternal()))->teknisiAktif()),
        ]]);
    },
]);
