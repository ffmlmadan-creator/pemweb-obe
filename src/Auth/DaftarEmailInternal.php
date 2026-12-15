<?php
declare(strict_types=1);

namespace Siperka\Auth;

/**
 * Allowlist alamat email yang BOLEH memiliki / memakai akun internal
 * (admin & teknisi). Sumber: env INTERNAL_EMAIL_ALLOWLIST, berisi alamat
 * email LENGKAP dipisah koma, titik koma, spasi, atau baris baru.
 *
 * - Tidak ada pola domain/wildcard: hanya alamat yang ditulis persis yang diizinkan.
 * - Daftar kosong = TIDAK ADA yang diizinkan (fail-closed).
 * - Entri yang bukan alamat email valid diabaikan (dicatat ke error_log).
 * - Normalisasi yang sama dipakai di login, otorisasi per request, dan CLI
 *   pembuatan akun: trim + huruf kecil.
 */
final class DaftarEmailInternal
{
    /** @var array<string, true> */
    private array $alamat = [];

    /** @param iterable<string> $alamat */
    public function __construct(iterable $alamat)
    {
        foreach ($alamat as $entri) {
            $email = self::normalisasi((string) $entri);
            if ($email === '') {
                continue;
            }
            if (str_contains($email, '*')) {
                error_log('[SIPERKA] Wildcard tidak didukung di INTERNAL_EMAIL_ALLOWLIST; tulis alamat lengkap. Entri diabaikan.');
                continue;
            }
            if (!self::formatValid($email)) {
                error_log('[SIPERKA] Entri INTERNAL_EMAIL_ALLOWLIST bukan alamat email valid, diabaikan.');
                continue;
            }
            $this->alamat[$email] = true;
        }
    }

    public static function dariEnv(string $nilaiEnv): self
    {
        return new self(preg_split('/[\s,;]+/', $nilaiEnv, -1, PREG_SPLIT_NO_EMPTY) ?: []);
    }

    /** trim + huruf kecil (ASCII). Alamat non-ASCII ditolak oleh formatValid(). */
    public static function normalisasi(string $email): string
    {
        return strtolower(trim($email));
    }

    public static function formatValid(string $email): bool
    {
        return strlen($email) <= 190 && filter_var($email, FILTER_VALIDATE_EMAIL) !== false;
    }

    public function diizinkan(string $email): bool
    {
        return isset($this->alamat[self::normalisasi($email)]);
    }

    public function jumlah(): int
    {
        return count($this->alamat);
    }
}
