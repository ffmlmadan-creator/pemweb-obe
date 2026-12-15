<?php
/**
 * SIPERKA - API laporan kerusakan
 *
 *   POST /api/laporan.php            publik  kirim laporan dari formulir index.html
 *                                            (multipart/form-data, x-www-form-urlencoded, atau JSON)
 *   GET  /api/laporan.php            admin   daftar + total (?status=, ?kategori=, ?urgensi=,
 *                                            ?dari=YYYY-MM-DD, ?sampai=YYYY-MM-DD, ?q=, ?limit=1..100, ?offset=)
 *   GET  /api/laporan.php?id=1       admin   detail + riwayat status + riwayat penugasan + info bukti
 *
 * Laporan memuat data pribadi pelapor, sehingga TIDAK ada pembacaan publik.
 * Verifikasi: api/verifikasi.php, penugasan: api/penugasan.php, tugas teknisi: api/tugas.php,
 * file bukti: api/bukti.php (semua memeriksa session + role di server).
 *
 * Header opsional POST:
 *   Idempotency-Key: <16-128 karakter A-Z a-z 0-9 _ -> (mis. UUID)
 *     - key + isi sama   -> laporan TIDAK dibuat ulang; hasil sebelumnya
 *                           dikembalikan (201 + header Idempotent-Replayed: true)
 *     - key sama, isi beda -> 409
 * Rate limiting (env RATE_LIMIT_LAPORAN_SUMBER / _PELAPOR) -> 429 + Retry-After.
 * Kebijakan lengkap: docs/api.md.
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Exceptions\ApiException;
use Siperka\Exceptions\KunciIdempotensiTerpakai;
use Siperka\Repositories\AlatRepository;
use Siperka\Layanan\KecocokanKeahlian;
use Siperka\Repositories\LaporanRepository;
use Siperka\Repositories\PenugasanRepository;
use Siperka\Support\BatasLaju;
use Siperka\Support\BerkasBukti;
use Siperka\Support\PenyimpananBukti;
use Siperka\Validation\LaporanValidator;
use Siperka\Validation\Validator;

const STATUS_LAPORAN = ['Menunggu Verifikasi', 'Diverifikasi', 'Ditolak', 'Ditugaskan', 'Dalam Perbaikan', 'Selesai'];
const PESAN_SUKSES = 'Laporan berhasil dikirim dan menunggu verifikasi petugas Sarpras.';

/** Header Idempotency-Key; null bila tidak dikirim. */
function ambilKunciIdempotensi(): ?string
{
    $nilai = $_SERVER['HTTP_IDEMPOTENCY_KEY'] ?? '';
    if (!is_string($nilai) || $nilai === '') {
        return null;
    }
    if (preg_match('/^[A-Za-z0-9_-]{16,128}$/', $nilai) !== 1) {
        throw ApiException::badRequest('Header Idempotency-Key tidak valid');
    }
    return $nilai;
}

/** Hanya nomor tiket, status, dan waktu; data pribadi tidak dikembalikan. */
function balasLaporan(int $id, string $status, string $createdAt, bool $ulang): never
{
    if ($ulang) {
        header('Idempotent-Replayed: true');
    }
    kirimJson(201, [
        'message' => PESAN_SUKSES,
        'data' => ['id' => $id, 'status' => $status, 'created_at' => $createdAt],
    ]);
}

/** Membalas ulang hasil pengiriman sebelumnya untuk key yang sama. */
function balasUlang(?array $tersimpan, string $sidik): never
{
    if ($tersimpan === null || $tersimpan['laporan_id'] === null) {
        throw ApiException::conflict('Pengiriman ini masih diproses. Silakan coba lagi sebentar lagi.');
    }
    if (!hash_equals((string) $tersimpan['sidik_payload'], $sidik)) {
        throw ApiException::conflict(
            'Kunci pengiriman ini sudah dipakai untuk laporan dengan isi berbeda. Muat ulang halaman lalu kirim kembali.'
        );
    }
    balasLaporan((int) $tersimpan['laporan_id'], (string) $tersimpan['status'], (string) $tersimpan['created_at'], true);
}

jalankanApi([
    // -----------------------------------------------------------------
    // CREATE - publik (pelapor tidak perlu login)
    // -----------------------------------------------------------------
    'POST' => static function (): never {
        $pdo = koneksiDb();

        // 1. Rate limit per sumber jaringan (semua percobaan dihitung)
        $batas = pembatasLaju($pdo);
        $sumber = sumberKlien();
        [$maksSumber, $detikSumber] = BatasLaju::kebijakan(ambilNilaiEnv('RATE_LIMIT_LAPORAN_SUMBER'), '60/600');
        $tunggu = $batas->catat('laporan:sumber', $sumber, $maksSumber, $detikSumber);
        if ($tunggu > 0) {
            throw ApiException::tooManyRequests(
                'Terlalu banyak laporan dikirim dari jaringan Anda dalam waktu singkat. Silakan coba lagi dalam sekitar '
                . BatasLaju::menitTunggu($tunggu) . ' menit.',
                $tunggu
            );
        }

        // 2. Validasi
        $kunci = ambilKunciIdempotensi();
        [$input, $file] = bacaBodyForm('bukti_kerusakan');
        $data = LaporanValidator::untukBuat($input);
        if ($data['alat_id'] !== null && !(new AlatRepository($pdo))->ada($data['alat_id'])) {
            throw ApiException::validation(['alat_id' => 'Alat dengan ID tersebut tidak ditemukan.']);
        }

        // 3. Idempotensi: pengiriman ulang dengan key yang sudah tersimpan -> balas hasil lama
        $bukti = new PenyimpananBukti(SIPERKA_ROOT . '/storage');
        $repo = new LaporanRepository($pdo);
        $idempotensi = null;
        if ($kunci !== null) {
            $kanonik = $data;
            ksort($kanonik);
            $sidik = hash('sha256', json_encode($kanonik, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR)
                . '|' . $bukti->sidik($file));
            $idempotensi = ['kunci_hash' => hash('sha256', $kunci), 'sidik_payload' => $sidik];
            $tersimpan = $repo->cariIdempotensi($idempotensi['kunci_hash']);
            if ($tersimpan !== null) {
                balasUlang($tersimpan, $sidik);
            }
        }

        // 4. Rate limit per pelapor (sumber + email) - hanya untuk laporan baru yang valid
        [$maksPelapor, $detikPelapor] = BatasLaju::kebijakan(ambilNilaiEnv('RATE_LIMIT_LAPORAN_PELAPOR'), '5/600');
        $tunggu = $batas->catat('laporan:pelapor', $sumber . '|' . mb_strtolower($data['email_pelapor']), $maksPelapor, $detikPelapor);
        if ($tunggu > 0) {
            throw ApiException::tooManyRequests(
                'Anda sudah mengirim beberapa laporan dalam waktu singkat. Silakan coba lagi dalam sekitar '
                . BatasLaju::menitTunggu($tunggu) . ' menit.',
                $tunggu
            );
        }

        // 5. Simpan file setelah semua lolos; dihapus lagi bila transaksi DB gagal
        $data['bukti_kerusakan'] = $bukti->simpan($file);

        try {
            $hasil = $repo->buat($data, $idempotensi);
        } catch (KunciIdempotensiTerpakai) {
            // Request lain dengan key sama selesai lebih dulu -> pakai hasilnya
            $bukti->hapus($data['bukti_kerusakan']);
            balasUlang($repo->cariIdempotensi($idempotensi['kunci_hash']), $idempotensi['sidik_payload']);
        } catch (Throwable $e) {
            $bukti->hapus($data['bukti_kerusakan']);
            throw $e;
        }

        balasLaporan($hasil['id'], $hasil['status'], $hasil['created_at'], false);
    },

    // -----------------------------------------------------------------
    // READ - admin (data pribadi pelapor). Teknisi memakai api/tugas.php.
    // -----------------------------------------------------------------
    'GET' => static function (): never {
        wajibkanRole(['admin']);
        $pdo = koneksiDb();
        $repo = new LaporanRepository($pdo);

        $id = ambilIdQuery();
        if ($id !== null) {
            $laporan = $repo->cariById($id);
            if ($laporan === null) {
                throw ApiException::notFound('Data laporan tidak ditemukan');
            }
            // Path storage tidak pernah dikirim; bukti diambil lewat api/bukti.php (berotorisasi)
            $laporan['bukti'] = BerkasBukti::info($id, $laporan['bukti_kerusakan']);
            unset($laporan['bukti_kerusakan']);
            $penugasan = new PenugasanRepository($pdo);
            $laporan['penugasan'] = $penugasan->riwayatLaporan($id);
            $laporan['penugasan_aktif'] = null;
            foreach ($laporan['penugasan'] as $p) {
                if (in_array($p['status_pekerjaan'], ['Ditugaskan', 'Dikerjakan'], true)) {
                    $laporan['penugasan_aktif'] = $p;
                }
            }
            $laporan['keahlian_disarankan'] = KecocokanKeahlian::untukKategori($laporan['kategori_fasilitas']);
            kirimJson(200, ['data' => $laporan]);
        }

        $v = new Validator($_GET);
        $filter = [
            'status' => $v->pilihan('status', 'Status', STATUS_LAPORAN, false),
            'kategori' => $v->pilihan('kategori', 'Kategori', LaporanValidator::KATEGORI, false),
            'urgensi' => $v->pilihan('urgensi', 'Urgensi', LaporanValidator::URGENSI, false),
            'dari' => $v->tanggal('dari', 'Tanggal awal', false),
            'sampai' => $v->tanggal('sampai', 'Tanggal akhir', false),
            'q' => $v->teks('q', 'Kata kunci', false, 1, 100),
        ];
        $limit = $v->bilanganBulat('limit', 'Limit', false, 1, 100) ?? 50;
        $offset = $v->bilanganBulat('offset', 'Offset', false, 0, PHP_INT_MAX) ?? 0;
        if ($filter['dari'] !== null && $filter['sampai'] !== null && $filter['dari'] > $filter['sampai']) {
            $v->tambahError('sampai', 'Tanggal akhir tidak boleh sebelum tanggal awal.');
        }
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }

        $hasil = $repo->cari($filter, $limit, $offset);
        foreach ($hasil['data'] as &$baris) {
            $baris['ada_bukti'] = (bool) $baris['ada_bukti'];
        }
        unset($baris);
        kirimJson(200, [
            'data' => $hasil['data'],
            'meta' => ['total' => $hasil['total'], 'limit' => $limit, 'offset' => $offset],
        ]);
    },
]);
