<?php
declare(strict_types=1);

namespace Siperka\Exceptions;

use RuntimeException;

/**
 * Dilempar LaporanRepository::buat() ketika Idempotency-Key sudah diklaim
 * transaksi lain (PRIMARY KEY idempotensi_laporan). Transaksi sudah
 * di-rollback; pemanggil membaca hasil yang tersimpan lalu membalas ulang.
 */
final class KunciIdempotensiTerpakai extends RuntimeException
{
}
