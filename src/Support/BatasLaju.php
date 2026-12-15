<?php
declare(strict_types=1);

namespace Siperka\Support;

use PDO;

/**
 * Rate limiting berbasis database (fixed window), aman untuk request bersamaan.
 *
 * - Penghitung dinaikkan secara atomik:
 *   INSERT ... ON DUPLICATE KEY UPDATE jumlah = LAST_INSERT_ID(jumlah + 1)
 * - Kunci disimpan sebagai HMAC-SHA256(rahasia, kebijakan|sumber): alamat IP
 *   mentah tidak pernah disimpan, dan tanpa rahasia hash tidak dapat
 *   dicocokkan balik ke IP.
 * - Baris kedaluwarsa dibersihkan secara berkala (probabilistik).
 */
final class BatasLaju
{
    private const PELUANG_BERSIH = 50;        // ~1 dari 50 panggilan membersihkan baris lama
    private const SIMPAN_MAKS_DETIK = 86400;  // baris > 1 hari dihapus

    public function __construct(private readonly PDO $pdo, private readonly string $rahasia)
    {
    }

    /**
     * Mencatat satu kejadian dan memeriksa batas.
     *
     * @return int 0 bila masih diizinkan; selain itu jumlah detik sampai jendela berikutnya
     */
    public function catat(string $kebijakan, string $sumber, int $maks, int $detik, ?int $sekarang = null): int
    {
        if ($maks <= 0 || $detik <= 0) {
            return 0; // kebijakan dinonaktifkan
        }
        $sekarang ??= time();
        $mulai = $sekarang - ($sekarang % $detik);
        $kunci = hash_hmac('sha256', $kebijakan . '|' . $sumber, $this->rahasia);

        $stmt = $this->pdo->prepare(
            'INSERT INTO batas_laju (kunci_hash, jendela_mulai, jumlah) VALUES (:kunci, :mulai, 1)
             ON DUPLICATE KEY UPDATE jumlah = LAST_INSERT_ID(jumlah + 1)'
        );
        $stmt->execute(['kunci' => $kunci, 'mulai' => $mulai]);
        // rowCount: 1 = baris baru (jumlah 1), 2 = diperbarui (nilai via LAST_INSERT_ID)
        $jumlah = $stmt->rowCount() === 1 ? 1 : (int) $this->pdo->query('SELECT LAST_INSERT_ID()')->fetchColumn();

        if (random_int(1, self::PELUANG_BERSIH) === 1) {
            $hapus = $this->pdo->prepare('DELETE FROM batas_laju WHERE jendela_mulai < :batas');
            $hapus->execute(['batas' => $sekarang - self::SIMPAN_MAKS_DETIK]);
        }

        return $jumlah > $maks ? max(1, $mulai + $detik - $sekarang) : 0;
    }

    /** Menghapus hitungan jendela berjalan (mis. setelah login berhasil). */
    public function reset(string $kebijakan, string $sumber, int $detik, ?int $sekarang = null): void
    {
        if ($detik <= 0) {
            return;
        }
        $sekarang ??= time();
        $stmt = $this->pdo->prepare('DELETE FROM batas_laju WHERE kunci_hash = :kunci AND jendela_mulai = :mulai');
        $stmt->execute([
            'kunci' => hash_hmac('sha256', $kebijakan . '|' . $sumber, $this->rahasia),
            'mulai' => $sekarang - ($sekarang % $detik),
        ]);
    }

    /**
     * Mengurai kebijakan "maks/detik" dari env, mis. "60/600".
     * "0" atau "0/600" menonaktifkan kebijakan. Nilai tidak valid -> default.
     *
     * @return array{0: int, 1: int}
     */
    public static function kebijakan(string $nilaiEnv, string $bawaan): array
    {
        $nilai = trim($nilaiEnv) === '' ? $bawaan : trim($nilaiEnv);
        if ($nilai === '0') {
            return [0, 0];
        }
        if (preg_match('#^(\d{1,6})/(\d{1,6})$#', $nilai, $m) !== 1 || (int) $m[2] === 0) {
            error_log("[SIPERKA] Kebijakan rate limit tidak valid: '{$nilai}', memakai '{$bawaan}'");
            return self::kebijakan($bawaan, $bawaan);
        }
        return [(int) $m[1], (int) $m[2]];
    }

    /**
     * Rahasia HMAC: env RATE_LIMIT_SECRET (>= 32 karakter) bila ada; bila tidak,
     * dibuat acak sekali dan disimpan di file berizin terbatas (folder storage/
     * diblokir dari web dan diabaikan Git).
     */
    public static function rahasia(string $nilaiEnv, string $fileCadangan): string
    {
        if (strlen($nilaiEnv) >= 32) {
            return $nilaiEnv;
        }
        if (is_file($fileCadangan)) {
            $isi = trim((string) file_get_contents($fileCadangan));
            if (strlen($isi) >= 32) {
                return $isi;
            }
        }
        $folder = dirname($fileCadangan);
        if (!is_dir($folder)) {
            @mkdir($folder, 0750, true);
        }
        // Mode 'x' = buat eksklusif: hanya satu request yang menulis; request
        // bersamaan lain gagal membuka lalu membaca rahasia yang sama.
        $handle = @fopen($fileCadangan, 'x');
        if ($handle !== false) {
            fwrite($handle, bin2hex(random_bytes(32)));
            fclose($handle);
            @chmod($fileCadangan, 0600);
        }
        $isi = trim((string) @file_get_contents($fileCadangan));
        if (strlen($isi) < 32) {
            throw new \RuntimeException('Rahasia rate limit tidak dapat dibuat/dibaca.');
        }
        return $isi;
    }

    /** Konversi sisa detik rate limit ke menit tunggu (minimal 1 menit). */
    public static function menitTunggu(int $detik): int
    {
        return max(1, (int) ceil($detik / 60));
    }
}
