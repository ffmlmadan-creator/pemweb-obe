<?php
declare(strict_types=1);

namespace Siperka\Repositories;

use PDO;

/**
 * Akses tabel `penugasan_teknisi`.
 *
 * Aturan data (migration 004):
 *  - Maksimal SATU penugasan aktif (Ditugaskan/Dikerjakan) per laporan,
 *    dijamin UNIQUE uq_penugasan_aktif (laporan_id, aktif_flag).
 *  - Penugasan tidak pernah dihapus; pergantian teknisi = 'Dibatalkan'.
 *  - catatan_penugasan = catatan admin, catatan_pengerjaan = catatan teknisi.
 *
 * Semua query milik teknisi menyaring `teknisi_id` dari SESSION (bukan dari
 * input browser), sehingga ID penugasan teknisi lain tidak pernah terbaca.
 */
class PenugasanRepository
{
    public const STATUS = ['Ditugaskan', 'Dikerjakan', 'Selesai', 'Dibatalkan'];
    /** Penugasan yang masih memberi akses teknisi ke detail & bukti laporan */
    public const STATUS_BERAKSES = ['Ditugaskan', 'Dikerjakan', 'Selesai'];

    public function __construct(private readonly PDO $pdo)
    {
    }

    /** @return array<string, mixed>|null baris penugasan, dikunci FOR UPDATE */
    public function kunci(int $id): ?array
    {
        $stmt = $this->pdo->prepare('SELECT * FROM penugasan_teknisi WHERE id = :id FOR UPDATE');
        $stmt->execute(['id' => $id]);
        $baris = $stmt->fetch();
        return $baris === false ? null : $baris;
    }

    /** Penugasan milik teknisi tertentu (tanpa kunci); null bila bukan miliknya. */
    public function milikTeknisi(int $id, int $teknisiId): ?array
    {
        $stmt = $this->pdo->prepare('SELECT * FROM penugasan_teknisi WHERE id = :id AND teknisi_id = :teknisi');
        $stmt->execute(['id' => $id, 'teknisi' => $teknisiId]);
        $baris = $stmt->fetch();
        return $baris === false ? null : $baris;
    }

    /** @return array<string, mixed>|null penugasan aktif sebuah laporan + nama teknisi */
    public function aktifUntukLaporan(int $laporanId, bool $kunci = false): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT p.*, u.nama AS teknisi_nama
             FROM penugasan_teknisi p
             JOIN users u ON u.id = p.teknisi_id
             WHERE p.laporan_id = :laporan AND p.aktif_flag = 1'
            . ($kunci ? ' FOR UPDATE' : '')
        );
        $stmt->execute(['laporan' => $laporanId]);
        $baris = $stmt->fetch();
        return $baris === false ? null : $baris;
    }

    public function buat(int $laporanId, int $teknisiId, int $adminId, ?string $catatan): int
    {
        $stmt = $this->pdo->prepare(
            'INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh, ditugaskan_pada, status_pekerjaan, catatan_penugasan)
             VALUES (:laporan, :teknisi, :admin, NOW(), :status, :catatan)'
        );
        $stmt->execute([
            'laporan' => $laporanId,
            'teknisi' => $teknisiId,
            'admin' => $adminId,
            'status' => 'Ditugaskan',
            'catatan' => $catatan,
        ]);
        return (int) $this->pdo->lastInsertId();
    }

    public function ubahStatus(int $id, string $status): void
    {
        $stmt = $this->pdo->prepare('UPDATE penugasan_teknisi SET status_pekerjaan = :status WHERE id = :id');
        $stmt->execute(['status' => $status, 'id' => $id]);
    }

    public function ubahCatatanPengerjaan(int $id, ?string $catatan): void
    {
        $stmt = $this->pdo->prepare('UPDATE penugasan_teknisi SET catatan_pengerjaan = :catatan WHERE id = :id');
        $stmt->execute(['catatan' => $catatan, 'id' => $id]);
    }

    /**
     * Seluruh riwayat penugasan sebuah laporan (untuk admin), terbaru dulu.
     * mulai_pada / selesai_pada diturunkan dari riwayat_status_laporan.
     * @return list<array<string, mixed>>
     */
    public function riwayatLaporan(int $laporanId): array
    {
        $stmt = $this->pdo->prepare(
            "SELECT p.id, p.teknisi_id, t.nama AS teknisi_nama, p.ditugaskan_oleh, a.nama AS ditugaskan_oleh_nama,
                    p.ditugaskan_pada, p.status_pekerjaan, p.catatan_penugasan, p.catatan_pengerjaan, p.updated_at,
                    (SELECT MIN(r.created_at) FROM riwayat_status_laporan r
                      WHERE r.penugasan_id = p.id AND r.status_baru = 'Dalam Perbaikan') AS mulai_pada,
                    (SELECT MIN(r.created_at) FROM riwayat_status_laporan r
                      WHERE r.penugasan_id = p.id AND r.status_baru = 'Selesai') AS selesai_pada
             FROM penugasan_teknisi p
             JOIN users t ON t.id = p.teknisi_id
             JOIN users a ON a.id = p.ditugaskan_oleh
             WHERE p.laporan_id = :laporan
             ORDER BY p.ditugaskan_pada DESC, p.id DESC"
        );
        $stmt->execute(['laporan' => $laporanId]);
        return $stmt->fetchAll();
    }

    private const KOLOM_TUGAS = "p.id, p.laporan_id, p.status_pekerjaan, p.ditugaskan_pada, p.catatan_penugasan,
        p.catatan_pengerjaan, p.updated_at, a.nama AS ditugaskan_oleh_nama,
        l.kategori_fasilitas, l.tingkat_urgensi, l.jumlah_fasilitas, l.lokasi_gedung, l.tanggal_ditemukan,
        l.status AS status_laporan, l.created_at AS laporan_dibuat,
        (l.bukti_kerusakan IS NOT NULL) AS ada_bukti";

    /**
     * Daftar tugas MILIK teknisi (dengan ringkasan kerusakan, tanpa data pribadi pelapor).
     * @param array{status?: ?string, q?: ?string} $filter
     * @return list<array<string, mixed>>
     */
    public function daftarMilikTeknisi(int $teknisiId, array $filter = []): array
    {
        $where = ['p.teknisi_id = :teknisi'];
        $params = ['teknisi' => $teknisiId];
        if (($filter['status'] ?? null) !== null) {
            $where[] = 'p.status_pekerjaan = :status';
            $params['status'] = $filter['status'];
        }
        if (($filter['q'] ?? null) !== null) {
            $where[] = '(l.lokasi_gedung LIKE :q1 OR l.deskripsi_laporan LIKE :q2 OR CAST(l.id AS CHAR) = :qid)';
            $pola = '%' . LaporanRepository::escapeLike($filter['q']) . '%';
            $params += ['q1' => $pola, 'q2' => $pola, 'qid' => ltrim($filter['q'], '#')];
        }
        $stmt = $this->pdo->prepare(
            'SELECT ' . self::KOLOM_TUGAS . ', LEFT(l.deskripsi_laporan, 140) AS ringkasan_kerusakan
             FROM penugasan_teknisi p
             JOIN laporan_kerusakan l ON l.id = p.laporan_id
             JOIN users a ON a.id = p.ditugaskan_oleh
             WHERE ' . implode(' AND ', $where) . "
             ORDER BY FIELD(p.status_pekerjaan, 'Ditugaskan', 'Dikerjakan', 'Selesai', 'Dibatalkan'),
                      FIELD(l.tingkat_urgensi, 'tinggi', 'sedang', 'rendah'), p.ditugaskan_pada DESC, p.id DESC"
        );
        $stmt->execute($params);
        return $stmt->fetchAll();
    }

    /** @return array{Ditugaskan: int, Dikerjakan: int, Selesai: int, Dibatalkan: int} */
    public function ringkasanTeknisi(int $teknisiId): array
    {
        $stmt = $this->pdo->prepare(
            'SELECT status_pekerjaan, COUNT(*) AS n FROM penugasan_teknisi WHERE teknisi_id = :t GROUP BY status_pekerjaan'
        );
        $stmt->execute(['t' => $teknisiId]);
        $hasil = array_fill_keys(self::STATUS, 0);
        foreach ($stmt->fetchAll() as $b) {
            $hasil[$b['status_pekerjaan']] = (int) $b['n'];
        }
        return $hasil;
    }

    /**
     * Detail satu tugas MILIK teknisi. Penugasan yang sudah dibatalkan (laporan
     * dialihkan ke teknisi lain) tidak lagi memberi akses ke detail laporan.
     * @return array<string, mixed>|null
     */
    public function detailMilikTeknisi(int $id, int $teknisiId): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT ' . self::KOLOM_TUGAS . ', l.deskripsi_laporan, l.bukti_kerusakan
             FROM penugasan_teknisi p
             JOIN laporan_kerusakan l ON l.id = p.laporan_id
             JOIN users a ON a.id = p.ditugaskan_oleh
             WHERE p.id = :id AND p.teknisi_id = :teknisi AND p.status_pekerjaan IN (:s1, :s2, :s3)'
        );
        [$s1, $s2, $s3] = self::STATUS_BERAKSES;
        $stmt->execute(['id' => $id, 'teknisi' => $teknisiId, 's1' => $s1, 's2' => $s2, 's3' => $s3]);
        $baris = $stmt->fetch();
        return $baris === false ? null : $baris;
    }

    /** Riwayat status yang terkait penugasan ini saja (bukan milik teknisi lain). */
    public function riwayatPenugasan(int $penugasanId): array
    {
        $stmt = $this->pdo->prepare(
            'SELECT r.status_lama, r.status_baru, r.catatan, r.created_at, u.nama AS diubah_oleh_nama
             FROM riwayat_status_laporan r
             LEFT JOIN users u ON u.id = r.diubah_oleh
             WHERE r.penugasan_id = :p
             ORDER BY r.created_at, r.id'
        );
        $stmt->execute(['p' => $penugasanId]);
        return $stmt->fetchAll();
    }

    /** Teknisi boleh melihat bukti laporan bila punya penugasan berakses atas laporan itu. */
    public function teknisiBerhakAtasLaporan(int $laporanId, int $teknisiId): bool
    {
        [$s1, $s2, $s3] = self::STATUS_BERAKSES;
        $stmt = $this->pdo->prepare(
            'SELECT 1 FROM penugasan_teknisi
             WHERE laporan_id = :l AND teknisi_id = :t AND status_pekerjaan IN (:s1, :s2, :s3) LIMIT 1'
        );
        $stmt->execute(['l' => $laporanId, 't' => $teknisiId, 's1' => $s1, 's2' => $s2, 's3' => $s3]);
        return $stmt->fetchColumn() !== false;
    }
}
