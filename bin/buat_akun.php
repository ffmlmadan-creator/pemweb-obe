<?php
/**
 * SIPERKA - pembuatan akun internal (admin / teknisi) melalui CLI.
 *
 * Pengganti aman untuk api/register_seed.php (sudah dihapus). Tidak ada
 * endpoint HTTP untuk registrasi akun; folder bin/ juga diblokir .htaccess.
 *
 * Pemakaian:
 *   php bin/buat_akun.php --nama="Nama Lengkap" --email=nama@domain --role=admin [--nomor-induk=NIP] --ya
 *
 * Password TIDAK diberikan sebagai argumen (agar tidak tersimpan di riwayat shell):
 *   - diketik saat diminta (input tampil di layar pada Windows), atau
 *   - dibaca dari variabel environment SIPERKA_PASSWORD (untuk otomasi).
 *
 * Database tujuan mengikuti .env (DB_NAME). Skrip menampilkan nama database
 * tujuan dan hanya menulis bila diberi --ya.
 *
 * Email harus tercantum di INTERNAL_EMAIL_ALLOWLIST (.env) dan disimpan dalam
 * huruf kecil, sama dengan normalisasi saat login.
 */
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require_once dirname(__DIR__) . '/config/database.php'; // memuat .env + autoload Composer

use Siperka\Auth\DaftarEmailInternal;
use Siperka\Auth\Otorisasi;
use Siperka\Repositories\UserRepository;
use Siperka\Validation\Validator;

const PASSWORD_MIN = 12;

function keluar(string $pesan, int $kode = 1): never
{
    fwrite($kode === 0 ? STDOUT : STDERR, $pesan . PHP_EOL);
    exit($kode);
}

$opsi = getopt('', ['nama:', 'email:', 'role:', 'nomor-induk:', 'ya', 'help']);
if ($opsi === false || isset($opsi['help']) || !isset($opsi['nama'], $opsi['email'], $opsi['role'])) {
    keluar("Pemakaian: php bin/buat_akun.php --nama=\"Nama\" --email=alamat@domain --role=admin|teknisi [--nomor-induk=NIP] --ya\n"
        . "Password diketik saat diminta, atau lewat env SIPERKA_PASSWORD.", isset($opsi['help']) ? 0 : 1);
}

// --- validasi input (aturan sama dengan schema users) -----------------
$v = new Validator([
    'nama' => (string) $opsi['nama'],
    'email' => (string) $opsi['email'],
    'role' => (string) $opsi['role'],
    'nomor_induk' => isset($opsi['nomor-induk']) ? (string) $opsi['nomor-induk'] : null,
]);
$nama = $v->teks('nama', 'Nama', true, 3, 100);
$email = $v->email('email', 'Email', true, 190);
$role = $v->pilihan('role', 'Role', Otorisasi::ROLE_VALID, true);
$nomorInduk = $v->pola('nomor_induk', 'Nomor induk', false, 1, 30, '/^\d[\d .\-]*$/', 'Nomor induk hanya boleh berisi angka.');
if (!$v->lolos()) {
    keluar("Input tidak valid:\n - " . implode("\n - ", $v->errors()));
}
$email = DaftarEmailInternal::normalisasi((string) $email);

// --- allowlist email internal (aturan sama dengan login) ----------------
if (!DaftarEmailInternal::dariEnv(ambilNilaiEnv('INTERNAL_EMAIL_ALLOWLIST'))->diizinkan($email)) {
    keluar("Gagal: email tidak ada di INTERNAL_EMAIL_ALLOWLIST. Tambahkan alamat tersebut ke .env terlebih dahulu.");
}

// --- konfirmasi database tujuan ----------------------------------------
$namaDb = ambilNilaiEnv('DB_NAME');
echo "Database tujuan : {$namaDb}\nAkun            : {$nama} <{$email}> role={$role}\n";
if (!isset($opsi['ya'])) {
    keluar("Belum ada perubahan. Tambahkan --ya untuk benar-benar membuat akun.", 1);
}

$pdo = db();
$users = new UserRepository($pdo);
if ($users->emailTerdaftar($email)) {
    keluar("Gagal: email sudah terdaftar.");
}

// --- password -----------------------------------------------------------
$password = getenv('SIPERKA_PASSWORD');
if ($password === false || $password === '') {
    echo 'Password (min. ' . PASSWORD_MIN . ' karakter): ';
    $password = rtrim((string) fgets(STDIN), "\r\n");
    echo 'Ulangi password: ';
    if (rtrim((string) fgets(STDIN), "\r\n") !== $password) {
        keluar("Gagal: password tidak sama.");
    }
}
if (mb_strlen($password) < PASSWORD_MIN) {
    keluar('Gagal: password minimal ' . PASSWORD_MIN . ' karakter.');
}

// --- simpan --------------------------------------------------------------
try {
    $id = $users->buat($nama, $email, password_hash($password, PASSWORD_DEFAULT), $role, $nomorInduk);
} catch (PDOException $e) {
    error_log('[SIPERKA buat_akun] ' . $e->getMessage());
    keluar('Gagal menyimpan akun (lihat error_log). Pastikan email/nomor induk belum dipakai.');
}

keluar("Berhasil: akun #{$id} ({$role}) dibuat di database {$namaDb}.", 0);
