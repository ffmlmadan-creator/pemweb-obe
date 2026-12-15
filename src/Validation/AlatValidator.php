<?php
declare(strict_types=1);

namespace Siperka\Validation;

use Siperka\Exceptions\ApiException;

/**
 * Aturan validasi tabel `alat` (lihat database/DATA_DICTIONARY.md bagian 2).
 * Field `id`, `kode_inventaris`, `created_at`, `updated_at` dikelola sistem
 * dan diabaikan bila dikirim klien.
 */
final class AlatValidator
{
    public const KATEGORI = ['Elektronik', 'Komputer', 'Jaringan', 'Furnitur', 'Kelistrikan', 'Sanitasi'];
    public const KONDISI = ['Baik', 'Perlu Cek', 'Rusak'];
    public const FIELD_EDIT = ['nama', 'kategori', 'jumlah', 'kondisi', 'lokasi'];

    private const JUMLAH_MAKS = 4294967295; // INT UNSIGNED

    /**
     * POST: nama, kategori, jumlah, lokasi wajib; kondisi default 'Baik'.
     * @param array<string, mixed> $input
     * @return array{nama: string, kategori: string, jumlah: int, kondisi: string, lokasi: string}
     */
    public static function untukBuat(array $input): array
    {
        $v = new Validator($input);
        $data = [
            'nama' => $v->teks('nama', 'Nama alat', true, 1, 120),
            'kategori' => $v->pilihan('kategori', 'Kategori', self::KATEGORI, true),
            'jumlah' => $v->bilanganBulat('jumlah', 'Jumlah', true, 0, self::JUMLAH_MAKS),
            'kondisi' => $v->pilihan('kondisi', 'Kondisi', self::KONDISI, false, 'Baik'),
            'lokasi' => $v->teks('lokasi', 'Lokasi', true, 1, 150),
        ];
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }
        return $data;
    }

    /**
     * PUT ($parsial = false): kelima field wajib (penggantian penuh).
     * PATCH ($parsial = true): hanya field yang dikirim yang divalidasi, minimal satu.
     * @param array<string, mixed> $input
     * @return array<string, string|int>
     */
    public static function untukPerbarui(array $input, bool $parsial): array
    {
        $v = new Validator($input);
        $data = [];
        foreach (self::FIELD_EDIT as $field) {
            if ($parsial && !$v->ada($field)) {
                continue;
            }
            $data[$field] = match ($field) {
                'nama' => $v->teks('nama', 'Nama alat', true, 1, 120),
                'kategori' => $v->pilihan('kategori', 'Kategori', self::KATEGORI, true),
                'jumlah' => $v->bilanganBulat('jumlah', 'Jumlah', true, 0, self::JUMLAH_MAKS),
                'kondisi' => $v->pilihan('kondisi', 'Kondisi', self::KONDISI, true),
                'lokasi' => $v->teks('lokasi', 'Lokasi', true, 1, 150),
            };
        }
        if ($parsial && $data === [] && $v->lolos()) {
            throw ApiException::validation(
                ['_body' => 'Kirim minimal satu field: ' . implode(', ', self::FIELD_EDIT) . '.'],
                'Tidak ada data yang diperbarui'
            );
        }
        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }
        return $data;
    }

    /** Filter GET ?kategori= ; string kosong = tanpa filter. */
    public static function filterKategori(mixed $nilai): ?string
    {
        if ($nilai === null || $nilai === '') {
            return null;
        }
        if (!is_string($nilai) || !in_array($nilai, self::KATEGORI, true)) {
            throw ApiException::validation(
                ['kategori' => 'Kategori tidak valid. Pilihan: ' . implode(', ', self::KATEGORI) . '.']
            );
        }
        return $nilai;
    }
}
