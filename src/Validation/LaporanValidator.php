<?php
declare(strict_types=1);

namespace Siperka\Validation;

use DateTimeImmutable;
use Siperka\Exceptions\ApiException;

/**
 * Aturan validasi formulir pelaporan (index.html #lapor-form) sesuai
 * tabel `laporan_kerusakan` (database/DATA_DICTIONARY.md bagian 3).
 * Aturan minimal disamakan dengan validasi klien di js/app.js.
 */
final class LaporanValidator
{
    public const KATEGORI = ['kelistrikan', 'elektronik', 'furnitur', 'sanitasi', 'jaringan'];
    public const URGENSI = ['rendah', 'sedang', 'tinggi'];
    public const STATUS_AWAL = 'Menunggu Verifikasi';

    private const DESKRIPSI_MAKS = 5000;

    /**
     * @param array<string, mixed> $input
     * @return array{alat_id: ?int, nama_pelapor: string, identitas_nomor: string, email_pelapor: string,
     *   kategori_fasilitas: string, tingkat_urgensi: string, jumlah_fasilitas: int, lokasi_gedung: string,
     *   tanggal_ditemukan: string, deskripsi_laporan: string}
     */
    public static function untukBuat(array $input, ?DateTimeImmutable $hariIni = null): array
    {
        $hariIni ??= new DateTimeImmutable('today');
        $v = new Validator($input);

        $data = [
            'alat_id' => $v->bilanganBulat('alat_id', 'ID alat', false, 1, PHP_INT_MAX),
            'nama_pelapor' => $v->teks('nama_pelapor', 'Nama pelapor', true, 3, 100),
            'identitas_nomor' => $v->pola(
                'identitas_nomor', 'NPM / NIP', true, 1, 30,
                '/^\d[\d .\-]*$/',
                'NPM / NIP hanya boleh berisi angka (boleh dipisah spasi, titik, atau tanda hubung).'
            ),
            'email_pelapor' => $v->email('email_pelapor', 'Email', true, 190),
            'kategori_fasilitas' => $v->pilihan('kategori_fasilitas', 'Kategori kerusakan', self::KATEGORI, true),
            'tingkat_urgensi' => $v->pilihan('tingkat_urgensi', 'Tingkat urgensi', self::URGENSI, true),
            'jumlah_fasilitas' => $v->bilanganBulat('jumlah_fasilitas', 'Jumlah unit rusak', true, 1, 65535),
            'lokasi_gedung' => $v->teks('lokasi_gedung', 'Lokasi fasilitas', true, 1, 150),
            'tanggal_ditemukan' => $v->tanggal('tanggal_ditemukan', 'Tanggal ditemukan', true, $hariIni),
            'deskripsi_laporan' => $v->teks('deskripsi_laporan', 'Uraian masalah', true, 10, self::DESKRIPSI_MAKS, true),
        ];

        if (!$v->lolos()) {
            throw ApiException::validation($v->errors());
        }
        return $data;
    }
}
