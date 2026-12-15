<?php
declare(strict_types=1);

namespace Siperka\Repositories;

use PDO;
use PDOException;
use Siperka\Exceptions\ApiException;
use Siperka\Exceptions\KunciIdempotensiTerpakai;
use Throwable;

/**
 * Akses data tabel `laporan_kerusakan` dan `riwayat_status_laporan`.
 */
class LaporanRepository
{
    public const STATUS_AWAL = 'Menunggu Verifikasi';
    private const CATATAN_AWAL = 'Laporan dikirim melalui formulir publik';

    private const KOLOM_RINGKAS = 'l.id, l.alat_id, l.nama_pelapor, l.kategori_fasilitas, l.tingkat_urgensi,
        l.jumlah_fasilitas, l.lokasi_gedung, l.tanggal_ditemukan, l.status, l.created_at, l.updated_at';

    public function __construct(private readonly PDO $pdo)
    {
    }

    /**
     * Menyimpan laporan + riwayat status awal secara atomik.
     * Bila PDO sudah berada dalam transaksi (mis. pengujian), dipakai SAVEPOINT.
     *
     * Idempotensi (opsional): key DIKLAIM lebih dulu dengan INSERT ke
     * idempotensi_laporan (PRIMARY KEY kunci_hash). Request bersamaan dengan
     * key sama menunggu lock baris tersebut:
     *  - bila transaksi pertama COMMIT  -> transaksi kedua gagal 1062 ->
     *    di-rollback -> KunciIdempotensiTerpakai (pemanggil membalas ulang);
     *  - bila transaksi pertama ROLLBACK -> transaksi kedua lanjut normal
     *    (kegagalan aman untuk dicoba ulang).
     *
     * @param array<string, mixed> $data Hasil LaporanValidator::untukBuat() + bukti_kerusakan
     * @param array{kunci_hash: string, sidik_payload: string}|null $idempotensi
     * @return array{id: int, status: string, created_at: string}
     * @throws KunciIdempotensiTerpakai
     */
    public function buat(array $data, ?array $idempotensi = null): array
    {
        $bersarang = $this->pdo->inTransaction();
        $bersarang ? $this->pdo->exec('SAVEPOINT sp_laporan_buat') : $this->pdo->beginTransaction();

        try {
            if ($idempotensi !== null) {
                try {
                    $klaim = $this->pdo->prepare(
                        'INSERT INTO idempotensi_laporan (kunci_hash, sidik_payload) VALUES (:kunci, :sidik)'
                    );
                    $klaim->execute(['kunci' => $idempotensi['kunci_hash'], 'sidik' => $idempotensi['sidik_payload']]);
                } catch (PDOException $e) {
                    if (AlatRepository::errnoMysql($e) === 1062) {
                        throw new KunciIdempotensiTerpakai('Idempotency-Key sudah dipakai.', 0, $e);
                    }
                    throw $e;
                }
            }

            $stmt = $this->pdo->prepare(
                'INSERT INTO laporan_kerusakan
                    (alat_id, nama_pelapor, identitas_nomor, email_pelapor, kategori_fasilitas, tingkat_urgensi,
                     jumlah_fasilitas, lokasi_gedung, tanggal_ditemukan, bukti_kerusakan, deskripsi_laporan, status)
                 VALUES
                    (:alat_id, :nama_pelapor, :identitas_nomor, :email_pelapor, :kategori_fasilitas, :tingkat_urgensi,
                     :jumlah_fasilitas, :lokasi_gedung, :tanggal_ditemukan, :bukti_kerusakan, :deskripsi_laporan, :status)'
            );
            $stmt->execute([
                'alat_id' => $data['alat_id'] ?? null,
                'nama_pelapor' => $data['nama_pelapor'],
                'identitas_nomor' => $data['identitas_nomor'],
                'email_pelapor' => $data['email_pelapor'],
                'kategori_fasilitas' => $data['kategori_fasilitas'],
                'tingkat_urgensi' => $data['tingkat_urgensi'],
                'jumlah_fasilitas' => $data['jumlah_fasilitas'],
                'lokasi_gedung' => $data['lokasi_gedung'],
                'tanggal_ditemukan' => $data['tanggal_ditemukan'],
                'bukti_kerusakan' => $data['bukti_kerusakan'] ?? null,
                'deskripsi_laporan' => $data['deskripsi_laporan'],
                'status' => self::STATUS_AWAL,
            ]);
            $id = (int) $this->pdo->lastInsertId();

            $this->catatRiwayat($id, null, self::STATUS_AWAL, null, self::CATATAN_AWAL);

            if ($idempotensi !== null) {
                $tautan = $this->pdo->prepare('UPDATE idempotensi_laporan SET laporan_id = :id WHERE kunci_hash = :kunci');
                $tautan->execute(['id' => $id, 'kunci' => $idempotensi['kunci_hash']]);
            }

            $stmt = $this->pdo->prepare('SELECT status, created_at FROM laporan_kerusakan WHERE id = :id');
            $stmt->execute(['id' => $id]);
            $baris = $stmt->fetch();

            $bersarang ? $this->pdo->exec('RELEASE SAVEPOINT sp_laporan_buat') : $this->pdo->commit();

            return ['id' => $id, 'status' => (string) $baris['status'], 'created_at' => (string) $baris['created_at']];
        } catch (Throwable $e) {
            if ($bersarang) {
                $this->pdo->exec('ROLLBACK TO SAVEPOINT sp_laporan_buat');
            } elseif ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            if ($e instanceof PDOException && AlatRepository::errnoMysql($e) === 1452 && str_contains($e->getMessage(), 'fk_laporan_alat')) {
                throw ApiException::validation(['alat_id' => 'Alat dengan ID tersebut tidak ditemukan.']);
            }
            throw $e;
        }
    }

    /**
     * Hasil pengiriman sebelumnya untuk sebuah key (data yang sudah COMMIT).
     * @return array{sidik_payload: string, laporan_id: ?int, status: ?string, created_at: ?string}|null
     */
    public function cariIdempotensi(string $kunciHash): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT i.sidik_payload, i.laporan_id, l.status, l.created_at
             FROM idempotensi_laporan i
             LEFT JOIN laporan_kerusakan l ON l.id = i.laporan_id
             WHERE i.kunci_hash = :kunci'
        );
        $stmt->execute(['kunci' => $kunciHash]);
        $baris = $stmt->fetch();
        return $baris === false ? null : $baris;
    }

    public function catatRiwayat(int $laporanId, ?string $statusLama, string $statusBaru, ?int $diubahOleh, ?string $catatan, ?int $penugasanId = null): int
    {
        $stmt = $this->pdo->prepare(
            'INSERT INTO riwayat_status_laporan (laporan_id, penugasan_id, status_lama, status_baru, diubah_oleh, catatan)
             VALUES (:laporan_id, :penugasan_id, :status_lama, :status_baru, :diubah_oleh, :catatan)'
        );
        $stmt->execute([
            'laporan_id' => $laporanId,
            'penugasan_id' => $penugasanId,
            'status_lama' => $statusLama,
            'status_baru' => $statusBaru,
            'diubah_oleh' => $diubahOleh,
            'catatan' => $catatan,
        ]);
        return (int) $this->pdo->lastInsertId();
    }

    /**
     * Daftar ringkas untuk pengguna internal (tanpa email/NPM/deskripsi).
     * @return list<array<string, mixed>>
     */
    public function daftar(?string $status, int $limit, int $offset): array
    {
        $sql = 'SELECT ' . self::KOLOM_RINGKAS . ' FROM laporan_kerusakan l';
        $params = [];
        if ($status !== null) {
            $sql .= ' WHERE l.status = :status';
            $params['status'] = $status;
        }
        $sql .= ' ORDER BY l.created_at DESC, l.id DESC LIMIT :limit OFFSET :offset';

        $stmt = $this->pdo->prepare($sql);
        foreach ($params as $k => $v) {
            $stmt->bindValue($k, $v);
        }
        $stmt->bindValue('limit', $limit, PDO::PARAM_INT);
        $stmt->bindValue('offset', $offset, PDO::PARAM_INT);
        $stmt->execute();
        return $stmt->fetchAll();
    }

    /** @return array<string, mixed>|null Detail lengkap + riwayat */
    public function cariById(int $id): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT l.*, a.kode_inventaris AS alat_kode, a.nama AS alat_nama, v.nama AS diverifikasi_oleh_nama
             FROM laporan_kerusakan l
             LEFT JOIN alat a ON a.id = l.alat_id
             LEFT JOIN users v ON v.id = l.diverifikasi_oleh
             WHERE l.id = :id'
        );
        $stmt->execute(['id' => $id]);
        $laporan = $stmt->fetch();
        if ($laporan === false) {
            return null;
        }
        $laporan['riwayat'] = $this->riwayat($id);
        return $laporan;
    }

    /** @return list<array<string, mixed>> */
    public function riwayat(int $laporanId): array
    {
        $stmt = $this->pdo->prepare(
            'SELECT r.id, r.status_lama, r.status_baru, r.catatan, r.penugasan_id, r.created_at,
                    r.diubah_oleh, u.nama AS diubah_oleh_nama
             FROM riwayat_status_laporan r
             LEFT JOIN users u ON u.id = r.diubah_oleh
             WHERE r.laporan_id = :id
             ORDER BY r.created_at, r.id'
        );
        $stmt->execute(['id' => $laporanId]);
        return $stmt->fetchAll();
    }

    // -----------------------------------------------------------------
    // Tahap 7: pengelolaan laporan oleh admin
    // -----------------------------------------------------------------
    public const STATUS = ['Menunggu Verifikasi', 'Diverifikasi', 'Ditolak', 'Ditugaskan', 'Dalam Perbaikan', 'Selesai'];

    /** Escape wildcard LIKE (%, _, \) agar kata kunci dicari apa adanya. */
    public static function escapeLike(string $teks): string
    {
        return addcslashes($teks, '\%_');
    }

    /**
     * Daftar laporan untuk admin + teknisi yang sedang menangani.
     *
     * @param array{status?: ?string, kategori?: ?string, urgensi?: ?string, dari?: ?string, sampai?: ?string, q?: ?string} $filter
     *        dari/sampai = tanggal laporan dikirim (YYYY-MM-DD, WITA, inklusif)
     * @return array{data: list<array<string, mixed>>, total: int}
     */
    public function cari(array $filter, int $limit, int $offset): array
    {
        $where = [];
        $params = [];
        foreach (['status' => 'l.status', 'kategori' => 'l.kategori_fasilitas', 'urgensi' => 'l.tingkat_urgensi'] as $kunci => $kolom) {
            if (($filter[$kunci] ?? null) !== null) {
                $where[] = "{$kolom} = :{$kunci}";
                $params[$kunci] = $filter[$kunci];
            }
        }
        if (($filter['dari'] ?? null) !== null) {
            $where[] = 'l.created_at >= :dari';
            $params['dari'] = $filter['dari'] . ' 00:00:00';
        }
        if (($filter['sampai'] ?? null) !== null) {
            $where[] = 'l.created_at < DATE_ADD(:sampai, INTERVAL 1 DAY)';
            $params['sampai'] = $filter['sampai'];
        }
        if (($filter['q'] ?? null) !== null) {
            $pola = '%' . self::escapeLike($filter['q']) . '%';
            $where[] = '(l.nama_pelapor LIKE :q1 OR l.lokasi_gedung LIKE :q2 OR l.deskripsi_laporan LIKE :q3 OR CAST(l.id AS CHAR) = :qid)';
            $params += ['q1' => $pola, 'q2' => $pola, 'q3' => $pola, 'qid' => ltrim($filter['q'], '#')];
        }
        $sqlWhere = $where === [] ? '' : ' WHERE ' . implode(' AND ', $where);

        $hitung = $this->pdo->prepare('SELECT COUNT(*) FROM laporan_kerusakan l' . $sqlWhere);
        $hitung->execute($params);
        $total = (int) $hitung->fetchColumn();

        $stmt = $this->pdo->prepare(
            'SELECT ' . self::KOLOM_RINGKAS . ', (l.bukti_kerusakan IS NOT NULL) AS ada_bukti,
                    p.id AS penugasan_aktif_id, p.status_pekerjaan, t.id AS teknisi_id, t.nama AS teknisi_nama
             FROM laporan_kerusakan l
             LEFT JOIN penugasan_teknisi p ON p.laporan_id = l.id AND p.aktif_flag = 1
             LEFT JOIN users t ON t.id = p.teknisi_id'
            . $sqlWhere . ' ORDER BY l.created_at DESC, l.id DESC LIMIT :limit OFFSET :offset'
        );
        foreach ($params as $k => $v) {
            $stmt->bindValue($k, $v);
        }
        $stmt->bindValue('limit', $limit, PDO::PARAM_INT);
        $stmt->bindValue('offset', $offset, PDO::PARAM_INT);
        $stmt->execute();
        return ['data' => $stmt->fetchAll(), 'total' => $total];
    }

    /** @return array<string, int> jumlah per status (semua status selalu ada) + total */
    public function ringkasan(): array
    {
        $hasil = array_fill_keys(self::STATUS, 0);
        foreach ($this->pdo->query('SELECT status, COUNT(*) AS n FROM laporan_kerusakan GROUP BY status')->fetchAll() as $b) {
            $hasil[$b['status']] = (int) $b['n'];
        }
        return $hasil;
    }

    /** Baris laporan dikunci FOR UPDATE (wajib di dalam transaksi). */
    public function kunci(int $id): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id, status, kategori_fasilitas, lokasi_gedung FROM laporan_kerusakan WHERE id = :id FOR UPDATE'
        );
        $stmt->execute(['id' => $id]);
        $baris = $stmt->fetch();
        return $baris === false ? null : $baris;
    }

    public function ubahStatus(int $id, string $status): void
    {
        $stmt = $this->pdo->prepare('UPDATE laporan_kerusakan SET status = :status WHERE id = :id');
        $stmt->execute(['status' => $status, 'id' => $id]);
    }

    /** Menyimpan keputusan verifikasi (Diverifikasi / Ditolak). */
    public function simpanVerifikasi(int $id, string $status, int $adminId, ?string $catatan, ?int $alatId): void
    {
        $stmt = $this->pdo->prepare(
            'UPDATE laporan_kerusakan
             SET status = :status, diverifikasi_oleh = :admin, diverifikasi_pada = NOW(),
                 catatan_verifikasi = :catatan, alat_id = COALESCE(:alat, alat_id)
             WHERE id = :id'
        );
        $stmt->execute(['status' => $status, 'admin' => $adminId, 'catatan' => $catatan, 'alat' => $alatId, 'id' => $id]);
    }

    /** Path relatif file bukti (hanya untuk endpoint bukti yang berotorisasi). */
    public function pathBukti(int $id): ?string
    {
        $stmt = $this->pdo->prepare('SELECT bukti_kerusakan FROM laporan_kerusakan WHERE id = :id');
        $stmt->execute(['id' => $id]);
        $nilai = $stmt->fetchColumn();
        return is_string($nilai) && $nilai !== '' ? $nilai : null;
    }

    public function ada(int $id): bool
    {
        $stmt = $this->pdo->prepare('SELECT 1 FROM laporan_kerusakan WHERE id = :id');
        $stmt->execute(['id' => $id]);
        return $stmt->fetchColumn() !== false;
    }
}
