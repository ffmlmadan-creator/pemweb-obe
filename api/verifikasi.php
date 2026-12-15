<?php
/**
 * SIPERKA - verifikasi laporan oleh admin
 *
 *   POST /api/verifikasi.php?id=<laporan_id>   admin
 *     body JSON {"keputusan": "Diverifikasi"|"Ditolak", "catatan_verifikasi"?: "...", "alat_id"?: 1}
 *     200 {data: {id, status}}
 *     409 laporan sudah diproses (hanya status "Menunggu Verifikasi" yang dapat diverifikasi)
 *     422 keputusan tidak valid / alasan penolakan kurang dari 10 karakter
 *
 * Status laporan + kolom verifikasi + riwayat disimpan dalam satu transaksi
 * (Siperka\Layanan\AlurLaporan::verifikasi).
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Exceptions\ApiException;
use Siperka\Layanan\AlurLaporan;
use Siperka\Validation\Validator;

jalankanApi([
    'POST' => static function (): never {
        $admin = wajibkanRole(['admin']);
        $id = wajibIdQuery();
        $v = new Validator(bacaBodyJson());
        $keputusan = $v->pilihan('keputusan', 'Keputusan', AlurLaporan::KEPUTUSAN_VERIFIKASI, true);
        $catatan = $v->teks('catatan_verifikasi', 'Catatan verifikasi', false, 1, 2000, true);
        $alatId = $v->bilanganBulat('alat_id', 'ID alat', false, 1, PHP_INT_MAX);
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }
        $hasil = (new AlurLaporan(koneksiDb(), daftarEmailInternal()))->verifikasi($id, $admin['id'], $keputusan, $catatan, $alatId);
        kirimJson(200, [
            'message' => $keputusan === 'Ditolak' ? 'Laporan ditolak.' : 'Laporan berhasil diverifikasi.',
            'data' => $hasil,
        ]);
    },
]);
