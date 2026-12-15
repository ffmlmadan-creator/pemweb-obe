<?php
declare(strict_types=1);

namespace Siperka\Repositories;

use PDO;
use PDOException;
use Siperka\Exceptions\ApiException;
use Throwable;

/**
 * Akses data tabel `alat`. Seluruh query memakai prepared statement;
 * nama kolom dinamis hanya berasal dari whitelist KOLOM_EDIT.
 */
class AlatRepository
{
    private const KOLOM = 'id, kode_inventaris, nama, kategori, jumlah, kondisi, lokasi, created_at, updated_at';
    private const KOLOM_EDIT = ['nama', 'kategori', 'jumlah', 'kondisi', 'lokasi'];
    private const PREFIX_KODE = 'INV-';
    private const SEQUENCE = 'alat_inventaris'; // baris di tabel urutan_kode
    private const PERCOBAAN_KODE = 5;

    public function __construct(private readonly PDO $pdo)
    {
    }

    /** @return list<array<string, mixed>> */
    public function semua(?string $kategori = null): array
    {
        if ($kategori === null) {
            return $this->pdo->query('SELECT ' . self::KOLOM . ' FROM alat ORDER BY id DESC')->fetchAll();
        }
        $stmt = $this->pdo->prepare('SELECT ' . self::KOLOM . ' FROM alat WHERE kategori = :kategori ORDER BY id DESC');
        $stmt->execute(['kategori' => $kategori]);
        return $stmt->fetchAll();
    }

    /** @return array<string, mixed>|null */
    public function cariById(int $id): ?array
    {
        $stmt = $this->pdo->prepare('SELECT ' . self::KOLOM . ' FROM alat WHERE id = :id');
        $stmt->execute(['id' => $id]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    public function ada(int $id): bool
    {
        $stmt = $this->pdo->prepare('SELECT 1 FROM alat WHERE id = :id');
        $stmt->execute(['id' => $id]);
        return $stmt->fetchColumn() !== false;
    }

    /**
     * INSERT alat baru dengan kode_inventaris dari sequence `urutan_kode`
     * (INV-001, INV-002, ...). Penerbitan nomor + INSERT berada dalam SATU
     * transaksi:
     *  - Row lock pada baris sequence membuat request bersamaan antre,
     *    sehingga tidak ada dua request yang memperoleh nomor sama.
     *  - Bila INSERT gagal, kenaikan sequence ikut di-rollback: tidak ada
     *    duplikasi dan tidak ada nomor "terbit" tanpa data.
     *  - Sequence tidak bergantung pada isi tabel alat; menghapus alat tidak
     *    membuat nomornya tersedia kembali.
     *  - Bila nomor ternyata sudah dipakai baris lain (data lama/manual),
     *    nomor itu dilewati (tidak dipakai ulang) dan nomor berikutnya diambil.
     * Bila PDO sudah berada dalam transaksi (mis. pengujian), dipakai SAVEPOINT.
     *
     * @param array{nama: string, kategori: string, jumlah: int, kondisi: string, lokasi: string} $data
     * @return array<string, mixed>
     */
    public function buat(array $data): array
    {
        $bersarang = $this->pdo->inTransaction();
        $bersarang ? $this->pdo->exec('SAVEPOINT sp_alat_buat') : $this->pdo->beginTransaction();

        try {
            $stmt = $this->pdo->prepare(
                'INSERT INTO alat (kode_inventaris, nama, kategori, jumlah, kondisi, lokasi)
                 VALUES (:kode, :nama, :kategori, :jumlah, :kondisi, :lokasi)'
            );

            $idBaru = null;
            for ($percobaan = 1; $percobaan <= self::PERCOBAAN_KODE; $percobaan++) {
                $kode = $this->terbitkanKode();
                try {
                    $stmt->execute([
                        'kode' => $kode,
                        'nama' => $data['nama'],
                        'kategori' => $data['kategori'],
                        'jumlah' => $data['jumlah'],
                        'kondisi' => $data['kondisi'],
                        'lokasi' => $data['lokasi'],
                    ]);
                } catch (PDOException $e) {
                    if (self::duplikatKode($e)) {
                        continue; // nomor sudah dipakai baris lain -> lewati, ambil nomor berikutnya
                    }
                    throw $e;
                }
                $idBaru = (int) $this->pdo->lastInsertId();
                break;
            }
            if ($idBaru === null) {
                throw ApiException::conflict('Kode inventaris bentrok dengan data lain. Silakan coba lagi.');
            }

            $baru = $this->cariById($idBaru);
            if ($baru === null) {
                throw new \RuntimeException('Data alat yang baru disimpan tidak ditemukan kembali.');
            }

            $bersarang ? $this->pdo->exec('RELEASE SAVEPOINT sp_alat_buat') : $this->pdo->commit();
            return $baru;
        } catch (Throwable $e) {
            if ($bersarang) {
                $this->pdo->exec('ROLLBACK TO SAVEPOINT sp_alat_buat');
            } elseif ($this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            throw $e;
        }
    }

    /**
     * Menaikkan sequence secara atomik dan mengembalikan kode baru.
     * UPDATE ... LAST_INSERT_ID(expr) mengunci baris sequence sampai transaksi
     * selesai; nilai LAST_INSERT_ID() bersifat per-koneksi.
     */
    protected function terbitkanKode(): string
    {
        $stmt = $this->pdo->prepare(
            'UPDATE urutan_kode SET nilai_terakhir = LAST_INSERT_ID(nilai_terakhir + 1) WHERE nama = :nama'
        );
        $stmt->execute(['nama' => self::SEQUENCE]);
        if ($stmt->rowCount() !== 1) {
            throw new \RuntimeException(
                'Sequence urutan_kode "' . self::SEQUENCE . '" belum ada. Jalankan migration 2026_11_14_002.'
            );
        }
        $nomor = (int) $this->pdo->query('SELECT LAST_INSERT_ID()')->fetchColumn();
        return sprintf('%s%03d', self::PREFIX_KODE, $nomor);
    }

    /** Nomor terakhir yang sudah diterbitkan (untuk pengujian/diagnosis). */
    public function nomorTerakhir(): ?int
    {
        $stmt = $this->pdo->prepare('SELECT nilai_terakhir FROM urutan_kode WHERE nama = :nama');
        $stmt->execute(['nama' => self::SEQUENCE]);
        $nilai = $stmt->fetchColumn();
        return $nilai === false ? null : (int) $nilai;
    }

    /**
     * @param array<string, string|int> $data Hanya kolom dari KOLOM_EDIT
     * @return array<string, mixed>|null null bila id tidak ada
     */
    public function perbarui(int $id, array $data): ?array
    {
        $set = [];
        $params = ['id' => $id];
        foreach (self::KOLOM_EDIT as $kolom) {
            if (array_key_exists($kolom, $data)) {
                $set[] = "{$kolom} = :{$kolom}";
                $params[$kolom] = $data[$kolom];
            }
        }
        if ($set === []) {
            return $this->cariById($id);
        }

        $stmt = $this->pdo->prepare('UPDATE alat SET ' . implode(', ', $set) . ' WHERE id = :id');
        $stmt->execute($params);

        // rowCount() = 0 juga terjadi bila nilai tidak berubah, jadi baca ulang untuk memastikan.
        return $this->cariById($id);
    }

    public function jumlahLaporanTerkait(int $id): int
    {
        $stmt = $this->pdo->prepare('SELECT COUNT(*) FROM laporan_kerusakan WHERE alat_id = :id');
        $stmt->execute(['id' => $id]);
        return (int) $stmt->fetchColumn();
    }

    /**
     * @return bool false bila id tidak ada
     * @throws ApiException 409 bila alat masih dirujuk laporan
     */
    public function hapus(int $id): bool
    {
        if (!$this->ada($id)) {
            return false;
        }
        $terkait = $this->jumlahLaporanTerkait($id);
        if ($terkait > 0) {
            throw ApiException::conflict("Alat tidak dapat dihapus karena masih digunakan oleh {$terkait} laporan kerusakan.");
        }
        try {
            $stmt = $this->pdo->prepare('DELETE FROM alat WHERE id = :id');
            $stmt->execute(['id' => $id]);
        } catch (PDOException $e) {
            if (self::errnoMysql($e) === 1451) { // laporan baru masuk di antara pengecekan dan DELETE
                throw ApiException::conflict('Alat tidak dapat dihapus karena masih digunakan oleh laporan kerusakan.');
            }
            throw $e;
        }
        return $stmt->rowCount() > 0;
    }

    private static function duplikatKode(PDOException $e): bool
    {
        return self::errnoMysql($e) === 1062 && str_contains($e->getMessage(), 'uq_alat_kode_inventaris');
    }

    public static function errnoMysql(PDOException $e): ?int
    {
        return isset($e->errorInfo[1]) ? (int) $e->errorInfo[1] : null;
    }
}
