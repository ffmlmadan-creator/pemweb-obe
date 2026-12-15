<?php
declare(strict_types=1);

namespace Siperka\Layanan;

/**
 * Penanda kecocokan kategori kerusakan (formulir laporan) dengan tag keahlian
 * teknisi (tabel keahlian). HANYA saran tampilan untuk admin; teknisi tidak
 * pernah dipilih otomatis. Kategori tanpa keahlian padanan (mis. furnitur)
 * tidak menandai siapa pun sebagai "sesuai".
 */
final class KecocokanKeahlian
{
    /** kategori_fasilitas laporan => nama keahlian (keahlian.nama) yang relevan */
    public const PETA = [
        'kelistrikan' => ['Kelistrikan'],
        'jaringan' => ['Jaringan'],
        'elektronik' => ['Komputer', 'AC'],
        'sanitasi' => ['Plumbing'],
        'furnitur' => [],
    ];

    /** @return list<string> */
    public static function untukKategori(?string $kategori): array
    {
        return self::PETA[$kategori ?? ''] ?? [];
    }

    /** @param list<string> $keahlianTeknisi */
    public static function sesuai(?string $kategori, array $keahlianTeknisi): bool
    {
        return array_intersect(self::untukKategori($kategori), $keahlianTeknisi) !== [];
    }
}
