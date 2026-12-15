<?php
declare(strict_types=1);

namespace Siperka\Repositories;

use PDO;

/**
 * Akses tabel `users` untuk autentikasi & otorisasi akun internal.
 * Tidak ada registrasi lewat HTTP: buat() hanya dipanggil CLI bin/buat_akun.php.
 */
class UserRepository
{
    public function __construct(private readonly PDO $pdo)
    {
    }

    public function emailTerdaftar(string $email): bool
    {
        $stmt = $this->pdo->prepare('SELECT 1 FROM users WHERE email = :email');
        $stmt->execute(['email' => $email]);
        return $stmt->fetchColumn() !== false;
    }

    /**
     * Membuat akun internal. HANYA dipanggil dari CLI bin/buat_akun.php
     * (tidak ada endpoint HTTP untuk registrasi akun).
     *
     * @return int id akun baru
     */
    public function buat(string $nama, string $email, string $passwordHash, string $role, ?string $nomorInduk): int
    {
        $stmt = $this->pdo->prepare(
            'INSERT INTO users (nama, nomor_induk, email, password_hash, role, status_akun)
             VALUES (:nama, :nomor_induk, :email, :password_hash, :role, :status)'
        );
        $stmt->execute([
            'nama' => $nama,
            'nomor_induk' => $nomorInduk,
            'email' => $email,
            'password_hash' => $passwordHash,
            'role' => $role,
            'status' => 'aktif',
        ]);
        return (int) $this->pdo->lastInsertId();
    }

    /**
     * Data untuk login. Pencarian email tidak peka huruf besar/kecil
     * (collation utf8mb4_unicode_ci), sejalan dengan normalisasi allowlist.
     *
     * @return array{id: int, nama: string, email: string, password_hash: string, role: string, status_akun: string}|null
     */
    public function cariUntukLogin(string $email): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id, nama, email, password_hash, role, status_akun FROM users WHERE email = :email LIMIT 1'
        );
        $stmt->execute(['email' => $email]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    /** @return array{id: int, nama: string, email: string, password_hash: string, role: string, status_akun: string}|null */
    public function cariUntukOtorisasi(int $id): ?array
    {
        $stmt = $this->pdo->prepare(
            'SELECT id, nama, email, password_hash, role, status_akun FROM users WHERE id = :id'
        );
        $stmt->execute(['id' => $id]);
        $row = $stmt->fetch();
        return $row === false ? null : $row;
    }

    /**
     * Semua akun teknisi + tag keahlian + jumlah penugasan aktif (beban kerja).
     * Penyaringan "teknisi aktif" (status_akun + allowlist) dilakukan pemanggil.
     *
     * @return list<array{id: int, nama: string, email: string, status_akun: string, keahlian: list<string>, beban_aktif: int}>
     */
    public function daftarTeknisi(): array
    {
        $baris = $this->pdo->query(
            "SELECT u.id, u.nama, u.email, u.status_akun,
                    GROUP_CONCAT(k.nama ORDER BY k.nama SEPARATOR '|') AS keahlian,
                    (SELECT COUNT(*) FROM penugasan_teknisi p WHERE p.teknisi_id = u.id AND p.aktif_flag = 1) AS beban_aktif
             FROM users u
             LEFT JOIN teknisi_keahlian tk ON tk.teknisi_id = u.id
             LEFT JOIN keahlian k ON k.id = tk.keahlian_id
             WHERE u.role = 'teknisi'
             GROUP BY u.id, u.nama, u.email, u.status_akun
             ORDER BY u.nama, u.id"
        )->fetchAll();

        return array_map(static fn (array $b): array => [
            'id' => (int) $b['id'],
            'nama' => (string) $b['nama'],
            'email' => (string) $b['email'],
            'status_akun' => (string) $b['status_akun'],
            'keahlian' => $b['keahlian'] === null ? [] : explode('|', (string) $b['keahlian']),
            'beban_aktif' => (int) $b['beban_aktif'],
        ], $baris);
    }

    /** Rehash transparan setelah login berhasil (bila algoritma/cost default berubah). */
    public function perbaruiHashPassword(int $id, string $hashLama, string $hashBaru): void
    {
        // Syarat hash lama sama: tidak menimpa password yang baru saja diganti proses lain.
        $stmt = $this->pdo->prepare(
            'UPDATE users SET password_hash = :baru WHERE id = :id AND password_hash = :lama'
        );
        $stmt->execute(['baru' => $hashBaru, 'id' => $id, 'lama' => $hashLama]);
    }
}
