<?php
/**
 * SIPERKA - profil pengguna yang sedang login
 *
 *   GET /api/me.php   200 {data: {id, nama, email, role, izin}, csrf_token}   401 tanpa session sah
 *
 * Data dibaca ulang dari database (bukan dari session), jadi perubahan role /
 * status / allowlist langsung terlihat. `izin` hanya untuk mengatur tampilan
 * frontend; setiap endpoint tetap memeriksa haknya sendiri di server.
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Auth\Otorisasi;

jalankanApi([
    'GET' => static function (): never {
        $user = wajibkanRole(Otorisasi::ROLE_VALID);
        $admin = $user['role'] === 'admin';
        kirimJson(200, [
            'data' => $user + [
                'izin' => [
                    'kelola_inventaris' => $admin,
                    'lihat_laporan' => $admin,
                    'verifikasi_laporan' => $admin,
                    'tugaskan_teknisi' => $admin,
                    'kerjakan_tugas' => !$admin,
                ],
                'dashboard' => $admin ? 'admin.html' : 'teknisi.html',
            ],
            'csrf_token' => tokenCsrfSesi(), // token CSRF session ini (lihat periksaTokenCsrf)
        ]);
    },
]);
