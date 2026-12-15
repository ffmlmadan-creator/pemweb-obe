<?php
/**
 * SIPERKA - login akun internal (admin / teknisi)
 *
 *   POST /api/login.php   body JSON {"email": "...", "password": "..."}
 *     200 {data: {id, nama, email, role}}  + cookie session SIPERKA_SESI (HttpOnly, SameSite=Strict)
 *     401 "Email atau password salah."      (sama untuk akun tidak ada / di luar allowlist /
 *                                            nonaktif / password salah: keberadaan akun tidak bocor)
 *     429 terlalu banyak percobaan          + Retry-After
 *
 * Syarat login: email ada di INTERNAL_EMAIL_ALLOWLIST, akun berstatus aktif,
 * role admin/teknisi, dan password_verify() cocok. Tidak ada registrasi publik:
 * akun dibuat lewat CLI bin/buat_akun.php (docs/akun-internal.md).
 */
declare(strict_types=1);

require_once __DIR__ . '/helpers.php';

use Siperka\Auth\DaftarEmailInternal;
use Siperka\Auth\Otorisasi;
use Siperka\Exceptions\ApiException;
use Siperka\Repositories\UserRepository;
use Siperka\Support\BatasLaju;

const PESAN_LOGIN_GAGAL = 'Email atau password salah.';

// Hash bcrypt dari string acak: dipakai bila akun tidak ditemukan agar waktu
// respons setara dengan akun yang ada (mencegah enumerasi lewat timing).
const HASH_PENGGANTI = '$2y$12$RmQRHhXI2A2fzU8gUKB4MecXluj6gvVjrvrREiIO/sMBEnYeKbRHW';

jalankanApi([
    'POST' => static function (): never {
        pastikanAsalSama();
        $pdo = koneksiDb();
        $batas = pembatasLaju($pdo);
        $sumber = sumberKlien();

        // 1. Batas per sumber jaringan (semua percobaan, termasuk body tidak valid)
        [$maksSumber, $detikSumber] = BatasLaju::kebijakan(ambilNilaiEnv('RATE_LIMIT_LOGIN_SUMBER'), '30/900');
        if (($tunggu = $batas->catat('login:sumber', $sumber, $maksSumber, $detikSumber)) > 0) {
            throw ApiException::tooManyRequests(pesanTunggu($tunggu), $tunggu);
        }

        $body = bacaBodyJson(8192);
        $emailMasuk = $body['email'] ?? null;
        $password = $body['password'] ?? null;
        if (!is_string($emailMasuk) || !is_string($password) || trim($emailMasuk) === '' || $password === '') {
            throw ApiException::badRequest('Email dan password wajib diisi.');
        }
        if (strlen($emailMasuk) > 190 || strlen($password) > 1024) {
            throw ApiException::unauthorized(PESAN_LOGIN_GAGAL);
        }
        $email = DaftarEmailInternal::normalisasi($emailMasuk);

        // 2. Batas per sumber + email (dihapus setelah login berhasil)
        [$maksAkun, $detikAkun] = BatasLaju::kebijakan(ambilNilaiEnv('RATE_LIMIT_LOGIN_AKUN'), '5/900');
        $kunciAkun = $sumber . '|' . $email;
        if (($tunggu = $batas->catat('login:akun', $kunciAkun, $maksAkun, $detikAkun)) > 0) {
            throw ApiException::tooManyRequests(pesanTunggu($tunggu), $tunggu);
        }

        // 3. Verifikasi. password_verify() SELALU dijalankan (juga untuk akun yang
        //    tidak ada) dan semua kegagalan memakai pesan yang sama.
        $users = new UserRepository($pdo);
        $otorisasi = new Otorisasi($users, daftarEmailInternal());
        $user = DaftarEmailInternal::formatValid($email) ? $users->cariUntukLogin($email) : null;
        $passwordCocok = password_verify($password, $user['password_hash'] ?? HASH_PENGGANTI);

        if ($user === null || !$passwordCocok || !$otorisasi->akunBolehMasuk($user)) {
            throw ApiException::unauthorized(PESAN_LOGIN_GAGAL);
        }

        // 4. Berhasil
        $hash = (string) $user['password_hash'];
        if (password_needs_rehash($hash, PASSWORD_DEFAULT)) {
            $hashBaru = password_hash($password, PASSWORD_DEFAULT);
            $users->perbaruiHashPassword((int) $user['id'], $hash, $hashBaru);
            $hash = $hashBaru;
        }
        $batas->reset('login:akun', $kunciAkun, $detikAkun);
        sesiLogin((int) $user['id'], $hash);

        kirimJson(200, [
            'message' => 'Login berhasil.',
            'data' => [
                'id' => (int) $user['id'],
                'nama' => (string) $user['nama'],
                'email' => (string) $user['email'],
                'role' => (string) $user['role'],
            ],
            'csrf_token' => tokenCsrfSesi(), // dikirim kembali di header X-CSRF-Token
        ]);
    },
]);

function pesanTunggu(int $detik): string
{
    $menit = BatasLaju::menitTunggu($detik);
    return "Terlalu banyak percobaan login. Silakan coba lagi dalam sekitar {$menit} menit.";
}
