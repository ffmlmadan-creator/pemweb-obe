<?php
/**
 * SIPERKA - logout
 *
 *   POST /api/logout.php   200 {message}
 *
 * Data session dihapus di server (session_destroy) dan cookie dihapus di
 * browser. Aman dipanggil berulang / tanpa session (tetap 200).
 * POST saja (bukan GET) agar tidak terpicu prefetch atau tautan dari situs lain.
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

jalankanApi([
    'POST' => static function (): never {
        pastikanAsalSama();
        akhiriSesi();
        kirimJson(200, ['message' => 'Logout berhasil. Sesi telah diakhiri.']);
    },
]);
