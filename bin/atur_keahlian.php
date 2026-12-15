<?php
/**
 * SIPERKA - mengatur tag keahlian teknisi melalui CLI (tanpa endpoint HTTP).
 *
 * Pemakaian:
 *   php bin/atur_keahlian.php --daftar
 *       menampilkan master keahlian dan keahlian setiap teknisi
 *   php bin/atur_keahlian.php --email=teknisi@domain --keahlian="Jaringan,Kelistrikan" --ya
 *       MENGGANTI seluruh keahlian teknisi tersebut dengan daftar yang diberikan
 *   php bin/atur_keahlian.php --email=teknisi@domain --keahlian="" --ya
 *       mengosongkan keahlian teknisi tersebut
 *
 * - Nama keahlian harus ada di tabel keahlian (master, lihat database/seed.sql).
 * - Hanya akun ber-role teknisi (juga dijaga trigger database).
 * - Database tujuan mengikuti .env (DB_NAME), selalu ditampilkan, dan hanya
 *   menulis bila diberi --ya. Perubahan dilakukan dalam satu transaksi.
 */
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require_once dirname(__DIR__) . '/config/database.php';

use Siperka\Auth\DaftarEmailInternal;

function keluar(string $pesan, int $kode = 1): never
{
    fwrite($kode === 0 ? STDOUT : STDERR, $pesan . PHP_EOL);
    exit($kode);
}

$opsi = getopt('', ['email:', 'keahlian:', 'daftar', 'ya', 'help']);
$namaDb = ambilNilaiEnv('DB_NAME');
if ($opsi === false || isset($opsi['help']) || (!isset($opsi['daftar']) && !isset($opsi['email'], $opsi['keahlian']))) {
    keluar("Pemakaian:\n  php bin/atur_keahlian.php --daftar\n"
        . "  php bin/atur_keahlian.php --email=teknisi@domain --keahlian=\"Jaringan,Kelistrikan\" --ya", isset($opsi['help']) ? 0 : 1);
}

$pdo = db();
echo "Database tujuan : {$namaDb}\n";
$master = $pdo->query('SELECT id, nama FROM keahlian ORDER BY nama')->fetchAll(PDO::FETCH_KEY_PAIR);

if (isset($opsi['daftar'])) {
    echo 'Master keahlian : ' . implode(', ', $master) . "\n";
    $baris = $pdo->query(
        "SELECT u.nama, u.email, u.status_akun, GROUP_CONCAT(k.nama ORDER BY k.nama SEPARATOR ', ') AS keahlian
         FROM users u LEFT JOIN teknisi_keahlian tk ON tk.teknisi_id = u.id LEFT JOIN keahlian k ON k.id = tk.keahlian_id
         WHERE u.role = 'teknisi' GROUP BY u.id, u.nama, u.email, u.status_akun ORDER BY u.nama"
    )->fetchAll();
    if ($baris === []) {
        keluar('Belum ada akun teknisi.', 0);
    }
    foreach ($baris as $b) {
        printf("- %s <%s> [%s]: %s\n", $b['nama'], $b['email'], $b['status_akun'], $b['keahlian'] ?? '(belum ada)');
    }
    exit(0);
}

$email = DaftarEmailInternal::normalisasi((string) $opsi['email']);
$stmt = $pdo->prepare('SELECT id, nama, role FROM users WHERE email = :email');
$stmt->execute(['email' => $email]);
$teknisi = $stmt->fetch();
if ($teknisi === false || $teknisi['role'] !== 'teknisi') {
    keluar('Gagal: akun teknisi dengan email tersebut tidak ditemukan.');
}

$diminta = array_values(array_unique(array_filter(array_map('trim', explode(',', (string) $opsi['keahlian'])), 'strlen')));
$idMaster = array_change_key_case(array_flip($master), CASE_LOWER);
$keahlianId = [];
foreach ($diminta as $nama) {
    $id = $idMaster[mb_strtolower($nama)] ?? null;
    if ($id === null) {
        keluar("Gagal: keahlian \"{$nama}\" tidak ada di master. Pilihan: " . implode(', ', $master));
    }
    $keahlianId[] = (int) $id;
}

echo "Teknisi         : {$teknisi['nama']} <{$email}>\n";
echo 'Keahlian baru   : ' . ($keahlianId === [] ? '(kosong)' : implode(', ', array_map(static fn ($id) => $master[$id], $keahlianId))) . "\n";
if (!isset($opsi['ya'])) {
    keluar('Belum ada perubahan. Tambahkan --ya untuk menyimpan.', 1);
}

$pdo->beginTransaction();
try {
    $pdo->prepare('DELETE FROM teknisi_keahlian WHERE teknisi_id = :t')->execute(['t' => $teknisi['id']]);
    $tambah = $pdo->prepare('INSERT INTO teknisi_keahlian (teknisi_id, keahlian_id) VALUES (:t, :k)');
    foreach ($keahlianId as $id) {
        $tambah->execute(['t' => $teknisi['id'], 'k' => $id]);
    }
    $pdo->commit();
} catch (Throwable $e) {
    $pdo->rollBack();
    error_log('[SIPERKA atur_keahlian] ' . $e->getMessage());
    keluar('Gagal menyimpan keahlian (lihat error_log).');
}
keluar("Berhasil: keahlian teknisi diperbarui di database {$namaDb}.", 0);
