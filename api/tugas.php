<?php
/**
 * SIPERKA - pekerjaan milik teknisi yang sedang login
 *
 *   GET   /api/tugas.php[?status=&q=]   teknisi   daftar tugas MILIKNYA + ringkasan + notifikasi
 *   GET   /api/tugas.php?id=<penugasan>  teknisi   detail tugas miliknya (tanpa data pribadi pelapor)
 *   PATCH /api/tugas.php?id=<penugasan>  teknisi   body JSON {"aksi": "mulai"|"catatan"|"selesai",
 *                                                             "catatan_pengerjaan"?: "..."}
 *
 * Kepemilikan selalu dicek dengan user dari SESSION; ID penugasan milik
 * teknisi lain diperlakukan sebagai tidak ada (404). Admin memakai api/laporan.php.
 * Notifikasi tugas baru = penugasan berstatus 'Ditugaskan' (hilang otomatis
 * setelah teknisi menekan Mulai Kerjakan).
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Exceptions\ApiException;
use Siperka\Layanan\AlurLaporan;
use Siperka\Repositories\PenugasanRepository;
use Siperka\Support\BerkasBukti;
use Siperka\Validation\Validator;

/** @return array<string, mixed> */
function detailTugas(PenugasanRepository $repo, int $id, int $teknisiId): array
{
    $tugas = $repo->detailMilikTeknisi($id, $teknisiId) ?? throw ApiException::notFound('Tugas tidak ditemukan');
    $tugas['bukti'] = BerkasBukti::info((int) $tugas['laporan_id'], $tugas['bukti_kerusakan']);
    unset($tugas['bukti_kerusakan']);
    $tugas['ada_bukti'] = (bool) $tugas['ada_bukti'];
    $tugas['riwayat'] = $repo->riwayatPenugasan($id);
    return $tugas;
}

jalankanApi([
    'GET' => static function (): never {
        $teknisi = wajibkanRole(['teknisi']);
        $repo = new PenugasanRepository(koneksiDb());

        $id = ambilIdQuery();
        if ($id !== null) {
            kirimJson(200, ['data' => detailTugas($repo, $id, $teknisi['id'])]);
        }

        $v = new Validator($_GET);
        $filter = [
            'status' => $v->pilihan('status', 'Status', PenugasanRepository::STATUS, false),
            'q' => $v->teks('q', 'Kata kunci', false, 1, 100),
        ];
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }

        $daftar = $repo->daftarMilikTeknisi($teknisi['id'], $filter);
        foreach ($daftar as &$t) {
            $t['ada_bukti'] = (bool) $t['ada_bukti'];
        }
        unset($t);
        $notifikasi = [];
        foreach ($filter['status'] === null && $filter['q'] === null ? $daftar : $repo->daftarMilikTeknisi($teknisi['id']) as $t) {
            if ($t['status_pekerjaan'] === 'Ditugaskan') {
                $notifikasi[] = [
                    'penugasan_id' => (int) $t['id'],
                    'laporan_id' => (int) $t['laporan_id'],
                    'ringkasan_kerusakan' => $t['ringkasan_kerusakan'],
                    'lokasi_gedung' => $t['lokasi_gedung'],
                    'tingkat_urgensi' => $t['tingkat_urgensi'],
                    'ditugaskan_pada' => $t['ditugaskan_pada'],
                ];
            }
        }
        kirimJson(200, [
            'data' => $daftar,
            'meta' => ['ringkasan' => $repo->ringkasanTeknisi($teknisi['id']), 'notifikasi' => $notifikasi],
        ]);
    },

    'PATCH' => static function (): never {
        $teknisi = wajibkanRole(['teknisi']);
        $id = wajibIdQuery();
        $v = new Validator(bacaBodyJson());
        $aksi = $v->pilihan('aksi', 'Aksi', ['mulai', 'catatan', 'selesai'], true);
        // Aksi "catatan" wajib membawa isi catatan; "selesai" boleh menyertakan catatan akhir.
        $catatan = $v->teks('catatan_pengerjaan', 'Catatan pengerjaan', $aksi === 'catatan', 1, 2000, true);
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }

        $pdo = koneksiDb();
        $alur = new AlurLaporan($pdo, daftarEmailInternal());
        if ($aksi === 'mulai') {
            $alur->mulai($id, $teknisi['id']);
            $pesan = 'Pekerjaan dimulai. Status laporan: Dalam Perbaikan.';
        } elseif ($aksi === 'catatan') {
            $alur->simpanCatatan($id, $teknisi['id'], $catatan);
            $pesan = 'Catatan pengerjaan disimpan.';
        } else {
            $alur->selesai($id, $teknisi['id'], $catatan);
            $pesan = 'Pekerjaan ditandai selesai.';
        }
        kirimJson(200, ['message' => $pesan, 'data' => detailTugas(new PenugasanRepository($pdo), $id, $teknisi['id'])]);
    },
]);
