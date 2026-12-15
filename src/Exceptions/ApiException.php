<?php
declare(strict_types=1);

namespace Siperka\Exceptions;

use RuntimeException;

/**
 * Exception yang aman ditampilkan ke klien.
 * Pesan di sini SELALU berupa pesan umum (tanpa detail teknis);
 * error internal lain diubah menjadi 500 oleh batas API (api/helpers.php).
 */
final class ApiException extends RuntimeException
{
    /**
     * @param array<string, string> $details Pesan per field (khusus 422)
     * @param array<string, string> $headers Header tambahan (mis. Allow untuk 405)
     */
    public function __construct(
        public readonly int $status,
        string $message,
        public readonly array $details = [],
        public readonly array $headers = []
    ) {
        parent::__construct($message, $status);
    }

    public static function badRequest(string $message = 'Request tidak valid'): self
    {
        return new self(400, $message);
    }

    public static function unauthorized(string $message = 'Silakan login terlebih dahulu'): self
    {
        return new self(401, $message);
    }

    public static function forbidden(string $message = 'Akses ditolak. Anda tidak memiliki izin.'): self
    {
        return new self(403, $message);
    }

    public static function notFound(string $message = 'Data tidak ditemukan'): self
    {
        return new self(404, $message);
    }

    /** @param list<string> $allowed */
    public static function methodNotAllowed(array $allowed): self
    {
        return new self(405, 'Method tidak diizinkan', [], ['Allow' => implode(', ', $allowed)]);
    }

    public static function conflict(string $message): self
    {
        return new self(409, $message);
    }

    /** 429 + header Retry-After (detik). */
    public static function tooManyRequests(string $message, int $retryAfter): self
    {
        return new self(429, $message, [], ['Retry-After' => (string) max(1, $retryAfter)]);
    }

    /** @param array<string, string> $details */
    public static function validation(array $details, string $message = 'Validasi data gagal'): self
    {
        return new self(422, $message, $details);
    }
}
