<?php
declare(strict_types=1);

/**
 * Memuat variabel environment dari file .env jika tersedia.
 * Menggunakan vlucas/phpdotenv bila folder vendor sudah terinstal,
 * atau parser sederhana sebagai fallback lokal.
 */
function normalisasiKunciEnv(string $key): string
{
    return strtoupper(trim($key));
}

function ambilNilaiEnv(string $key): string
{
    $normalized = normalisasiKunciEnv($key);

    if (array_key_exists($normalized, $_ENV)) {
        return (string) $_ENV[$normalized];
    }

    foreach ($_ENV as $existingKey => $existingValue) {
        if (normalisasiKunciEnv((string) $existingKey) === $normalized) {
            return (string) $existingValue;
        }
    }

    $fromGetenv = getenv($normalized);
    if ($fromGetenv !== false) {
        return (string) $fromGetenv;
    }

    foreach ($_SERVER as $existingKey => $existingValue) {
        if (normalisasiKunciEnv((string) $existingKey) === $normalized) {
            return (string) $existingValue;
        }
    }

    return '';
}

function muatEnv(string $baseDir): void
{
    $autoloadPath = $baseDir . DIRECTORY_SEPARATOR . 'vendor' . DIRECTORY_SEPARATOR . 'autoload.php';
    if (is_file($autoloadPath)) {
        require_once $autoloadPath;
        if (class_exists(\Dotenv\Dotenv::class)) {
            $dotenv = \Dotenv\Dotenv::createImmutable($baseDir);
            $dotenv->safeLoad();
            return;
        }
    }

    $envFile = $baseDir . DIRECTORY_SEPARATOR . '.env';
    if (!is_file($envFile) || !is_readable($envFile)) {
        return;
    }

    $lines = file($envFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);
    if ($lines === false) {
        return;
    }

    foreach ($lines as $line) {
        $trimmed = trim($line);
        if ($trimmed === '' || str_starts_with($trimmed, '#') || !str_contains($trimmed, '=')) {
            continue;
        }
        [$key, $value] = explode('=', $trimmed, 2);
        $key = normalisasiKunciEnv($key);
        $value = trim($value, " \t\n\r\0\x0B\"'");
        if ($key !== '' && !array_key_exists($key, $_ENV)) {
            $_ENV[$key] = $value;
            putenv("{$key}={$value}");
        }
    }
}

/**
 * Middleware 1: Menyiapkan header standar response JSON dan mencegah kebocoran stack trace.
 * Dijalankan di awal setiap request sebelum logika utama endpoint dieksekusi.
 */
function siapkanHeaderJson(): void
{
    ini_set('display_errors', '0');
    header('Content-Type: application/json; charset=utf-8');
    header('X-Content-Type-Options: nosniff');
}

/**
 * Middleware 2: Memastikan request POST menggunakan Content-Type: application/json.
 * Dijalankan sebelum pembacaan php://input pada method POST.
 */
function pastikanRequestJson(): void
{
    $contentType = strtolower(trim((string)($_SERVER['CONTENT_TYPE'] ?? $_SERVER['HTTP_CONTENT_TYPE'] ?? '')));
    if (
        $contentType !== '' &&
        !str_contains($contentType, 'application/json') &&
        !str_contains($contentType, 'text/plain')
    ) {
        http_response_code(400);
        echo json_encode(
            ['error' => 'Header Content-Type harus application/json'],
            JSON_UNESCAPED_UNICODE
        );
        exit;
    }
}

/**
 * Middleware 3: Memvalidasi HTTP method terhadap daftar method yang diizinkan pada endpoint.
 * Jika method (misalnya DELETE) tidak didukung, langsung mengembalikan HTTP 405.`
 *
 * @param list<string> $allowedMethods
 */
function pastikanMethodDiizinkan(array $allowedMethods): string
{
    $method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
    if (!in_array($method, $allowedMethods, true)) {
        header('Allow: ' . implode(', ', $allowedMethods));
        http_response_code(405);
        echo json_encode(
            ['error' => 'Method tidak diizinkan'],
            JSON_UNESCAPED_UNICODE
        );
        exit;
    }

    return $method;
}