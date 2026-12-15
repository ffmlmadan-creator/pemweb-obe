<?php
declare(strict_types=1);

namespace Siperka\Auth;

use Siperka\Exceptions\ApiException;
use Siperka\Repositories\UserRepository;

/**
 * Logika otorisasi murni (tanpa session/HTTP) agar dapat diuji terisolasi.
 * api/helpers.php::wajibkanRole() membungkusnya dengan session PHP yang sebenarnya.
 *
 * Session hanya menyimpan user_id + sidik kredensial. Role, status akun, dan
 * email SELALU dibaca ulang dari database pada setiap request, sehingga:
 *   - akun dinonaktifkan             -> 401 pada request berikutnya
 *   - email dikeluarkan dari allowlist -> 401
 *   - password diganti               -> sidik berubah -> 401 (semua session lama batal)
 *   - role diturunkan                -> 403
 */
final class Otorisasi
{
    public const ROLE_VALID = ['admin', 'teknisi'];

    public function __construct(
        private readonly UserRepository $users,
        private readonly DaftarEmailInternal $allowlist
    ) {
    }

    /** Sidik kredensial yang disimpan di session (bukan hash password itu sendiri). */
    public static function sidik(string $passwordHash): string
    {
        return hash('sha256', 'siperka-sesi|' . $passwordHash);
    }

    /** Syarat akun boleh login / memakai session. */
    public function akunBolehMasuk(array $user): bool
    {
        return $user['status_akun'] === 'aktif'
            && in_array($user['role'], self::ROLE_VALID, true)
            && $this->allowlist->diizinkan((string) $user['email']);
    }

    /**
     * @param mixed $userIdSession Nilai $_SESSION['user_id'] (atau null bila tidak ada session)
     * @param mixed $sidikSession  Nilai $_SESSION['sidik']
     * @param list<string> $roleDiizinkan
     * @return array{id: int, nama: string, email: string, role: string}
     * @throws ApiException 401 belum login / session tidak valid, 403 role tidak sesuai
     */
    public function periksa(mixed $userIdSession, mixed $sidikSession, array $roleDiizinkan): array
    {
        $userId = is_int($userIdSession) ? $userIdSession
            : (is_string($userIdSession) && ctype_digit($userIdSession) ? (int) $userIdSession : 0);
        if ($userId <= 0) {
            throw ApiException::unauthorized();
        }

        $user = $this->users->cariUntukOtorisasi($userId);
        if (
            $user === null
            || !$this->akunBolehMasuk($user)
            || !is_string($sidikSession)
            || !hash_equals(self::sidik((string) $user['password_hash']), $sidikSession)
        ) {
            throw ApiException::unauthorized('Sesi tidak valid. Silakan login kembali.');
        }

        if (!in_array($user['role'], $roleDiizinkan, true)) {
            throw ApiException::forbidden();
        }

        return [
            'id' => (int) $user['id'],
            'nama' => (string) $user['nama'],
            'email' => (string) $user['email'],
            'role' => (string) $user['role'],
        ];
    }
}
