<?php
declare(strict_types=1);

namespace Siperka\Support;

use finfo;
use Siperka\Exceptions\ApiException;

/**
 * Menyajikan file bukti dari storage/ (folder yang diblokir dari web).
 * Otorisasi dilakukan PEMANGGIL (api/bukti.php) sebelum kirim() dipanggil.
 *
 *  - Path dari database divalidasi ketat (pola nama acak dari PenyimpananBukti)
 *    dan realpath harus tetap di dalam storage/bukti (anti path traversal).
 *  - Content-Type dari deteksi ISI file (finfo), hanya MIME yang diizinkan.
 *  - nosniff + CSP sandbox: file tidak dapat dieksekusi sebagai halaman.
 *  - Mendukung satu rentang Range (pemutaran/seek video).
 */
final class BerkasBukti
{
    private const POLA_PATH = '#^bukti/\d{4}/\d{2}/[a-f0-9]{32}\.(jpg|png|webp|mp4|webm|mov)$#';

    public function __construct(private readonly string $folderStorage)
    {
    }

    /** Jenis tampilan untuk frontend: 'foto' | 'video' | null (path tidak sah). */
    public static function jenis(?string $path): ?string
    {
        if ($path === null || preg_match(self::POLA_PATH, $path, $m) !== 1) {
            return null;
        }
        return in_array($m[1], ['mp4', 'webm', 'mov'], true) ? 'video' : 'foto';
    }

    /** Info bukti untuk respons JSON (tanpa path storage). */
    public static function info(int $laporanId, ?string $path): ?array
    {
        $jenis = self::jenis($path);
        return $jenis === null ? null : ['jenis' => $jenis, 'url' => 'api/bukti.php?laporan_id=' . $laporanId];
    }

    public function kirim(string $path, int $laporanId): never
    {
        if (self::jenis($path) === null) {
            throw ApiException::notFound('File bukti tidak ditemukan');
        }
        $akar = realpath($this->folderStorage . '/bukti');
        $penuh = realpath($this->folderStorage . '/' . $path);
        if ($akar === false || $penuh === false || !str_starts_with($penuh, $akar . DIRECTORY_SEPARATOR) || !is_file($penuh)) {
            throw ApiException::notFound('File bukti tidak ditemukan');
        }
        $mime = (new finfo(FILEINFO_MIME_TYPE))->file($penuh);
        $ekstensi = is_string($mime) ? (PenyimpananBukti::MIME_DIIZINKAN[$mime] ?? null) : null;
        if ($ekstensi === null) {
            throw ApiException::notFound('File bukti tidak ditemukan');
        }

        $ukuran = (int) filesize($penuh);
        [$awal, $akhir] = [0, $ukuran - 1];
        $status = 200;
        $range = (string) ($_SERVER['HTTP_RANGE'] ?? '');
        if ($range !== '' && $ukuran > 0) {
            if (preg_match('/^bytes=(\d*)-(\d*)$/', $range, $m) !== 1 || ($m[1] === '' && $m[2] === '')) {
                $this->rentangTidakValid($ukuran);
            }
            if ($m[1] === '') {                       // bytes=-N (N byte terakhir)
                $awal = max(0, $ukuran - (int) $m[2]);
            } else {
                $awal = (int) $m[1];
                $akhir = $m[2] === '' ? $ukuran - 1 : min((int) $m[2], $ukuran - 1);
            }
            if ($awal > $akhir || $awal >= $ukuran) {
                $this->rentangTidakValid($ukuran);
            }
            $status = 206;
        }

        if (ob_get_level() > 0) {
            ob_end_clean();
        }
        http_response_code($status);
        header('Content-Type: ' . $mime);
        header('Content-Length: ' . ($akhir - $awal + 1));
        header('Accept-Ranges: bytes');
        header("Content-Disposition: inline; filename=\"bukti-laporan-{$laporanId}.{$ekstensi}\"");
        header('X-Content-Type-Options: nosniff');
        header("Content-Security-Policy: default-src 'none'; sandbox");
        header('Cache-Control: private, no-store');
        header('Cross-Origin-Resource-Policy: same-origin');
        if ($status === 206) {
            header("Content-Range: bytes {$awal}-{$akhir}/{$ukuran}");
        }
        if (($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'HEAD') {
            exit;
        }

        $h = fopen($penuh, 'rb');
        fseek($h, $awal);
        $sisa = $akhir - $awal + 1;
        while ($sisa > 0 && !feof($h)) {
            $potong = fread($h, min(65536, $sisa));
            if ($potong === false) {
                break;
            }
            echo $potong;
            $sisa -= strlen($potong);
            flush();
        }
        fclose($h);
        exit;
    }

    private function rentangTidakValid(int $ukuran): never
    {
        throw new ApiException(416, 'Rentang file tidak valid', [], ['Content-Range' => "bytes */{$ukuran}"]);
    }
}
