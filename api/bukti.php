<?php
/**
 * SIPERKA - file bukti kerusakan (foto/video) yang dilindungi
 *
 *   GET /api/bukti.php?laporan_id=<id>
 *     admin   : semua laporan
 *     teknisi : hanya laporan yang ditugaskan kepadanya (penugasan Ditugaskan/Dikerjakan/Selesai)
 *     publik  : 401
 *   200/206 isi file (Content-Type dari isi file, nosniff, CSP sandbox, Range untuk video)
 *   404 laporan tidak ada, tidak berhak (teknisi), atau tidak memiliki bukti
 *
 * File disimpan di storage/ yang diblokir dari akses web langsung (403).
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Exceptions\ApiException;
use Siperka\Repositories\LaporanRepository;
use Siperka\Repositories\PenugasanRepository;
use Siperka\Support\BerkasBukti;

$kirimBukti = static function (): never {
    $user = wajibkanRole(['admin', 'teknisi']);
    $laporanId = wajibIdQuery('laporan_id');
    $pdo = koneksiDb();

    if ($user['role'] === 'teknisi' && !(new PenugasanRepository($pdo))->teknisiBerhakAtasLaporan($laporanId, $user['id'])) {
        throw ApiException::notFound('File bukti tidak ditemukan'); // tidak membocorkan keberadaan laporan lain
    }
    $path = (new LaporanRepository($pdo))->pathBukti($laporanId)
        ?? throw ApiException::notFound('File bukti tidak ditemukan');
    (new BerkasBukti(SIPERKA_ROOT . '/storage'))->kirim($path, $laporanId);
};

jalankanApi(['GET' => $kirimBukti, 'HEAD' => $kirimBukti]);
