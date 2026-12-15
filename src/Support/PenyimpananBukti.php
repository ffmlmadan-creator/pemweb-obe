<?php
declare(strict_types=1);

namespace Siperka\Support;

use finfo;
use RuntimeException;
use Siperka\Exceptions\ApiException;

/**
 * Menyimpan file bukti kerusakan (field formulir `bukti_kerusakan`).
 *  - Jenis file diperiksa dari ISI file (finfo), bukan nama/ekstensi kiriman klien.
 *  - Nama file diganti nama acak; nama asli tidak dipakai.
 *  - Disimpan di storage/bukti/YYYY/MM/ (diblokir dari akses web via .htaccess).
 *  - Nilai yang disimpan ke DB adalah path relatif terhadap folder storage/.
 */
final class PenyimpananBukti
{
    public const UKURAN_MAKS = 10 * 1024 * 1024; // 10 MB

    /** MIME hasil deteksi => ekstensi file yang disimpan */
    public const MIME_DIIZINKAN = [
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        'video/mp4' => 'mp4',
        'video/webm' => 'webm',
        'video/quicktime' => 'mov',
    ];

    public function __construct(private readonly string $folderStorage)
    {
    }

    /**
     * @param array<string, mixed>|null $file Elemen $_FILES['bukti_kerusakan']
     * @return string|null Path relatif (mis. "bukti/2026/11/ab12....jpg") atau null bila tidak ada file
     */
    public function simpan(?array $file): ?string
    {
        if ($file === null || ($file['error'] ?? UPLOAD_ERR_NO_FILE) === UPLOAD_ERR_NO_FILE) {
            return null;
        }
        if (is_array($file['error'])) {
            throw ApiException::validation(['bukti_kerusakan' => 'Hanya satu file bukti yang diperbolehkan.']);
        }

        switch ($file['error']) {
            case UPLOAD_ERR_OK:
                break;
            case UPLOAD_ERR_INI_SIZE:
            case UPLOAD_ERR_FORM_SIZE:
                throw ApiException::validation(['bukti_kerusakan' => $this->pesanUkuran()]);
            case UPLOAD_ERR_PARTIAL:
                throw ApiException::badRequest('Unggahan file bukti tidak lengkap. Silakan coba lagi.');
            default:
                throw new RuntimeException('Upload gagal, kode error PHP: ' . (int) $file['error']);
        }

        $tmp = (string) ($file['tmp_name'] ?? '');
        if ($tmp === '' || !is_uploaded_file($tmp)) {
            throw ApiException::badRequest('File bukti tidak valid.');
        }
        $ukuran = filesize($tmp);
        if ($ukuran === false || $ukuran === 0) {
            throw ApiException::validation(['bukti_kerusakan' => 'File bukti kosong.']);
        }
        if ($ukuran > self::UKURAN_MAKS) {
            throw ApiException::validation(['bukti_kerusakan' => $this->pesanUkuran()]);
        }

        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($tmp);
        $ekstensi = is_string($mime) ? (self::MIME_DIIZINKAN[$mime] ?? null) : null;
        if ($ekstensi === null) {
            throw ApiException::validation([
                'bukti_kerusakan' => 'Format file tidak didukung. Gunakan JPG, PNG, WEBP, MP4, WEBM, atau MOV.',
            ]);
        }

        $subfolder = 'bukti/' . date('Y') . '/' . date('m');
        $tujuanFolder = $this->folderStorage . '/' . $subfolder;
        if (!is_dir($tujuanFolder) && !mkdir($tujuanFolder, 0750, true) && !is_dir($tujuanFolder)) {
            throw new RuntimeException('Folder penyimpanan bukti tidak dapat dibuat.');
        }

        $namaFile = bin2hex(random_bytes(16)) . '.' . $ekstensi;
        if (!move_uploaded_file($tmp, $tujuanFolder . '/' . $namaFile)) {
            throw new RuntimeException('File bukti gagal dipindahkan ke penyimpanan.');
        }

        return $subfolder . '/' . $namaFile;
    }

    /**
     * SHA-256 isi file unggahan (untuk sidik payload idempotensi), '' bila tidak ada.
     * Hanya membaca file sementara yang sah (is_uploaded_file); validasi jenis
     * file tetap dilakukan oleh simpan().
     * @param array<string, mixed>|null $file
     */
    public function sidik(?array $file): string
    {
        if ($file === null || is_array($file['error'] ?? null) || ($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
            return '';
        }
        $tmp = (string) ($file['tmp_name'] ?? '');
        if ($tmp === '' || !is_uploaded_file($tmp)) {
            return '';
        }
        return (string) hash_file('sha256', $tmp);
    }

    /** Menghapus file yang sudah tersimpan (dipakai bila transaksi DB gagal). */
    public function hapus(?string $pathRelatif): void
    {
        if ($pathRelatif === null || !preg_match('#^bukti/\d{4}/\d{2}/[a-f0-9]{32}\.[a-z0-9]{3,4}$#', $pathRelatif)) {
            return;
        }
        $penuh = $this->folderStorage . '/' . $pathRelatif;
        if (is_file($penuh)) {
            @unlink($penuh);
        }
    }

    private function pesanUkuran(): string
    {
        return 'Ukuran file bukti maksimal ' . (self::UKURAN_MAKS / 1024 / 1024) . ' MB.';
    }
}
