<?php
/**
 * SIPERKA - daftar teknisi aktif untuk penugasan
 *
 *   GET /api/teknisi.php[?kategori=jaringan]   admin
 *     {data: [{id, nama, keahlian: [...], beban_aktif, sesuai}], meta: {keahlian_disarankan: [...]}}
 *
 * `sesuai` hanya penanda kecocokan keahlian dengan kategori kerusakan;
 * teknisi TIDAK dipilih otomatis. Email teknisi tidak dikirim.
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Exceptions\ApiException;
use Siperka\Layanan\AlurLaporan;
use Siperka\Layanan\KecocokanKeahlian;
use Siperka\Validation\LaporanValidator;
use Siperka\Validation\Validator;

jalankanApi([
    'GET' => static function (): never {
        wajibkanRole(['admin']);
        $v = new Validator($_GET);
        $kategori = $v->pilihan('kategori', 'Kategori', LaporanValidator::KATEGORI, false);
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }
        kirimJson(200, [
            'data' => (new AlurLaporan(koneksiDb(), daftarEmailInternal()))->teknisiAktif($kategori),
            'meta' => ['keahlian_disarankan' => KecocokanKeahlian::untukKategori($kategori)],
        ]);
    },
]);
