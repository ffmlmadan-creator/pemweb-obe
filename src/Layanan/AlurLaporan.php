<?php
declare(strict_types=1);

namespace Siperka\Layanan;

use PDO;
use PDOException;
use Siperka\Auth\DaftarEmailInternal;
use Siperka\Exceptions\ApiException;
use Siperka\Repositories\AlatRepository;
use Siperka\Repositories\LaporanRepository;
use Siperka\Repositories\PenugasanRepository;
use Siperka\Repositories\UserRepository;
use Throwable;

/**
 * Aturan perpindahan status laporan & penugasan (satu-satunya tempat yang
 * mengubah status). Setiap aksi berjalan dalam SATU transaksi:
 *   kunci baris laporan (FOR UPDATE) -> kunci penugasan -> validasi status
 *   -> ubah laporan/penugasan -> catat riwayat -> COMMIT.
 * Urutan kunci selalu laporan dulu, lalu penugasan, untuk mencegah deadlock.
 *
 *   Menunggu Verifikasi --admin--> Diverifikasi | Ditolak (final)
 *   Diverifikasi        --admin--> Ditugaskan            (penugasan baru)
 *   Ditugaskan / Dalam Perbaikan --admin ganti teknisi--> Ditugaskan
 *                                 (penugasan lama -> Dibatalkan, baru dibuat)
 *   Ditugaskan          --teknisi pemilik--> Dalam Perbaikan (penugasan Dikerjakan)
 *   Dalam Perbaikan     --teknisi pemilik--> Selesai (final; penugasan Selesai)
 */
final class AlurLaporan
{
    public const KEPUTUSAN_VERIFIKASI = ['Diverifikasi', 'Ditolak'];
    private const STATUS_BOLEH_DITUGASKAN = ['Diverifikasi', 'Ditugaskan', 'Dalam Perbaikan'];

    private readonly LaporanRepository $laporan;
    private readonly PenugasanRepository $penugasan;
    private readonly UserRepository $users;

    public function __construct(private readonly PDO $pdo, private readonly DaftarEmailInternal $allowlist)
    {
        $this->laporan = new LaporanRepository($pdo);
        $this->penugasan = new PenugasanRepository($pdo);
        $this->users = new UserRepository($pdo);
    }

    /**
     * Teknisi aktif = role teknisi + status_akun aktif + email di allowlist
     * (syarat yang sama dengan login). Diurutkan: sesuai kategori dulu,
     * lalu beban aktif paling sedikit. Hanya saran; admin tetap memilih.
     *
     * @return list<array{id: int, nama: string, keahlian: list<string>, beban_aktif: int, sesuai: bool}>
     */
    public function teknisiAktif(?string $kategori = null): array
    {
        $daftar = [];
        foreach ($this->users->daftarTeknisi() as $t) {
            if ($t['status_akun'] !== 'aktif' || !$this->allowlist->diizinkan($t['email'])) {
                continue;
            }
            $daftar[] = [
                'id' => $t['id'],
                'nama' => $t['nama'],
                'keahlian' => $t['keahlian'],
                'beban_aktif' => $t['beban_aktif'],
                'sesuai' => KecocokanKeahlian::sesuai($kategori, $t['keahlian']),
            ];
        }
        usort($daftar, static fn (array $a, array $b): int =>
            [$b['sesuai'], $a['beban_aktif'], $a['nama']] <=> [$a['sesuai'], $b['beban_aktif'], $b['nama']]);
        return $daftar;
    }

    // -----------------------------------------------------------------
    // Admin
    // -----------------------------------------------------------------
    /** @return array{id: int, status: string} */
    public function verifikasi(int $laporanId, int $adminId, string $keputusan, ?string $catatan, ?int $alatId = null): array
    {
        if (!in_array($keputusan, self::KEPUTUSAN_VERIFIKASI, true)) {
            throw ApiException::validation(['keputusan' => 'Keputusan harus Diverifikasi atau Ditolak.']);
        }
        if ($keputusan === 'Ditolak' && ($catatan === null || mb_strlen($catatan) < 10)) {
            throw ApiException::validation(['catatan_verifikasi' => 'Alasan penolakan wajib diisi (minimal 10 karakter).']);
        }

        return $this->transaksi(function () use ($laporanId, $adminId, $keputusan, $catatan, $alatId): array {
            $l = $this->laporan->kunci($laporanId) ?? throw ApiException::notFound('Data laporan tidak ditemukan');
            if ($l['status'] !== 'Menunggu Verifikasi') {
                throw ApiException::conflict("Laporan ini sudah diproses (status: {$l['status']}). Muat ulang data.");
            }
            if ($alatId !== null && !(new AlatRepository($this->pdo))->ada($alatId)) {
                throw ApiException::validation(['alat_id' => 'Alat dengan ID tersebut tidak ditemukan.']);
            }
            $this->laporan->simpanVerifikasi($laporanId, $keputusan, $adminId, $catatan, $alatId);
            $teks = $keputusan === 'Ditolak' ? 'Laporan ditolak' : 'Laporan diverifikasi';
            $this->laporan->catatRiwayat($laporanId, $l['status'], $keputusan, $adminId, $catatan !== null ? "{$teks}: {$catatan}" : $teks);
            return ['id' => $laporanId, 'status' => $keputusan];
        });
    }

    /**
     * Menugaskan / mengganti teknisi.
     * Penggantian WAJIB menyebut penugasan aktif yang diganti ($gantiPenugasanId)
     * sehingga dua admin yang bertindak bersamaan tidak saling menimpa diam-diam.
     *
     * @return array{penugasan_id: int, laporan_id: int, teknisi_id: int, teknisi_nama: string, status: string, diganti_penugasan_id: ?int}
     */
    public function tugaskan(int $laporanId, int $teknisiId, int $adminId, ?string $catatan, ?int $gantiPenugasanId = null): array
    {
        return $this->transaksi(function () use ($laporanId, $teknisiId, $adminId, $catatan, $gantiPenugasanId): array {
            $l = $this->laporan->kunci($laporanId) ?? throw ApiException::notFound('Data laporan tidak ditemukan');
            if (!in_array($l['status'], self::STATUS_BOLEH_DITUGASKAN, true)) {
                throw ApiException::conflict(match ($l['status']) {
                    'Ditolak' => 'Laporan yang ditolak tidak dapat ditugaskan kepada teknisi.',
                    'Menunggu Verifikasi' => 'Laporan harus diverifikasi terlebih dahulu sebelum ditugaskan.',
                    default => 'Laporan sudah selesai dan tidak dapat ditugaskan ulang.',
                });
            }

            $teknisi = $this->users->cariUntukOtorisasi($teknisiId);
            if (
                $teknisi === null || $teknisi['role'] !== 'teknisi' || $teknisi['status_akun'] !== 'aktif'
                || !$this->allowlist->diizinkan((string) $teknisi['email'])
            ) {
                throw ApiException::validation(['teknisi_id' => 'Teknisi tidak ditemukan atau tidak aktif.']);
            }

            $aktif = $this->penugasan->aktifUntukLaporan($laporanId, true);
            if ($aktif === null && $gantiPenugasanId !== null) {
                throw ApiException::conflict('Penugasan yang akan diganti sudah tidak aktif. Muat ulang data.');
            }
            if ($aktif !== null) {
                if ($gantiPenugasanId !== (int) $aktif['id']) {
                    throw ApiException::conflict(
                        "Laporan ini sedang ditangani {$aktif['teknisi_nama']}. Muat ulang data lalu pilih Ganti Teknisi."
                    );
                }
                if ((int) $aktif['teknisi_id'] === $teknisiId) {
                    throw ApiException::conflict('Teknisi tersebut sudah menangani laporan ini.');
                }
                $this->penugasan->ubahStatus((int) $aktif['id'], 'Dibatalkan');
            }

            try {
                $baru = $this->penugasan->buat($laporanId, $teknisiId, $adminId, $catatan);
            } catch (PDOException $e) {
                if (AlatRepository::errnoMysql($e) === 1062) {
                    throw ApiException::conflict('Laporan ini sudah memiliki teknisi aktif. Muat ulang data.');
                }
                throw $e;
            }

            $this->laporan->ubahStatus($laporanId, 'Ditugaskan');
            $teks = $aktif !== null
                ? "Teknisi diganti: {$aktif['teknisi_nama']} -> {$teknisi['nama']}"
                : "Ditugaskan kepada {$teknisi['nama']}";
            $this->laporan->catatRiwayat(
                $laporanId, $l['status'], 'Ditugaskan', $adminId,
                $catatan !== null ? "{$teks}. Catatan: {$catatan}" : $teks, $baru
            );

            return [
                'penugasan_id' => $baru,
                'laporan_id' => $laporanId,
                'teknisi_id' => $teknisiId,
                'teknisi_nama' => (string) $teknisi['nama'],
                'status' => 'Ditugaskan',
                'diganti_penugasan_id' => $aktif !== null ? (int) $aktif['id'] : null,
            ];
        });
    }

    // -----------------------------------------------------------------
    // Teknisi (pemilik penugasan = user session)
    // -----------------------------------------------------------------
    /** @return array{penugasan_id: int, status_pekerjaan: string, status_laporan: string} */
    public function mulai(int $penugasanId, int $teknisiId): array
    {
        return $this->aksiTeknisi($penugasanId, $teknisiId, function (array $p, array $l) use ($teknisiId): array {
            if ($p['status_pekerjaan'] !== 'Ditugaskan' || $l['status'] !== 'Ditugaskan') {
                throw ApiException::conflict($p['status_pekerjaan'] === 'Dikerjakan'
                    ? 'Pekerjaan ini sudah dimulai.'
                    : 'Pekerjaan ini tidak dapat dimulai (status: ' . $p['status_pekerjaan'] . ').');
            }
            $this->penugasan->ubahStatus((int) $p['id'], 'Dikerjakan');
            $this->laporan->ubahStatus((int) $l['id'], 'Dalam Perbaikan');
            $this->laporan->catatRiwayat((int) $l['id'], 'Ditugaskan', 'Dalam Perbaikan', $teknisiId, 'Teknisi mulai mengerjakan', (int) $p['id']);
            return ['penugasan_id' => (int) $p['id'], 'status_pekerjaan' => 'Dikerjakan', 'status_laporan' => 'Dalam Perbaikan'];
        });
    }

    /** @return array{penugasan_id: int, status_pekerjaan: string, catatan_pengerjaan: ?string} */
    public function simpanCatatan(int $penugasanId, int $teknisiId, ?string $catatan): array
    {
        return $this->aksiTeknisi($penugasanId, $teknisiId, function (array $p) use ($catatan): array {
            if (!in_array($p['status_pekerjaan'], ['Ditugaskan', 'Dikerjakan'], true)) {
                throw ApiException::conflict('Catatan hanya dapat diubah selama pekerjaan masih aktif.');
            }
            $this->penugasan->ubahCatatanPengerjaan((int) $p['id'], $catatan);
            return ['penugasan_id' => (int) $p['id'], 'status_pekerjaan' => (string) $p['status_pekerjaan'], 'catatan_pengerjaan' => $catatan];
        });
    }

    /** @return array{penugasan_id: int, status_pekerjaan: string, status_laporan: string} */
    public function selesai(int $penugasanId, int $teknisiId, ?string $catatanBaru): array
    {
        return $this->aksiTeknisi($penugasanId, $teknisiId, function (array $p, array $l) use ($teknisiId, $catatanBaru): array {
            if ($p['status_pekerjaan'] !== 'Dikerjakan' || $l['status'] !== 'Dalam Perbaikan') {
                throw ApiException::conflict($p['status_pekerjaan'] === 'Ditugaskan'
                    ? 'Mulai pekerjaan terlebih dahulu sebelum menandai selesai.'
                    : 'Pekerjaan ini tidak dapat diselesaikan (status: ' . $p['status_pekerjaan'] . ').');
            }
            $catatan = $catatanBaru ?? $p['catatan_pengerjaan'];
            if ($catatan === null || trim((string) $catatan) === '') {
                throw ApiException::validation(['catatan_pengerjaan' => 'Isi catatan pengerjaan sebelum menandai pekerjaan selesai.']);
            }
            if ($catatanBaru !== null) {
                $this->penugasan->ubahCatatanPengerjaan((int) $p['id'], $catatanBaru);
            }
            $this->penugasan->ubahStatus((int) $p['id'], 'Selesai');
            $this->laporan->ubahStatus((int) $l['id'], 'Selesai');
            $this->laporan->catatRiwayat((int) $l['id'], 'Dalam Perbaikan', 'Selesai', $teknisiId, 'Pekerjaan selesai', (int) $p['id']);
            return ['penugasan_id' => (int) $p['id'], 'status_pekerjaan' => 'Selesai', 'status_laporan' => 'Selesai'];
        });
    }

    /**
     * Kepemilikan dicek dengan teknisi_id dari SESSION. Penugasan milik teknisi
     * lain diperlakukan sama dengan yang tidak ada (404), tanpa membocorkan keberadaannya.
     */
    private function aksiTeknisi(int $penugasanId, int $teknisiId, callable $aksi): array
    {
        return $this->transaksi(function () use ($penugasanId, $teknisiId, $aksi): array {
            $awal = $this->penugasan->milikTeknisi($penugasanId, $teknisiId)
                ?? throw ApiException::notFound('Tugas tidak ditemukan');
            $l = $this->laporan->kunci((int) $awal['laporan_id']) ?? throw ApiException::notFound('Tugas tidak ditemukan');
            $p = $this->penugasan->kunci($penugasanId);
            if ($p === null || (int) $p['teknisi_id'] !== $teknisiId) {
                throw ApiException::notFound('Tugas tidak ditemukan');
            }
            return $aksi($p, $l);
        });
    }

    /** Transaksi; bila sudah di dalam transaksi (pengujian) dipakai SAVEPOINT. */
    private function transaksi(callable $kerja): array
    {
        $bersarang = $this->pdo->inTransaction();
        $bersarang ? $this->pdo->exec('SAVEPOINT sp_alur') : $this->pdo->beginTransaction();
        try {
            $hasil = $kerja();
            $bersarang ? $this->pdo->exec('RELEASE SAVEPOINT sp_alur') : $this->pdo->commit();
            return $hasil;
        } catch (Throwable $e) {
            if ($bersarang) {
                $this->pdo->exec('ROLLBACK TO SAVEPOINT sp_alur');
            } elseif ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            throw $e;
        }
    }
}
