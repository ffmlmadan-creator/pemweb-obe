<?php
declare(strict_types=1);

namespace Siperka\Validation;

use DateTimeImmutable;

/**
 * Validator sederhana: setiap aturan membaca satu field dari input,
 * mengembalikan nilai yang sudah dinormalisasi, dan mencatat pesan error.
 * Tipe data dicek ketat (mis. angka 5.5, true, atau "12abc" bukan bilangan bulat).
 */
final class Validator
{
    /** @var array<string, string> */
    private array $errors = [];

    /** @param array<string, mixed> $input */
    public function __construct(private readonly array $input)
    {
    }

    public function ada(string $field): bool
    {
        return array_key_exists($field, $this->input);
    }

    /** @return array<string, string> */
    public function errors(): array
    {
        return $this->errors;
    }

    public function lolos(): bool
    {
        return $this->errors === [];
    }

    public function tambahError(string $field, string $pesan): void
    {
        $this->errors[$field] ??= $pesan;
    }

    /** Teks satu baris (atau multi-baris bila $multiBaris), di-trim, panjang dihitung per karakter UTF-8. */
    public function teks(string $field, string $label, bool $wajib, int $min, int $max, bool $multiBaris = false): ?string
    {
        $nilai = $this->input[$field] ?? null;
        if ($nilai === null || (is_string($nilai) && trim($nilai) === '')) {
            if ($wajib) {
                $this->tambahError($field, "{$label} wajib diisi.");
            }
            return null;
        }
        if (!is_string($nilai)) {
            $this->tambahError($field, "{$label} harus berupa teks.");
            return null;
        }
        if (!mb_check_encoding($nilai, 'UTF-8')) {
            $this->tambahError($field, "{$label} mengandung karakter tidak valid.");
            return null;
        }
        $nilai = trim($nilai);
        $polaKontrol = $multiBaris ? '/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/u' : '/[\x00-\x1F\x7F]/u';
        if (preg_match($polaKontrol, $nilai) === 1) {
            $this->tambahError($field, "{$label} mengandung karakter tidak valid.");
            return null;
        }
        $panjang = mb_strlen($nilai);
        if ($panjang < $min) {
            $this->tambahError($field, "{$label} minimal {$min} karakter.");
            return null;
        }
        if ($panjang > $max) {
            $this->tambahError($field, "{$label} maksimal {$max} karakter.");
            return null;
        }
        return $nilai;
    }

    /** @param list<string> $opsi */
    public function pilihan(string $field, string $label, array $opsi, bool $wajib, ?string $default = null): ?string
    {
        $nilai = $this->input[$field] ?? null;
        if ($nilai === null || $nilai === '') {
            if ($wajib && $default === null) {
                $this->tambahError($field, "{$label} wajib dipilih.");
            }
            return $default;
        }
        if (!is_string($nilai) || !in_array($nilai, $opsi, true)) {
            $this->tambahError($field, "{$label} tidak valid. Pilihan: " . implode(', ', $opsi) . '.');
            return null;
        }
        return $nilai;
    }

    public function bilanganBulat(string $field, string $label, bool $wajib, int $min, int $max): ?int
    {
        $nilai = $this->input[$field] ?? null;
        if ($nilai === null || $nilai === '') {
            if ($wajib) {
                $this->tambahError($field, "{$label} wajib diisi.");
            }
            return null;
        }
        if (is_string($nilai) && preg_match('/^\s*-?\d{1,19}\s*$/', $nilai) === 1) {
            $nilai = filter_var(trim($nilai), FILTER_VALIDATE_INT);
        }
        if (!is_int($nilai)) {
            $this->tambahError($field, "{$label} harus berupa bilangan bulat.");
            return null;
        }
        if ($nilai < $min || $nilai > $max) {
            $this->tambahError($field, "{$label} harus antara {$min} dan {$max}.");
            return null;
        }
        return $nilai;
    }

    public function email(string $field, string $label, bool $wajib, int $max): ?string
    {
        $nilai = $this->teks($field, $label, $wajib, 1, $max);
        if ($nilai === null) {
            return null;
        }
        if (filter_var($nilai, FILTER_VALIDATE_EMAIL) === false) {
            $this->tambahError($field, "Format {$label} tidak valid.");
            return null;
        }
        return $nilai;
    }

    /** Tanggal format YYYY-MM-DD yang benar-benar ada di kalender; opsional tidak boleh melewati $batasAtas. */
    public function tanggal(string $field, string $label, bool $wajib, ?DateTimeImmutable $batasAtas = null): ?string
    {
        $nilai = $this->teks($field, $label, $wajib, 10, 10);
        if ($nilai === null) {
            return null;
        }
        $tgl = DateTimeImmutable::createFromFormat('!Y-m-d', $nilai);
        if ($tgl === false || $tgl->format('Y-m-d') !== $nilai) {
            $this->tambahError($field, "{$label} harus berformat YYYY-MM-DD yang valid.");
            return null;
        }
        if ($batasAtas !== null && $nilai > $batasAtas->format('Y-m-d')) {
            $this->tambahError($field, "{$label} tidak boleh melebihi hari ini.");
            return null;
        }
        return $nilai;
    }

    /** Teks dengan pola regex tambahan. */
    public function pola(string $field, string $label, bool $wajib, int $min, int $max, string $regex, string $pesanPola): ?string
    {
        $nilai = $this->teks($field, $label, $wajib, $min, $max);
        if ($nilai !== null && preg_match($regex, $nilai) !== 1) {
            $this->tambahError($field, $pesanPola);
            return null;
        }
        return $nilai;
    }
}
