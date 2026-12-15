<?php
/**
 * SIPERKA - penugasan teknisi oleh admin
 *
 *   POST /api/penugasan.php?laporan_id=<id>   admin
 *     body JSON {"teknisi_id": 5, "catatan_penugasan"?: "...", "ganti_penugasan_id"?: 12}
 *     201 {data: {penugasan_id, laporan_id, teknisi_id, teknisi_nama, status, diganti_penugasan_id}}
 *     409 laporan belum diverifikasi / ditolak / selesai, sudah ada teknisi aktif
 *         (penggantian wajib menyebut ganti_penugasan_id = penugasan aktif saat ini)
 *     422 teknisi tidak ditemukan / tidak aktif
 *
 * Pergantian teknisi: penugasan lama -> 'Dibatalkan' (tidak dihapus), penugasan
 * baru dibuat, status laporan -> 'Ditugaskan', riwayat dicatat; satu transaksi
 * dengan baris laporan dikunci (SELECT ... FOR UPDATE).
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Exceptions\ApiException;
use Siperka\Layanan\AlurLaporan;
use Siperka\Validation\Validator;

jalankanApi([
    'POST' => static function (): never {
        $admin = wajibkanRole(['admin']);
        $laporanId = wajibIdQuery('laporan_id');
        $v = new Validator(bacaBodyJson());
        $teknisiId = $v->bilanganBulat('teknisi_id', 'Teknisi', true, 1, PHP_INT_MAX);
        $catatan = $v->teks('catatan_penugasan', 'Catatan penugasan', false, 1, 1000, true);
        $ganti = $v->bilanganBulat('ganti_penugasan_id', 'Penugasan yang diganti', false, 1, PHP_INT_MAX);
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }
        $hasil = (new AlurLaporan(koneksiDb(), daftarEmailInternal()))
            ->tugaskan($laporanId, $teknisiId, $admin['id'], $catatan, $ganti);
        kirimJson(201, [
            'message' => $hasil['diganti_penugasan_id'] !== null
                ? "Teknisi diganti. Laporan kini ditangani {$hasil['teknisi_nama']}."
                : "Laporan ditugaskan kepada {$hasil['teknisi_nama']}.",
            'data' => $hasil,
        ]);
    },
]);
