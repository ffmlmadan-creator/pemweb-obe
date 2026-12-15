<?php
/**
 * SIPERKA - API katalog inventaris (tabel `alat`)
 *
 *   GET    /api/alats.php                    publik  daftar alat (terbaru dulu)
 *   GET    /api/alats.php?kategori=Jaringan  publik  filter kategori
 *   GET    /api/alats.php?id=1               publik  detail alat
 *   POST   /api/alats.php                    admin   tambah alat (kode_inventaris otomatis)
 *   PUT    /api/alats.php?id=1               admin   ganti seluruh field yang dapat diubah
 *   PATCH  /api/alats.php?id=1               admin   ubah sebagian field
 *   DELETE /api/alats.php?id=1               admin   hapus (409 bila masih dirujuk laporan)
 *
 * Detail field & status: docs/api.md
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Exceptions\ApiException;
use Siperka\Repositories\AlatRepository;
use Siperka\Validation\AlatValidator;

$repo = static fn (): AlatRepository => new AlatRepository(koneksiDb());

$perbarui = static function (bool $parsial) use ($repo): never {
    wajibkanRole(['admin']);
    $id = wajibIdQuery();
    $data = AlatValidator::untukPerbarui(bacaBodyJson(), $parsial);

    $alat = $repo()->perbarui($id, $data);
    if ($alat === null) {
        throw ApiException::notFound('Data alat tidak ditemukan');
    }
    kirimJson(200, ['message' => 'Data alat berhasil diperbarui', 'data' => $alat]);
};

jalankanApi([
    // -----------------------------------------------------------------
    // READ - publik
    // -----------------------------------------------------------------
    'GET' => static function () use ($repo): never {
        $id = ambilIdQuery();
        if ($id !== null) {
            $alat = $repo()->cariById($id);
            if ($alat === null) {
                throw ApiException::notFound('Data alat tidak ditemukan');
            }
            kirimJson(200, ['data' => $alat]);
        }

        $kategori = AlatValidator::filterKategori($_GET['kategori'] ?? null);
        kirimJson(200, ['data' => $repo()->semua($kategori)]);
    },

    // -----------------------------------------------------------------
    // CREATE - admin
    // -----------------------------------------------------------------
    'POST' => static function () use ($repo): never {
        wajibkanRole(['admin']);
        $data = AlatValidator::untukBuat(bacaBodyJson());
        $alat = $repo()->buat($data);
        kirimJson(201, ['message' => 'Data alat berhasil ditambahkan', 'data' => $alat]);
    },

    // -----------------------------------------------------------------
    // UPDATE - admin
    // -----------------------------------------------------------------
    'PUT' => static fn (): never => $perbarui(false),
    'PATCH' => static fn (): never => $perbarui(true),

    // -----------------------------------------------------------------
    // DELETE - admin
    // -----------------------------------------------------------------
    'DELETE' => static function () use ($repo): never {
        wajibkanRole(['admin']);
        $id = wajibIdQuery();
        if (!$repo()->hapus($id)) {
            throw ApiException::notFound('Data alat tidak ditemukan');
        }
        kirimTanpaIsi();
    },
]);
