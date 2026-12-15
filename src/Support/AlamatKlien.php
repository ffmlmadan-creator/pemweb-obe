<?php
declare(strict_types=1);

namespace Siperka\Support;

/**
 * Menentukan sumber request untuk rate limiting.
 *
 * - Default: hanya REMOTE_ADDR (alamat yang benar-benar terhubung ke server).
 * - X-Forwarded-For HANYA dipercaya bila REMOTE_ADDR termasuk proxy tepercaya
 *   (env TRUSTED_PROXIES, daftar IP dipisah koma). Rantai dibaca dari kanan;
 *   IP pertama yang bukan proxy tepercaya dianggap klien.
 * - IPv6 dinormalisasi ke prefiks /64 agar satu pelanggan tidak dapat
 *   berganti-ganti alamat di subnetnya untuk menghindari batas.
 */
final class AlamatKlien
{
    /**
     * @param array<string, mixed> $server biasanya $_SERVER
     * @param list<string> $proxyTepercaya
     */
    public static function sumber(array $server, array $proxyTepercaya): string
    {
        $remote = self::validIp((string) ($server['REMOTE_ADDR'] ?? '')) ?? 'tidak-diketahui';
        if ($remote === 'tidak-diketahui' || !in_array($remote, $proxyTepercaya, true)) {
            return self::normalisasi($remote);
        }

        $rantai = array_map('trim', explode(',', (string) ($server['HTTP_X_FORWARDED_FOR'] ?? '')));
        for ($i = count($rantai) - 1; $i >= 0; $i--) {
            $ip = self::validIp($rantai[$i]);
            if ($ip === null) {
                break; // rantai rusak -> pakai alamat proxy saja
            }
            if (!in_array($ip, $proxyTepercaya, true)) {
                return self::normalisasi($ip);
            }
        }
        return self::normalisasi($remote);
    }

    /**
     * true bila request datang LANGSUNG dari proxy tepercaya (hanya saat itu
     * header X-Forwarded-* boleh dibaca).
     *
     * @param array<string, mixed> $server
     * @param list<string> $proxyTepercaya
     */
    public static function dariProxyTepercaya(array $server, array $proxyTepercaya): bool
    {
        $remote = self::validIp((string) ($server['REMOTE_ADDR'] ?? ''));
        return $remote !== null && in_array($remote, $proxyTepercaya, true);
    }

    /** @return list<string> */
    public static function daftarProxy(string $nilaiEnv): array
    {
        $daftar = [];
        foreach (explode(',', $nilaiEnv) as $bagian) {
            $ip = self::validIp(trim($bagian));
            if ($ip !== null) {
                $daftar[] = $ip;
            }
        }
        return $daftar;
    }

    private static function validIp(string $ip): ?string
    {
        $hasil = filter_var($ip, FILTER_VALIDATE_IP);
        return $hasil === false ? null : $hasil;
    }

    private static function normalisasi(string $ip): string
    {
        if (filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_IPV6) !== false) {
            $biner = inet_pton($ip);
            return $biner === false ? $ip : bin2hex(substr($biner, 0, 8)) . '::/64';
        }
        return $ip;
    }
}
