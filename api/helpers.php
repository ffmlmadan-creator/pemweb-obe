<?php
/**
 * SIPERKA - helper bersama untuk endpoint API.
 *
 * Disertakan di baris pertama setiap endpoint:
 *     require_once __DIR__ . '/helpers.php';
 *
 * Isi:
 *   1. Bootstrap  : env (.env), autoload Composer, zona waktu, header JSON
 *   2. Batas error: semua exception/fatal error -> JSON, detail hanya ke error_log
 *   3. Response   : kirimJson(), kirimTanpaIsi()
 *   4. Request    : jalankanApi(), ambilIdQuery(), bacaBodyJson(), bacaBodyForm()
 *   5. Database   : koneksiDb()
 *   6. Session    : mulaiSessionAman(), sesiLogin(), akhiriSesi(), pastikanAsalSama()
 *      Otorisasi  : wajibkanRole()  (session + cek ulang role/status/allowlist ke database)
 *
 * Format response:
 *   sukses : {"data": ..., "message"?: "..."}          (204 tanpa body)
 *   gagal  : {"error": "pesan umum", "details"?: {field: pesan}, "ref"?: "id-log"}
 */
declare(strict_types=1);

use Siperka\Auth\DaftarEmailInternal;
use Siperka\Auth\Otorisasi;
use Siperka\Exceptions\ApiException;
use Siperka\Repositories\UserRepository;
use Siperka\Support\AlamatKlien;
use Siperka\Support\BatasLaju;

if (!defined('SIPERKA_ROOT')) {
    define('SIPERKA_ROOT', dirname(__DIR__));
}

// ---------------------------------------------------------------------
// 1. Bootstrap
// ---------------------------------------------------------------------
ini_set('display_errors', '0');
ini_set('log_errors', '1');
error_reporting(E_ALL);
date_default_timezone_set('Asia/Makassar'); // WITA, zona waktu Universitas Borneo Tarakan

require_once __DIR__ . '/middleware.php';
muatEnv(SIPERKA_ROOT); // memuat vendor/autoload.php (termasuk namespace Siperka\) + .env

// Cadangan bila vendor/ belum terpasang: autoload sederhana untuk src/
if (!class_exists(ApiException::class)) {
    spl_autoload_register(static function (string $kelas): void {
        if (str_starts_with($kelas, 'Siperka\\')) {
            $file = SIPERKA_ROOT . '/src/' . str_replace('\\', '/', substr($kelas, 8)) . '.php';
            if (is_file($file)) {
                require_once $file;
            }
        }
    });
}

if (PHP_SAPI !== 'cli') {
    siapkanHeaderJson();
    header('Cache-Control: no-store');
}

// ---------------------------------------------------------------------
// 2. Batas error
// ---------------------------------------------------------------------
set_error_handler(static function (int $level, string $pesan, string $file, int $baris): bool {
    if (!(error_reporting() & $level)) {
        return false;
    }
    if ($level === E_DEPRECATED || $level === E_USER_DEPRECATED) {
        return false; // cukup dicatat ke log oleh handler bawaan PHP
    }
    throw new ErrorException($pesan, 0, $level, $file, $baris);
});

set_exception_handler(static function (Throwable $e): void {
    tanganiException($e);
});

register_shutdown_function(static function (): void {
    $err = error_get_last();
    if ($err === null || !in_array($err['type'], [E_ERROR, E_PARSE, E_CORE_ERROR, E_COMPILE_ERROR, E_USER_ERROR], true)) {
        return;
    }
    $ref = bin2hex(random_bytes(4));
    error_log("[SIPERKA ref={$ref}] FATAL {$err['message']} di {$err['file']}:{$err['line']}");
    if (!headers_sent()) {
        http_response_code(500);
        header('Content-Type: application/json; charset=utf-8');
        echo json_encode(['error' => 'Terjadi kesalahan pada server. Silakan coba lagi nanti.', 'ref' => $ref]);
    }
});

function tanganiException(Throwable $e): never
{
    if ($e instanceof ApiException) {
        foreach ($e->headers as $nama => $nilai) {
            header("{$nama}: {$nilai}");
        }
        $body = ['error' => $e->getMessage()];
        if ($e->details !== []) {
            $body['details'] = $e->details;
        }
        kirimJson($e->status, $body);
    }

    if ($e instanceof JsonException) {
        kirimJson(400, ['error' => 'Format JSON tidak valid']);
    }

    // Selain itu: error internal. Detail hanya ke log server.
    $ref = bin2hex(random_bytes(4));
    error_log(sprintf(
        '[SIPERKA ref=%s] %s: %s di %s:%d',
        $ref, $e::class, $e->getMessage(), $e->getFile(), $e->getLine()
    ));
    kirimJson(500, ['error' => 'Terjadi kesalahan pada server. Silakan coba lagi nanti.', 'ref' => $ref]);
}

// ---------------------------------------------------------------------
// 3. Response
// ---------------------------------------------------------------------
/** @param array<string, mixed> $body */
function kirimJson(int $status, array $body): never
{
    if (!headers_sent()) {
        http_response_code($status);
        header('Content-Type: application/json; charset=utf-8');
    }
    echo json_encode(
        $body,
        JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE
    );
    exit;
}

function kirimTanpaIsi(): never
{
    http_response_code(204);
    header_remove('Content-Type');
    exit;
}

// ---------------------------------------------------------------------
// 4. Request
// ---------------------------------------------------------------------
/**
 * Menjalankan handler sesuai HTTP method; method lain -> 405 + header Allow.
 * Semua exception di dalam handler ditangani menjadi response JSON.
 *
 * @param array<string, callable(): never> $handler ['GET' => fn() => ..., 'POST' => ...]
 */
function jalankanApi(array $handler): never
{
    try {
        $method = strtoupper((string) ($_SERVER['REQUEST_METHOD'] ?? 'GET'));
        if (!isset($handler[$method])) {
            throw ApiException::methodNotAllowed(array_keys($handler));
        }
        $handler[$method]();
        throw new LogicException("Handler {$method} tidak mengirim response.");
    } catch (Throwable $e) {
        tanganiException($e);
    }
}

/** Parameter query berupa ID bilangan bulat positif. null bila tidak dikirim. */
function ambilIdQuery(string $nama = 'id'): ?int
{
    if (!array_key_exists($nama, $_GET) || $_GET[$nama] === '') {
        return null;
    }
    $nilai = $_GET[$nama];
    if (!is_string($nilai) || preg_match('/^[1-9]\d{0,18}$/', $nilai) !== 1) {
        throw ApiException::badRequest("Parameter {$nama} harus berupa bilangan bulat positif.");
    }
    $id = filter_var($nilai, FILTER_VALIDATE_INT);
    if ($id === false) {
        throw ApiException::badRequest("Parameter {$nama} terlalu besar.");
    }
    return $id;
}

function wajibIdQuery(string $nama = 'id'): int
{
    return ambilIdQuery($nama) ?? throw ApiException::badRequest("Parameter {$nama} wajib diisi.");
}

function jenisKonten(): string
{
    $ct = (string) ($_SERVER['CONTENT_TYPE'] ?? $_SERVER['HTTP_CONTENT_TYPE'] ?? '');
    return strtolower(trim(explode(';', $ct)[0]));
}

/**
 * Body JSON berupa objek. Content-Type WAJIB application/json
 * (juga mencegah form lintas situs mengirim request "simple" ke endpoint admin).
 *
 * @return array<string, mixed>
 */
function bacaBodyJson(int $maksByte = 1_048_576): array
{
    if (jenisKonten() !== 'application/json') {
        throw ApiException::badRequest('Header Content-Type harus application/json');
    }
    $raw = file_get_contents('php://input', false, null, 0, $maksByte + 1);
    if ($raw === false || trim($raw) === '') {
        throw ApiException::badRequest('Body request kosong');
    }
    if (strlen($raw) > $maksByte) {
        throw ApiException::badRequest('Body request terlalu besar');
    }
    // Cek bentuk dengan decode sebagai objek: '{}' harus diterima (validasi -> 422),
    // sedangkan '[]' / angka / string ditolak (400).
    if (!json_decode($raw, false, 32, JSON_THROW_ON_ERROR) instanceof stdClass) {
        throw ApiException::badRequest('Body JSON harus berupa objek');
    }
    return json_decode($raw, true, 32, JSON_THROW_ON_ERROR);
}

/**
 * Body formulir: multipart/form-data atau x-www-form-urlencoded ($_POST),
 * atau application/json. Mengembalikan [field, file].
 *
 * @return array{0: array<string, mixed>, 1: array<string, mixed>|null}
 */
function bacaBodyForm(string $fieldFile): array
{
    $jenis = jenisKonten();
    if ($jenis === 'application/json') {
        return [bacaBodyJson(), null];
    }
    if ($jenis !== 'multipart/form-data' && $jenis !== 'application/x-www-form-urlencoded') {
        throw ApiException::badRequest(
            'Content-Type harus multipart/form-data, application/x-www-form-urlencoded, atau application/json'
        );
    }
    if ($_POST === [] && $_FILES === [] && (int) ($_SERVER['CONTENT_LENGTH'] ?? 0) > 0) {
        // PHP membuang seluruh body bila melebihi post_max_size
        throw ApiException::badRequest('Ukuran request melebihi batas server');
    }
    return [$_POST, $_FILES[$fieldFile] ?? null];
}

// ---------------------------------------------------------------------
// 5. Database
// ---------------------------------------------------------------------
function koneksiDb(): PDO
{
    require_once SIPERKA_ROOT . '/config/database.php';
    return db();
}


// ---------------------------------------------------------------------
// 6. Session & otorisasi
// ---------------------------------------------------------------------
// Session hanya menyimpan: user_id, sidik (turunan password_hash), login_pada,
// aktif_pada. Role/status/email TIDAK dipercaya dari session: dibaca ulang dari
// database oleh Siperka\Auth\Otorisasi pada setiap request.
const NAMA_COOKIE_SESI = 'SIPERKA_SESI';

/** Batas menganggur (env SESSION_IDLE_MENIT, bawaan 30 menit, 5..720). */
function sesiIdleDetik(): int
{
    $menit = (int) (ambilNilaiEnv('SESSION_IDLE_MENIT') ?: 30);
    return min(720, max(5, $menit)) * 60;
}

/** Umur maksimum session sejak login (env SESSION_MAKS_JAM, bawaan 8 jam, 1..24). */
function sesiMaksDetik(): int
{
    $jam = (int) (ambilNilaiEnv('SESSION_MAKS_JAM') ?: 8);
    return min(24, max(1, $jam)) * 3600;
}

/**
 * HTTPS langsung, atau X-Forwarded-Proto: https dari proxy TEPERCAYA saja.
 * SESSION_COOKIE_SECURE=1 memaksa atribut Secure (disarankan di produksi).
 */
function koneksiHttps(): bool
{
    if (ambilNilaiEnv('SESSION_COOKIE_SECURE') === '1') {
        return true;
    }
    if (!empty($_SERVER['HTTPS']) && strtolower((string) $_SERVER['HTTPS']) !== 'off') {
        return true;
    }
    $proxy = AlamatKlien::daftarProxy(ambilNilaiEnv('TRUSTED_PROXIES'));
    return AlamatKlien::dariProxyTepercaya($_SERVER, $proxy)
        && strtolower(trim((string) ($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? ''))) === 'https';
}

/** Path cookie = folder aplikasi (mis. /pemweb-obe/), bukan seluruh host. */
function jalurCookieSesi(): string
{
    $folderApi = str_replace('\\', '/', dirname((string) ($_SERVER['SCRIPT_NAME'] ?? '/api/x.php')));
    $folderApp = str_replace('\\', '/', dirname($folderApi));
    return rtrim($folderApp, '/') . '/';
}

/** @return array{lifetime: int, path: string, domain: string, secure: bool, httponly: bool, samesite: string} */
function parameterCookieSesi(): array
{
    return [
        'lifetime' => 0,               // cookie hilang saat browser ditutup
        'path' => jalurCookieSesi(),
        'domain' => '',                // host saat ini saja
        'secure' => koneksiHttps(),
        'httponly' => true,            // tidak terbaca JavaScript
        'samesite' => 'Strict',        // tidak dikirim pada request lintas situs
    ];
}

function mulaiSessionAman(): void
{
    if (session_status() === PHP_SESSION_ACTIVE) {
        return;
    }
    ini_set('session.use_strict_mode', '1');   // ID buatan klien yang tidak dikenal ditolak
    ini_set('session.use_only_cookies', '1');
    ini_set('session.use_trans_sid', '0');
    ini_set('session.cookie_httponly', '1');
    ini_set('session.gc_maxlifetime', (string) sesiIdleDetik());
    session_name(NAMA_COOKIE_SESI);
    session_set_cookie_params(parameterCookieSesi());
    session_start();
}

/** Mengosongkan & menghapus session di server, lalu menghapus cookie di browser. */
function akhiriSesi(): void
{
    if (session_status() !== PHP_SESSION_ACTIVE) {
        if (!isset($_COOKIE[NAMA_COOKIE_SESI])) {
            return;
        }
        mulaiSessionAman();
    }
    $_SESSION = [];
    session_destroy();
    $p = parameterCookieSesi();
    setcookie(NAMA_COOKIE_SESI, '', [
        'expires' => time() - 42000,
        'path' => $p['path'],
        'domain' => $p['domain'],
        'secure' => $p['secure'],
        'httponly' => true,
        'samesite' => $p['samesite'],
    ]);
}

/** Memulai session login baru (ID baru, data lama dibuang). */
function sesiLogin(int $userId, string $passwordHash): void
{
    mulaiSessionAman();
    session_regenerate_id(true); // cegah session fixation; ID lama dihapus
    $sekarang = time();
    $_SESSION = [
        'user_id' => $userId,
        'sidik' => Otorisasi::sidik($passwordHash),
        'login_pada' => $sekarang,
        'aktif_pada' => $sekarang,
        'csrf' => bin2hex(random_bytes(32)), // token CSRF per session (lihat periksaTokenCsrf)
    ];
    session_write_close();
}

/** Token CSRF session aktif; dibuat bila belum ada (session lama sebelum fitur ini). */
function tokenCsrfSesi(): string
{
    if (!is_string($_SESSION['csrf'] ?? null) || strlen($_SESSION['csrf']) !== 64) {
        $_SESSION['csrf'] = bin2hex(random_bytes(32));
    }
    return $_SESSION['csrf'];
}

/** Request berasal dari browser bila membawa header Origin atau Fetch Metadata. */
function permintaanBrowser(): bool
{
    return ($_SERVER['HTTP_ORIGIN'] ?? '') !== '' || ($_SERVER['HTTP_SEC_FETCH_SITE'] ?? '') !== '';
}

/**
 * Token CSRF (OWASP A01): request pengubah data dari browser wajib membawa
 * header X-CSRF-Token yang sama dengan token di session (dibandingkan dengan
 * hash_equals agar waktu pembandingan konstan). Pelengkap SameSite=Strict +
 * pastikanAsalSama(). Klien non-browser (curl/CLI) tidak dapat menjadi korban
 * CSRF karena tidak membawa cookie korban secara otomatis.
 */
function periksaTokenCsrf(): void
{
    if (!permintaanBrowser()) {
        return;
    }
    $kiriman = $_SERVER['HTTP_X_CSRF_TOKEN'] ?? '';
    if (!is_string($kiriman) || $kiriman === '' || !hash_equals(tokenCsrfSesi(), $kiriman)) {
        throw new ApiException(403, 'Token keamanan tidak valid. Muat ulang halaman lalu coba lagi.', [], ['X-CSRF-Invalid' => '1']);
    }
}

/**
 * Tolak request pengubah data dari situs lain (pelengkap SameSite=Strict
 * dan kewajiban Content-Type JSON). Klien non-browser tanpa header Origin
 * (curl, CLI) tetap diizinkan; otorisasinya tetap lewat session.
 */
function pastikanAsalSama(): void
{
    $host = strtolower((string) ($_SERVER['HTTP_HOST'] ?? ''));
    $origin = $_SERVER['HTTP_ORIGIN'] ?? '';
    if (is_string($origin) && $origin !== '') {
        $u = parse_url($origin);
        $asal = strtolower(($u['host'] ?? '') . (isset($u['port']) ? ':' . $u['port'] : ''));
        if ($asal === '' || $host === '' || !hash_equals($host, $asal)) {
            throw ApiException::forbidden('Permintaan dari situs lain ditolak.');
        }
        return;
    }
    if (strtolower((string) ($_SERVER['HTTP_SEC_FETCH_SITE'] ?? '')) === 'cross-site') {
        throw ApiException::forbidden('Permintaan dari situs lain ditolak.');
    }
}

function daftarEmailInternal(): DaftarEmailInternal
{
    return DaftarEmailInternal::dariEnv(ambilNilaiEnv('INTERNAL_EMAIL_ALLOWLIST'));
}

function pembatasLaju(PDO $pdo): BatasLaju
{
    return new BatasLaju($pdo, BatasLaju::rahasia(ambilNilaiEnv('RATE_LIMIT_SECRET'), SIPERKA_ROOT . '/storage/.kunci_batas_laju'));
}

/** Identitas sumber jaringan (IP; X-Forwarded-For hanya dari TRUSTED_PROXIES). */
function sumberKlien(): string
{
    return AlamatKlien::sumber($_SERVER, AlamatKlien::daftarProxy(ambilNilaiEnv('TRUSTED_PROXIES')));
}

/**
 * Wajibkan pengguna login dengan salah satu role.
 *
 * @param list<string> $roles mis. ['admin']
 * @return array{id: int, nama: string, email: string, role: string}
 * @throws ApiException 401 belum login / session tidak valid / kedaluwarsa, 403 role tidak sesuai
 */
function wajibkanRole(array $roles): array
{
    $method = strtoupper((string) ($_SERVER['REQUEST_METHOD'] ?? 'GET'));
    if (!in_array($method, ['GET', 'HEAD'], true)) {
        pastikanAsalSama();
    }

    // Tanpa cookie session -> langsung 401, tanpa membuat session baru.
    if (!isset($_COOKIE[NAMA_COOKIE_SESI])) {
        throw ApiException::unauthorized();
    }

    mulaiSessionAman();
    try {
        if (!isset($_SESSION['user_id'])) {
            throw ApiException::unauthorized(); // ID tidak dikenal (strict mode) / sudah logout
        }
        $sekarang = time();
        $loginPada = $_SESSION['login_pada'] ?? null;
        $aktifPada = $_SESSION['aktif_pada'] ?? null;
        if (
            !is_int($loginPada) || !is_int($aktifPada)
            || $sekarang - $loginPada > sesiMaksDetik()
            || $sekarang - $aktifPada > sesiIdleDetik()
        ) {
            throw ApiException::unauthorized('Sesi Anda telah berakhir. Silakan login kembali.');
        }

        $otorisasi = new Otorisasi(new UserRepository(koneksiDb()), daftarEmailInternal());
        $user = $otorisasi->periksa($_SESSION['user_id'], $_SESSION['sidik'] ?? null, $roles);
        if (!in_array($method, ['GET', 'HEAD'], true)) {
            periksaTokenCsrf();
        }
        tokenCsrfSesi(); // pastikan tersedia untuk me.php
        $_SESSION['aktif_pada'] = $sekarang;
    } catch (ApiException $e) {
        if ($e->status === 401) {
            akhiriSesi(); // session tidak sah -> hapus di server & browser
        }
        throw $e;
    } finally {
        if (session_status() === PHP_SESSION_ACTIVE) {
            session_write_close(); // lepas kunci file session
        }
    }

    return $user;
}
