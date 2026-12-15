<?php
/**
 * SIPERKA - pengujian terisolasi: Validator, Repository, Otorisasi, transaksi.
 *
 * Jalankan (CLI saja) terhadap DATABASE UJI, bukan database aplikasi:
 *   TEST_DB_NAME=siperka_api_test php tests/run_tests.php
 *
 * Siapkan database uji:
 *   sed 's/pemweb_obe/siperka_api_test/g' database/schema.sql | mysql -uroot
 *   mysql -uroot siperka_api_test < database/seed.sql
 *
 * Keamanan data:
 *   - Menolak berjalan bila TEST_DB_NAME kosong atau sama dengan DB_NAME aplikasi.
 *   - Uji yang menulis data dibungkus transaksi lalu di-ROLLBACK, kecuali uji
 *     commit/rollback nyata yang membersihkan datanya sendiri.
 */
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

require_once dirname(__DIR__) . '/vendor/autoload.php';
date_default_timezone_set('Asia/Makassar');

use Siperka\Auth\DaftarEmailInternal;
use Siperka\Auth\Otorisasi;
use Siperka\Exceptions\ApiException;
use Siperka\Layanan\AlurLaporan;
use Siperka\Layanan\KecocokanKeahlian;
use Siperka\Repositories\AlatRepository;
use Siperka\Repositories\LaporanRepository;
use Siperka\Repositories\PenugasanRepository;
use Siperka\Repositories\UserRepository;
use Siperka\Exceptions\KunciIdempotensiTerpakai;
use Siperka\Support\AlamatKlien;
use Siperka\Support\BatasLaju;
use Siperka\Validation\AlatValidator;
use Siperka\Validation\LaporanValidator;

// ---------------------------------------------------------------------
// Koneksi ke database uji + pengaman
// ---------------------------------------------------------------------
$namaDb = getenv('TEST_DB_NAME') ?: '';
if ($namaDb === '' || $namaDb === 'pemweb_obe' || !str_contains($namaDb, 'test')) {
    fwrite(STDERR, "TOLAK: set TEST_DB_NAME ke database uji (nama harus mengandung 'test', bukan pemweb_obe).\n");
    exit(2);
}
$pdo = new PDO(
    'mysql:host=' . (getenv('TEST_DB_HOST') ?: '127.0.0.1') . ";dbname={$namaDb};charset=utf8mb4",
    getenv('TEST_DB_USER') ?: 'root',
    getenv('TEST_DB_PASS') ?: '',
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC, PDO::ATTR_EMULATE_PREPARES => false]
);

// ---------------------------------------------------------------------
// Mini test runner
// ---------------------------------------------------------------------
$hasil = [];
function uji(string $nama, callable $fn): void
{
    global $hasil;
    try {
        $fn();
        $hasil[] = [$nama, 'LULUS', ''];
    } catch (Throwable $e) {
        $hasil[] = [$nama, 'GAGAL', $e::class . ': ' . $e->getMessage()];
    }
}
function pastikan(bool $kondisi, string $pesan = 'kondisi tidak terpenuhi'): void
{
    if (!$kondisi) {
        throw new RuntimeException($pesan);
    }
}
/** Pastikan callable melempar ApiException dengan status tertentu; kembalikan exception-nya. */
function pastikanApi(int $status, callable $fn): ApiException
{
    try {
        $fn();
    } catch (ApiException $e) {
        pastikan($e->status === $status, "status {$e->status}, diharapkan {$status} ({$e->getMessage()})");
        return $e;
    }
    throw new RuntimeException("tidak ada ApiException {$status}");
}
/** Jalankan dalam transaksi lalu ROLLBACK. */
function dalamTransaksi(PDO $pdo, callable $fn): void
{
    $pdo->beginTransaction();
    try {
        $fn();
    } finally {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
    }
}

$alatValid = ['nama' => 'Proyektor Uji', 'kategori' => 'Elektronik', 'jumlah' => 2, 'kondisi' => 'Baik', 'lokasi' => 'Lab Uji'];
$laporanValid = [
    'nama_pelapor' => 'Pelapor Uji', 'identitas_nomor' => '2440302001', 'email_pelapor' => 'pelapor@uji.invalid',
    'kategori_fasilitas' => 'jaringan', 'tingkat_urgensi' => 'tinggi', 'jumlah_fasilitas' => '2',
    'lokasi_gedung' => 'Gedung SBSN, Lab Komputer 1', 'tanggal_ditemukan' => date('Y-m-d'),
    'deskripsi_laporan' => 'Switch lab mati total sejak pagi',
];

// =====================================================================
// A. Validator inventaris
// =====================================================================
uji('A01 Alat valid lolos, kondisi default Baik', function () use ($alatValid) {
    $in = $alatValid; unset($in['kondisi']);
    $d = AlatValidator::untukBuat($in);
    pastikan($d['kondisi'] === 'Baik' && $d['jumlah'] === 2);
});
uji('A02 Field wajib kosong -> 422 per field', function () {
    $e = pastikanApi(422, fn () => AlatValidator::untukBuat([]));
    pastikan(array_keys($e->details) === ['nama', 'kategori', 'jumlah', 'lokasi'], json_encode($e->details));
});
uji('A03 Kategori di luar schema ditolak (case-sensitive)', function () use ($alatValid) {
    pastikanApi(422, fn () => AlatValidator::untukBuat(['kategori' => 'Mebel'] + $alatValid));
    pastikanApi(422, fn () => AlatValidator::untukBuat(['kategori' => 'jaringan'] + $alatValid));
});
uji('A04 Jumlah negatif / pecahan / teks / boolean ditolak', function () use ($alatValid) {
    foreach ([-1, 1.5, '12abc', true, '1e3', [], '99999999999999999999'] as $j) {
        pastikanApi(422, fn () => AlatValidator::untukBuat(['jumlah' => $j] + $alatValid));
    }
});
uji('A05 Jumlah string angka "7" diterima jadi int', function () use ($alatValid) {
    pastikan(AlatValidator::untukBuat(['jumlah' => '7'] + $alatValid)['jumlah'] === 7);
});
uji('A06 Nama > 120 karakter & lokasi > 150 ditolak', function () use ($alatValid) {
    $e = pastikanApi(422, fn () => AlatValidator::untukBuat(['nama' => str_repeat('a', 121), 'lokasi' => str_repeat('b', 151)] + $alatValid));
    pastikan(isset($e->details['nama'], $e->details['lokasi']));
});
uji('A07 Nama bukan teks (angka/array) ditolak', function () use ($alatValid) {
    pastikanApi(422, fn () => AlatValidator::untukBuat(['nama' => 123] + $alatValid));
    pastikanApi(422, fn () => AlatValidator::untukBuat(['nama' => ['x']] + $alatValid));
});
uji('A08 Karakter kontrol di tengah teks ditolak (di ujung dibuang trim)', function () use ($alatValid) {
    pastikanApi(422, fn () => AlatValidator::untukBuat(['nama' => "Proye\x00ktor"] + $alatValid));
    pastikanApi(422, fn () => AlatValidator::untukBuat(['nama' => "Proye\x1Bktor"] + $alatValid));
    pastikan(AlatValidator::untukBuat(['nama' => "  Proyektor\n"] + $alatValid)['nama'] === 'Proyektor');
});
uji('A09 PUT wajib kelima field', function () {
    $e = pastikanApi(422, fn () => AlatValidator::untukPerbarui(['nama' => 'X'], false));
    pastikan(count($e->details) === 4, json_encode($e->details));
});
uji('A10 PATCH hanya field terkirim; body tanpa field -> 422', function () {
    pastikan(AlatValidator::untukPerbarui(['jumlah' => 3], true) === ['jumlah' => 3]);
    pastikanApi(422, fn () => AlatValidator::untukPerbarui(['kode_inventaris' => 'INV-999'], true));
});
uji('A11 Filter kategori: injeksi SQL ditolak 422', function () {
    pastikanApi(422, fn () => AlatValidator::filterKategori("Jaringan' OR '1'='1"));
    pastikan(AlatValidator::filterKategori('') === null && AlatValidator::filterKategori('Jaringan') === 'Jaringan');
});

// =====================================================================
// B. Validator laporan
// =====================================================================
uji('B01 Laporan valid lolos, alat_id opsional = null', function () use ($laporanValid) {
    $d = LaporanValidator::untukBuat($laporanValid);
    pastikan($d['alat_id'] === null && $d['jumlah_fasilitas'] === 2);
});
uji('B02 Semua field wajib kosong -> 9 error', function () {
    $e = pastikanApi(422, fn () => LaporanValidator::untukBuat([]));
    pastikan(count($e->details) === 9, json_encode($e->details));
});
uji('B03 Kategori & urgensi di luar formulir ditolak', function () use ($laporanValid) {
    $e = pastikanApi(422, fn () => LaporanValidator::untukBuat(['kategori_fasilitas' => 'kebersihan', 'tingkat_urgensi' => 'darurat'] + $laporanValid));
    pastikan(isset($e->details['kategori_fasilitas'], $e->details['tingkat_urgensi']));
});
uji('B04 Email tidak valid ditolak', function () use ($laporanValid) {
    pastikanApi(422, fn () => LaporanValidator::untukBuat(['email_pelapor' => 'bukan-email'] + $laporanValid));
});
uji('B05 Tanggal masa depan / tidak ada di kalender ditolak', function () use ($laporanValid) {
    pastikanApi(422, fn () => LaporanValidator::untukBuat(['tanggal_ditemukan' => date('Y-m-d', strtotime('+1 day'))] + $laporanValid));
    pastikanApi(422, fn () => LaporanValidator::untukBuat(['tanggal_ditemukan' => '2026-02-30'] + $laporanValid));
});
uji('B06 Jumlah unit 0 ditolak; deskripsi < 10 karakter ditolak', function () use ($laporanValid) {
    $e = pastikanApi(422, fn () => LaporanValidator::untukBuat(['jumlah_fasilitas' => '0', 'deskripsi_laporan' => 'rusak'] + $laporanValid));
    pastikan(isset($e->details['jumlah_fasilitas'], $e->details['deskripsi_laporan']));
});
uji('B07 NPM/NIP huruf ditolak; NIP berspasi diterima', function () use ($laporanValid) {
    pastikanApi(422, fn () => LaporanValidator::untukBuat(['identitas_nomor' => "1' OR '1'='1"] + $laporanValid));
    pastikan(LaporanValidator::untukBuat(['identitas_nomor' => '19800101 200501 1 001'] + $laporanValid)['identitas_nomor'] === '19800101 200501 1 001');
});
uji('B08 Deskripsi multi-baris diterima', function () use ($laporanValid) {
    pastikan(str_contains(LaporanValidator::untukBuat(['deskripsi_laporan' => "Baris satu rusak\nBaris dua"] + $laporanValid)['deskripsi_laporan'], "\n"));
});

// =====================================================================
// C. AlatRepository (transaksi + rollback)
// =====================================================================
$repoAlat = new AlatRepository($pdo);

uji('C01 semua() mengembalikan 10 item seed, terbaru dulu', function () use ($repoAlat) {
    $d = $repoAlat->semua();
    pastikan(count($d) === 10 && $d[0]['id'] > $d[9]['id']);
});
uji('C02 Filter kategori Jaringan = 2 item', function () use ($repoAlat) {
    pastikan(count($repoAlat->semua('Jaringan')) === 2);
});
uji('C03 Filter dengan payload injeksi tidak membocorkan data (prepared)', function () use ($repoAlat) {
    pastikan($repoAlat->semua("Jaringan' OR '1'='1") === []);
});
// --- Sequence kode inventaris (tabel urutan_kode) --------------------
$seqAwal = $repoAlat->nomorTerakhir();
$kodeKe = fn (int $n): string => sprintf('INV-%03d', $n);
$jumlahAlat = fn (): int => (int) $pdo->query('SELECT COUNT(*) FROM alat')->fetchColumn();

uji('C04 Sequence tersedia (migration 002) dan >= kode tertinggi', function () use ($pdo, $seqAwal) {
    $maks = (int) $pdo->query("SELECT COALESCE(MAX(CAST(SUBSTRING(kode_inventaris,5) AS UNSIGNED)),0) FROM alat WHERE kode_inventaris REGEXP '^INV-[0-9]+$'")->fetchColumn();
    pastikan($seqAwal !== null && $seqAwal >= $maks, "seq={$seqAwal} maks={$maks}");
});
uji('C05 POST -> INSERT nyata dengan kode = sequence + 1', function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe) {
        $a = $repoAlat->buat(AlatValidator::untukBuat($alatValid));
        pastikan($a['kode_inventaris'] === $kodeKe($seqAwal + 1), 'kode=' . $a['kode_inventaris']);
        $cek = $pdo->prepare('SELECT nama FROM alat WHERE id = ?');
        $cek->execute([$a['id']]);
        pastikan($cek->fetchColumn() === 'Proyektor Uji', 'baris tidak ada di DB');
        pastikan($repoAlat->nomorTerakhir() === $seqAwal + 1);
    });
});
uji('C06 Dua POST berurutan -> nomor berurutan & unik', function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe) {
    dalamTransaksi($pdo, function () use ($repoAlat, $alatValid, $seqAwal, $kodeKe) {
        $a = $repoAlat->buat(AlatValidator::untukBuat($alatValid));
        $b = $repoAlat->buat(AlatValidator::untukBuat($alatValid));
        pastikan([$a['kode_inventaris'], $b['kode_inventaris']] === [$kodeKe($seqAwal + 1), $kodeKe($seqAwal + 2)]);
    });
});
uji('C07 Hapus kode tertinggi -> nomor TIDAK dipakai ulang (bukan MAX+1)', function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe) {
        $a = $repoAlat->buat(AlatValidator::untukBuat($alatValid));          // seq+1
        pastikan($repoAlat->hapus((int) $a['id']) === true);                 // hapus kode tertinggi
        $b = $repoAlat->buat(AlatValidator::untukBuat($alatValid));          // harus seq+2
        pastikan($b['kode_inventaris'] === $kodeKe($seqAwal + 2), "kode baru={$b['kode_inventaris']}, kode terhapus={$a['kode_inventaris']}");
        $dipakai = $pdo->prepare('SELECT COUNT(*) FROM alat WHERE kode_inventaris = ?');
        $dipakai->execute([$a['kode_inventaris']]);
        pastikan((int) $dipakai->fetchColumn() === 0);
    });
});
uji('C08a Nomor sudah dipakai baris lain -> dilewati, ambil nomor berikutnya', function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe) {
        $pdo->prepare("INSERT INTO alat (kode_inventaris,nama,kategori,jumlah,kondisi,lokasi) VALUES (?,'Data manual','Komputer',1,'Baik','X')")
            ->execute([$kodeKe($seqAwal + 1)]);
        $a = $repoAlat->buat(AlatValidator::untukBuat($alatValid));
        pastikan($a['kode_inventaris'] === $kodeKe($seqAwal + 2) && $repoAlat->nomorTerakhir() === $seqAwal + 2);
    });
});
uji('C08b Semua percobaan bentrok -> 409; sequence & tabel tidak berubah', function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe, $jumlahAlat) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat, $alatValid, $seqAwal, $kodeKe, $jumlahAlat) {
        $ins = $pdo->prepare("INSERT INTO alat (kode_inventaris,nama,kategori,jumlah,kondisi,lokasi) VALUES (?,'Data manual','Komputer',1,'Baik','X')");
        for ($i = 1; $i <= 5; $i++) {
            $ins->execute([$kodeKe($seqAwal + $i)]);
        }
        $sebelum = $jumlahAlat();
        pastikanApi(409, fn () => $repoAlat->buat(AlatValidator::untukBuat($alatValid)));
        pastikan($jumlahAlat() === $sebelum && $repoAlat->nomorTerakhir() === $seqAwal, 'seq=' . $repoAlat->nomorTerakhir());
    });
});
uji('C08c INSERT gagal (transaksi nyata) -> rollback, sequence tidak naik', function () use ($repoAlat, $alatValid, $seqAwal, $jumlahAlat) {
    $sebelum = $jumlahAlat();
    $gagal = false;
    try {
        // Lewati validator agar INSERT ditolak database (kategori di luar ENUM)
        $repoAlat->buat(['kategori' => 'Mebel'] + AlatValidator::untukBuat($alatValid));
    } catch (PDOException) {
        $gagal = true;
    }
    pastikan($gagal && $jumlahAlat() === $sebelum && $repoAlat->nomorTerakhir() === $seqAwal, 'seq=' . $repoAlat->nomorTerakhir());
});
uji('C08d Sequence belum dimigrasi -> error jelas, tidak ada baris', function () use ($pdo, $repoAlat, $alatValid, $jumlahAlat) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat, $alatValid, $jumlahAlat) {
        $pdo->exec("UPDATE urutan_kode SET nama = 'disembunyikan_uji' WHERE nama = 'alat_inventaris'");
        $sebelum = $jumlahAlat();
        $pesan = '';
        try {
            $repoAlat->buat(AlatValidator::untukBuat($alatValid));
        } catch (RuntimeException $e) {
            $pesan = $e->getMessage();
        }
        pastikan(str_contains($pesan, 'migration') && $jumlahAlat() === $sebelum, $pesan);
    });
});
uji('C08 PUT memperbarui DB; kode_inventaris tidak berubah', function () use ($pdo, $repoAlat) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat) {
        $id = (int) $pdo->query("SELECT id FROM alat WHERE kode_inventaris='INV-002'")->fetchColumn();
        $data = AlatValidator::untukPerbarui(['nama' => 'Proyektor Baru', 'kategori' => 'Elektronik', 'jumlah' => 9, 'kondisi' => 'Rusak', 'lokasi' => 'Gudang', 'kode_inventaris' => 'INV-999'], false);
        $a = $repoAlat->perbarui($id, $data);
        pastikan($a['nama'] === 'Proyektor Baru' && $a['jumlah'] === 9 && $a['kondisi'] === 'Rusak' && $a['kode_inventaris'] === 'INV-002');
    });
});
uji('C09 PATCH hanya mengubah field terkirim', function () use ($pdo, $repoAlat) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat) {
        $id = (int) $pdo->query("SELECT id FROM alat WHERE kode_inventaris='INV-004'")->fetchColumn();
        $lama = $repoAlat->cariById($id);
        $a = $repoAlat->perbarui($id, AlatValidator::untukPerbarui(['kondisi' => 'Perlu Cek'], true));
        pastikan($a['kondisi'] === 'Perlu Cek' && $a['nama'] === $lama['nama'] && $a['jumlah'] === $lama['jumlah']);
    });
});
uji('C10 PUT/PATCH id tidak ada -> null (404)', function () use ($repoAlat) {
    pastikan($repoAlat->perbarui(999999, ['jumlah' => 1]) === null);
});
uji('C11 DELETE alat tanpa relasi -> terhapus dari DB', function () use ($pdo, $repoAlat) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat) {
        $id = (int) $pdo->query("SELECT id FROM alat WHERE kode_inventaris='INV-010'")->fetchColumn();
        pastikan($repoAlat->hapus($id) === true && $repoAlat->cariById($id) === null);
    });
});
uji('C12 DELETE alat yang dirujuk laporan -> 409, data tetap ada', function () use ($pdo, $repoAlat, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoAlat, $laporanValid) {
        $id = (int) $pdo->query("SELECT id FROM alat WHERE kode_inventaris='INV-007'")->fetchColumn();
        (new LaporanRepository($pdo))->buat(['alat_id' => $id] + LaporanValidator::untukBuat($laporanValid));
        $e = pastikanApi(409, fn () => $repoAlat->hapus($id));
        pastikan(str_contains($e->getMessage(), '1 laporan') && $repoAlat->ada($id));
    });
});
uji('C13 DELETE id tidak ada -> false (404)', function () use ($repoAlat) {
    pastikan($repoAlat->hapus(999999) === false);
});

// =====================================================================
// D. LaporanRepository (transaksi laporan + riwayat)
// =====================================================================
$repoLap = new LaporanRepository($pdo);

uji('D01 Laporan tersimpan + riwayat awal (NULL -> Menunggu Verifikasi)', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $h = $repoLap->buat(LaporanValidator::untukBuat($laporanValid));
        pastikan($h['status'] === 'Menunggu Verifikasi');
        $l = $repoLap->cariById($h['id']);
        pastikan($l['nama_pelapor'] === 'Pelapor Uji' && $l['email_pelapor'] === 'pelapor@uji.invalid' && $l['alat_id'] === null);
        pastikan(count($l['riwayat']) === 1 && $l['riwayat'][0]['status_lama'] === null
            && $l['riwayat'][0]['status_baru'] === 'Menunggu Verifikasi' && $l['riwayat'][0]['diubah_oleh'] === null);
    });
});
uji('D02 alat_id yang tidak ada -> 422, tidak ada sisa baris', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $sebelum = (int) $pdo->query('SELECT COUNT(*) FROM laporan_kerusakan')->fetchColumn();
        pastikanApi(422, fn () => $repoLap->buat(['alat_id' => 999999] + LaporanValidator::untukBuat($laporanValid)));
        pastikan((int) $pdo->query('SELECT COUNT(*) FROM laporan_kerusakan')->fetchColumn() === $sebelum);
    });
});
uji('D03 COMMIT nyata (tanpa transaksi luar) tersimpan permanen', function () use ($pdo, $repoLap, $laporanValid) {
    $h = $repoLap->buat(['nama_pelapor' => 'UJI COMMIT'] + LaporanValidator::untukBuat($laporanValid));
    $n = $pdo->query("SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id = {$h['id']}")->fetchColumn();
    pastikan((int) $n === 1 && !$pdo->inTransaction());
    // bersihkan (database uji)
    $pdo->exec("DELETE FROM riwayat_status_laporan WHERE laporan_id = {$h['id']}");
    $pdo->exec("DELETE FROM laporan_kerusakan WHERE id = {$h['id']}");
});
uji('D04 ROLLBACK nyata: riwayat gagal -> laporan ikut batal', function () use ($pdo, $repoLap, $laporanValid) {
    // Trigger khusus database uji: gagalkan INSERT riwayat untuk pelapor "UJI ROLLBACK".
    $pdo->exec('DROP TRIGGER IF EXISTS trg_uji_gagal_riwayat');
    $pdo->exec("CREATE TRIGGER trg_uji_gagal_riwayat BEFORE INSERT ON riwayat_status_laporan FOR EACH ROW
        BEGIN
          IF (SELECT nama_pelapor FROM laporan_kerusakan WHERE id = NEW.laporan_id) = 'UJI ROLLBACK' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'simulasi kegagalan riwayat';
          END IF;
        END");
    try {
        $gagal = false;
        try {
            $repoLap->buat(['nama_pelapor' => 'UJI ROLLBACK'] + LaporanValidator::untukBuat($laporanValid));
        } catch (PDOException) {
            $gagal = true;
        }
        pastikan($gagal, 'insert riwayat seharusnya gagal');
        pastikan(!$pdo->inTransaction(), 'transaksi masih terbuka');
        $sisa = (int) $pdo->query("SELECT COUNT(*) FROM laporan_kerusakan WHERE nama_pelapor = 'UJI ROLLBACK'")->fetchColumn();
        pastikan($sisa === 0, "laporan tersisa {$sisa} baris (rollback gagal)");
    } finally {
        $pdo->exec('DROP TRIGGER IF EXISTS trg_uji_gagal_riwayat');
    }
});
uji('D05 SAVEPOINT: gagal di dalam transaksi luar tidak membatalkan pekerjaan luar', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $ok = $repoLap->buat(LaporanValidator::untukBuat($laporanValid));
        pastikanApi(422, fn () => $repoLap->buat(['alat_id' => 999999] + LaporanValidator::untukBuat($laporanValid)));
        pastikan($pdo->inTransaction() && $repoLap->cariById($ok['id']) !== null);
    });
});
uji('D06 daftar() tidak memuat email/NPM/deskripsi', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($repoLap, $laporanValid) {
        $repoLap->buat(LaporanValidator::untukBuat($laporanValid));
        $baris = $repoLap->daftar(null, 10, 0)[0];
        pastikan(!isset($baris['email_pelapor']) && !isset($baris['identitas_nomor']) && !isset($baris['deskripsi_laporan']));
    });
});

// =====================================================================
// E. Otorisasi terisolasi (tanpa endpoint bypass)
// =====================================================================
uji('E01..E08 Otorisasi 401/403/200', function () use ($pdo) {
    dalamTransaksi($pdo, function () use ($pdo) {
        $emails = [];
        $tambah = function (string $role, string $status) use ($pdo, &$emails): array {
            $email = bin2hex(random_bytes(4)) . '@uji.invalid';
            $hash = password_hash('x', PASSWORD_DEFAULT);
            $s = $pdo->prepare('INSERT INTO users (nama, email, password_hash, role, status_akun) VALUES (?, ?, ?, ?, ?)');
            $s->execute(["Uji {$role} {$status}", $email, $hash, $role, $status]);
            $emails[] = $email;
            return [(int) $pdo->lastInsertId(), Otorisasi::sidik($hash)];
        };
        [$admin, $sAdmin] = $tambah('admin', 'aktif');
        [$teknisi, $sTek] = $tambah('teknisi', 'aktif');
        [$adminNonaktif, $sNon] = $tambah('admin', 'nonaktif');
        $o = new Otorisasi(new UserRepository($pdo), new DaftarEmailInternal($emails));

        pastikanApi(401, fn () => $o->periksa(null, null, ['admin']));               // E01 belum login
        pastikanApi(401, fn () => $o->periksa("1 OR 1=1", $sAdmin, ['admin']));      // E02 session rusak/injeksi
        pastikanApi(401, fn () => $o->periksa(999999999, $sAdmin, ['admin']));       // E03 akun sudah tidak ada
        pastikanApi(401, fn () => $o->periksa($adminNonaktif, $sNon, ['admin']));    // E04 akun nonaktif
        pastikanApi(403, fn () => $o->periksa($teknisi, $sTek, ['admin']));          // E05 role tidak sesuai
        pastikan($o->periksa($admin, $sAdmin, ['admin'])['role'] === 'admin');        // E06 admin lolos
        pastikan($o->periksa((string) $admin, $sAdmin, ['admin'])['id'] === $admin);  // E07 id string dari session
        // E08 role diturunkan setelah login -> langsung 403 (role dibaca ulang dari DB)
        $pdo->prepare("UPDATE users SET role = 'teknisi' WHERE id = ?")->execute([$admin]);
        pastikanApi(403, fn () => $o->periksa($admin, $sAdmin, ['admin']));
    });
});

// =====================================================================
// H. Tahap 6: allowlist email, sidik session, login
// =====================================================================
uji('H01 Allowlist: normalisasi trim+lowercase, pemisah koma/spasi/baris, entri rusak diabaikan', function () {
    $d = DaftarEmailInternal::dariEnv(" Admin.Satu@Contoh.invalid ,teknisi@contoh.invalid;\n  bukan-email , *@contoh.invalid ");
    pastikan($d->jumlah() === 2, 'jumlah=' . $d->jumlah());
    pastikan($d->diizinkan('admin.satu@contoh.invalid') && $d->diizinkan('  ADMIN.SATU@CONTOH.INVALID '));
    pastikan($d->diizinkan('teknisi@contoh.invalid'));
    pastikan(!$d->diizinkan('lain@contoh.invalid'), 'wildcard/domain tidak berlaku');
    pastikan(!$d->diizinkan('admin.satu@contoh.invalid.evil'), 'akhiran domain lain');
    pastikan(!$d->diizinkan(''));
});
uji('H02 Allowlist kosong = tidak ada yang diizinkan (fail-closed)', function () {
    pastikan(DaftarEmailInternal::dariEnv('')->jumlah() === 0);
    pastikan(!DaftarEmailInternal::dariEnv('')->diizinkan('admin@uji.invalid'));
    pastikan(!DaftarEmailInternal::dariEnv(' , ; ')->diizinkan(''));
});
uji('H03 Email dikeluarkan dari allowlist -> session lama 401', function () use ($pdo) {
    dalamTransaksi($pdo, function () use ($pdo) {
        $hash = password_hash('x', PASSWORD_DEFAULT);
        $pdo->prepare("INSERT INTO users (nama, email, password_hash, role) VALUES ('Uji H03', 'h03@uji.invalid', ?, 'admin')")->execute([$hash]);
        $id = (int) $pdo->lastInsertId();
        $repo = new UserRepository($pdo);
        pastikan((new Otorisasi($repo, new DaftarEmailInternal(['h03@uji.invalid'])))->periksa($id, Otorisasi::sidik($hash), ['admin'])['id'] === $id);
        pastikanApi(401, fn () => (new Otorisasi($repo, new DaftarEmailInternal(['lain@uji.invalid'])))->periksa($id, Otorisasi::sidik($hash), ['admin']));
    });
});
uji('H04 Password diganti -> sidik lama 401; sidik palsu/kosong 401', function () use ($pdo) {
    dalamTransaksi($pdo, function () use ($pdo) {
        $hash = password_hash('lama', PASSWORD_DEFAULT);
        $pdo->prepare("INSERT INTO users (nama, email, password_hash, role) VALUES ('Uji H04', 'h04@uji.invalid', ?, 'teknisi')")->execute([$hash]);
        $id = (int) $pdo->lastInsertId();
        $o = new Otorisasi(new UserRepository($pdo), new DaftarEmailInternal(['h04@uji.invalid']));
        pastikan($o->periksa($id, Otorisasi::sidik($hash), ['teknisi'])['role'] === 'teknisi');
        pastikanApi(401, fn () => $o->periksa($id, null, ['teknisi']));
        pastikanApi(401, fn () => $o->periksa($id, str_repeat('0', 64), ['teknisi']));
        pastikanApi(401, fn () => $o->periksa($id, ['array'], ['teknisi']));
        $pdo->prepare('UPDATE users SET password_hash = ? WHERE id = ?')->execute([password_hash('baru', PASSWORD_DEFAULT), $id]);
        pastikanApi(401, fn () => $o->periksa($id, Otorisasi::sidik($hash), ['teknisi']));
        pastikan(Otorisasi::sidik($hash) !== $hash && strlen(Otorisasi::sidik($hash)) === 64, 'sidik bukan hash password');
    });
});
uji('H05 akunBolehMasuk: aktif + role valid + allowlist', function () use ($pdo) {
    $o = new Otorisasi(new UserRepository($pdo), new DaftarEmailInternal(['a@uji.invalid']));
    $u = ['email' => 'A@uji.invalid', 'role' => 'admin', 'status_akun' => 'aktif'];
    pastikan($o->akunBolehMasuk($u));
    pastikan(!$o->akunBolehMasuk(['status_akun' => 'nonaktif'] + $u));
    pastikan(!$o->akunBolehMasuk(['role' => 'viewer'] + $u), 'role di luar schema');
    pastikan(!$o->akunBolehMasuk(['email' => 'b@uji.invalid'] + $u));
});
uji('H06 cariUntukLogin tidak peka huruf besar/kecil; perbaruiHashPassword bersyarat', function () use ($pdo) {
    dalamTransaksi($pdo, function () use ($pdo) {
        $pdo->exec("INSERT INTO users (nama, email, password_hash, role) VALUES ('Uji H06', 'h06@uji.invalid', 'hash-lama', 'teknisi')");
        $repo = new UserRepository($pdo);
        $u = $repo->cariUntukLogin('H06@UJI.INVALID');
        pastikan($u !== null && $u['email'] === 'h06@uji.invalid');
        pastikan($repo->cariUntukLogin('tidak-ada@uji.invalid') === null);
        $repo->perbaruiHashPassword((int) $u['id'], 'hash-lain', 'hash-baru');   // hash lama tidak cocok -> tidak berubah
        pastikan($repo->cariUntukLogin('h06@uji.invalid')['password_hash'] === 'hash-lama');
        $repo->perbaruiHashPassword((int) $u['id'], 'hash-lama', 'hash-baru');
        pastikan($repo->cariUntukLogin('h06@uji.invalid')['password_hash'] === 'hash-baru');
    });
});
uji('H07 BatasLaju::reset menghapus hitungan jendela berjalan saja', function () use ($pdo) {
    dalamTransaksi($pdo, function () use ($pdo) {
        $b = new BatasLaju($pdo, str_repeat('r', 32));
        $t = 1_800_000_000;
        for ($i = 0; $i < 3; $i++) {
            $b->catat('uji:h07', 'x', 3, 900, $t);
        }
        pastikan($b->catat('uji:h07', 'x', 3, 900, $t) > 0, 'ke-4 harus ditolak');
        $b->reset('uji:h07', 'x', 900, $t);
        pastikan($b->catat('uji:h07', 'x', 3, 900, $t) === 0, 'setelah reset diizinkan lagi');
        $b->catat('uji:h07', 'y', 1, 900, $t);
        $b->reset('uji:h07', 'x', 900, $t);
        pastikan($b->catat('uji:h07', 'y', 1, 900, $t) > 0, 'sumber lain tidak ikut direset');
    });
});

// =====================================================================
// G. Tahap 5.1: idempotensi, rate limiting, zona waktu
// =====================================================================
$idem = fn (string $kunci, string $sidik = 'sidik-a') => ['kunci_hash' => hash('sha256', $kunci), 'sidik_payload' => hash('sha256', $sidik)];

uji('G01 Laporan + key: klaim tertaut ke laporan, dapat dibaca kembali', function () use ($pdo, $repoLap, $laporanValid, $idem) {
    dalamTransaksi($pdo, function () use ($repoLap, $laporanValid, $idem) {
        $h = $repoLap->buat(LaporanValidator::untukBuat($laporanValid), $idem('kunci-uji-0000000001'));
        $t = $repoLap->cariIdempotensi($idem('kunci-uji-0000000001')['kunci_hash']);
        pastikan($t !== null && (int) $t['laporan_id'] === $h['id'] && $t['sidik_payload'] === hash('sha256', 'sidik-a') && $t['status'] === 'Menunggu Verifikasi');
    });
});
uji('G02 Key sama dipakai lagi -> KunciIdempotensiTerpakai, tidak ada laporan baru', function () use ($pdo, $repoLap, $laporanValid, $idem) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid, $idem) {
        $repoLap->buat(LaporanValidator::untukBuat($laporanValid), $idem('kunci-uji-0000000002'));
        $sebelum = (int) $pdo->query('SELECT COUNT(*) FROM laporan_kerusakan')->fetchColumn();
        $dilempar = false;
        try {
            $repoLap->buat(LaporanValidator::untukBuat($laporanValid), $idem('kunci-uji-0000000002'));
        } catch (KunciIdempotensiTerpakai) {
            $dilempar = true;
        }
        pastikan($dilempar && (int) $pdo->query('SELECT COUNT(*) FROM laporan_kerusakan')->fetchColumn() === $sebelum && $pdo->inTransaction());
    });
});
uji('G03 Transaksi gagal -> key tidak tercatat -> ulang dengan key sama berhasil', function () use ($pdo, $repoLap, $laporanValid, $idem) {
    $pdo->exec('DROP TRIGGER IF EXISTS trg_uji_gagal_riwayat');
    $pdo->exec("CREATE TRIGGER trg_uji_gagal_riwayat BEFORE INSERT ON riwayat_status_laporan FOR EACH ROW
        BEGIN
          IF (SELECT nama_pelapor FROM laporan_kerusakan WHERE id = NEW.laporan_id) = 'UJI IDEMPOTENSI' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'simulasi kegagalan';
          END IF;
        END");
    $kunci = $idem('kunci-uji-0000000003');
    $data = ['nama_pelapor' => 'UJI IDEMPOTENSI'] + LaporanValidator::untukBuat($laporanValid);
    try {
        $gagal = false;
        try { $repoLap->buat($data, $kunci); } catch (PDOException) { $gagal = true; }
        pastikan($gagal && $repoLap->cariIdempotensi($kunci['kunci_hash']) === null, 'klaim key tidak ikut di-rollback');
    } finally {
        $pdo->exec('DROP TRIGGER IF EXISTS trg_uji_gagal_riwayat');
    }
    $h = $repoLap->buat($data, $kunci); // percobaan ulang, key yang sama
    $t = $repoLap->cariIdempotensi($kunci['kunci_hash']);
    pastikan((int) $t['laporan_id'] === $h['id'] && (int) $pdo->query("SELECT COUNT(*) FROM laporan_kerusakan WHERE nama_pelapor = 'UJI IDEMPOTENSI'")->fetchColumn() === 1);
    // bersihkan (database uji)
    $pdo->exec("DELETE FROM idempotensi_laporan WHERE laporan_id = {$h['id']}");
    $pdo->exec("DELETE FROM riwayat_status_laporan WHERE laporan_id = {$h['id']}");
    $pdo->exec("DELETE FROM laporan_kerusakan WHERE id = {$h['id']}");
});
uji('G04 BatasLaju: batas per jendela, sumber terpisah, jendela baru direset', function () use ($pdo) {
    dalamTransaksi($pdo, function () use ($pdo) {
        $b = new BatasLaju($pdo, str_repeat('r', 32));
        $t0 = 1_800_000_000; // awal jendela 60 detik
        $hasil = array_map(fn () => $b->catat('uji', '10.0.0.1', 3, 60, $t0 + 5), range(1, 4));
        pastikan($hasil[0] === 0 && $hasil[1] === 0 && $hasil[2] === 0 && $hasil[3] === 55, json_encode($hasil));
        pastikan($b->catat('uji', '10.0.0.2', 3, 60, $t0 + 5) === 0, 'sumber lain ikut terbatas');
        pastikan($b->catat('uji', '10.0.0.1', 3, 60, $t0 + 61) === 0, 'jendela berikutnya tidak direset');
        pastikan($b->catat('uji', '10.0.0.1', 0, 60, $t0) === 0, 'kebijakan 0 harus nonaktif');
        $mentah = (int) $pdo->query("SELECT COUNT(*) FROM batas_laju WHERE kunci_hash LIKE '%10.0.0%'")->fetchColumn();
        pastikan($mentah === 0 && strlen((string) $pdo->query('SELECT kunci_hash FROM batas_laju LIMIT 1')->fetchColumn()) === 64, 'IP mentah tersimpan');
    });
});
uji('G05 BatasLaju: parsing kebijakan env & rahasia', function () {
    pastikan(BatasLaju::kebijakan('60/600', '1/1') === [60, 600] && BatasLaju::kebijakan('', '5/600') === [5, 600]
        && BatasLaju::kebijakan('0', '5/600') === [0, 0] && @BatasLaju::kebijakan('abc', '5/600') === [5, 600]);
    $env = str_repeat('x', 40);
    pastikan(BatasLaju::rahasia($env, '/tidak/dipakai') === $env);
    $file = sys_get_temp_dir() . '/siperka_uji_rahasia_' . bin2hex(random_bytes(4));
    $r1 = BatasLaju::rahasia('pendek', $file);
    $r2 = BatasLaju::rahasia('', $file);
    @unlink($file);
    pastikan(strlen($r1) === 64 && $r1 === $r2, 'rahasia file tidak stabil');
});
uji('G06 AlamatKlien: X-Forwarded-For hanya dipercaya dari proxy tepercaya', function () {
    $palsu = ['REMOTE_ADDR' => '203.0.113.7', 'HTTP_X_FORWARDED_FOR' => '1.2.3.4'];
    pastikan(AlamatKlien::sumber($palsu, []) === '203.0.113.7', 'XFF dari klien tak tepercaya dipakai');
    $viaProxy = ['REMOTE_ADDR' => '10.0.0.1', 'HTTP_X_FORWARDED_FOR' => '9.9.9.9, 198.51.100.4, 10.0.0.2'];
    pastikan(AlamatKlien::sumber($viaProxy, ['10.0.0.1', '10.0.0.2']) === '198.51.100.4', 'IP klien di balik proxy salah');
    pastikan(AlamatKlien::sumber(['REMOTE_ADDR' => '10.0.0.1', 'HTTP_X_FORWARDED_FOR' => 'bukan-ip'], ['10.0.0.1']) === '10.0.0.1');
    pastikan(AlamatKlien::sumber(['REMOTE_ADDR' => '2001:db8:abcd:12::1'], []) === AlamatKlien::sumber(['REMOTE_ADDR' => '2001:db8:abcd:12:ffff::9'], []), 'IPv6 /64 tidak diringkas');
    pastikan(AlamatKlien::daftarProxy(' 10.0.0.1, salah ,::1') === ['10.0.0.1', '::1']);
});
uji('G07 Zona waktu: "hari ini" WITA konsisten di batas tengah malam', function () use ($laporanValid) {
    $wita = new DateTimeZone('Asia/Makassar');
    $kasus = ['2026-11-14T15:59:59Z' => '2026-11-14', '2026-11-14T16:00:00Z' => '2026-11-15', '2026-12-31T16:30:00Z' => '2027-01-01'];
    foreach ($kasus as $utc => $harap) {
        $hariIni = (new DateTimeImmutable($utc))->setTimezone($wita)->setTime(0, 0);
        pastikan($hariIni->format('Y-m-d') === $harap, "{$utc} -> {$hariIni->format('Y-m-d')}");
        LaporanValidator::untukBuat(['tanggal_ditemukan' => $harap] + $laporanValid, $hariIni); // hari ini diterima
        $besok = $hariIni->modify('+1 day')->format('Y-m-d');
        pastikanApi(422, fn () => LaporanValidator::untukBuat(['tanggal_ditemukan' => $besok] + $laporanValid, $hariIni));
    }
    pastikan(date_default_timezone_get() === 'Asia/Makassar');
});

// =====================================================================
// I. Tahap 7: verifikasi, penugasan, pekerjaan teknisi (AlurLaporan)
// =====================================================================
/**
 * Menyiapkan akun & laporan uji di dalam transaksi luar (di-ROLLBACK oleh dalamTransaksi).
 * @return array{admin: int, tek1: int, tek2: int, tekNon: int, tekLuar: int, alur: AlurLaporan, lap: callable}
 */
function siapkanAlur(PDO $pdo, LaporanRepository $repoLap, array $laporanValid): array
{
    $h = password_hash('x', PASSWORD_DEFAULT);
    $tambah = function (string $nama, string $email, string $role, string $status = 'aktif') use ($pdo, $h): int {
        $pdo->prepare('INSERT INTO users (nama, email, password_hash, role, status_akun) VALUES (?, ?, ?, ?, ?)')
            ->execute([$nama, $email, $h, $role, $status]);
        return (int) $pdo->lastInsertId();
    };
    $ids = [
        'admin' => $tambah('Admin Alur', 'admin.alur@uji.invalid', 'admin'),
        'tek1' => $tambah('Teknisi Satu', 'tek1.alur@uji.invalid', 'teknisi'),
        'tek2' => $tambah('Teknisi Dua', 'tek2.alur@uji.invalid', 'teknisi'),
        'tekNon' => $tambah('Teknisi Nonaktif', 'teknon.alur@uji.invalid', 'teknisi', 'nonaktif'),
        'tekLuar' => $tambah('Teknisi Luar', 'tekluar.alur@uji.invalid', 'teknisi'),
    ];
    $jaringan = (int) $pdo->query("SELECT id FROM keahlian WHERE nama = 'Jaringan'")->fetchColumn();
    $pdo->prepare('INSERT INTO teknisi_keahlian (teknisi_id, keahlian_id) VALUES (?, ?)')->execute([$ids['tek2'], $jaringan]);
    $allow = new DaftarEmailInternal(['admin.alur@uji.invalid', 'tek1.alur@uji.invalid', 'tek2.alur@uji.invalid', 'teknon.alur@uji.invalid']);
    return $ids + [
        'alur' => new AlurLaporan($pdo, $allow),
        'lap' => fn (array $ubah = []): int => $repoLap->buat($ubah + LaporanValidator::untukBuat($laporanValid))['id'],
    ];
}
function statusLap(PDO $pdo, int $id): string
{
    return (string) $pdo->query("SELECT status FROM laporan_kerusakan WHERE id = {$id}")->fetchColumn();
}

uji('I01 Verifikasi: Menunggu -> Diverifikasi + kolom verifikator + riwayat; kedua kali 409', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l = ($x['lap'])();
        pastikan($x['alur']->verifikasi($l, $x['admin'], 'Diverifikasi', 'Valid', null)['status'] === 'Diverifikasi');
        $b = $pdo->query("SELECT status, diverifikasi_oleh, diverifikasi_pada IS NOT NULL AS ada_waktu, catatan_verifikasi FROM laporan_kerusakan WHERE id = {$l}")->fetch();
        pastikan($b['status'] === 'Diverifikasi' && (int) $b['diverifikasi_oleh'] === $x['admin'] && (int) $b['ada_waktu'] === 1 && $b['catatan_verifikasi'] === 'Valid', json_encode($b));
        $r = $pdo->query("SELECT CONCAT(status_lama,'>',status_baru,'|',diubah_oleh) FROM riwayat_status_laporan WHERE laporan_id = {$l} ORDER BY id DESC LIMIT 1")->fetchColumn();
        pastikan($r === "Menunggu Verifikasi>Diverifikasi|{$x['admin']}", (string) $r);
        pastikanApi(409, fn () => $x['alur']->verifikasi($l, $x['admin'], 'Ditolak', 'Berubah pikiran sekali', null));
        pastikanApi(404, fn () => $x['alur']->verifikasi(999999999, $x['admin'], 'Diverifikasi', null, null));
        pastikanApi(422, fn () => $x['alur']->verifikasi($l, $x['admin'], 'Selesai', null, null));
    });
});
uji('I02 Tolak: alasan wajib >= 10 karakter; laporan ditolak TIDAK dapat ditugaskan', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l = ($x['lap'])();
        pastikanApi(422, fn () => $x['alur']->verifikasi($l, $x['admin'], 'Ditolak', null, null));
        pastikanApi(422, fn () => $x['alur']->verifikasi($l, $x['admin'], 'Ditolak', 'Pendek', null));
        pastikan(statusLap($pdo, $l) === 'Menunggu Verifikasi');
        $x['alur']->verifikasi($l, $x['admin'], 'Ditolak', 'Laporan ganda dengan #12', null);
        pastikan(statusLap($pdo, $l) === 'Ditolak');
        $e = pastikanApi(409, fn () => $x['alur']->tugaskan($l, $x['tek2'], $x['admin'], null));
        pastikan(str_contains($e->getMessage(), 'ditolak'), $e->getMessage());
        pastikan((int) $pdo->query("SELECT COUNT(*) FROM penugasan_teknisi WHERE laporan_id = {$l}")->fetchColumn() === 0);
        pastikan(statusLap($pdo, $l) === 'Ditolak');
    });
});
uji('I03 Tugaskan: wajib Diverifikasi; teknisi nonaktif/di luar allowlist/admin -> 422', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l = ($x['lap'])();
        pastikanApi(409, fn () => $x['alur']->tugaskan($l, $x['tek2'], $x['admin'], null));     // belum diverifikasi
        $x['alur']->verifikasi($l, $x['admin'], 'Diverifikasi', null, null);
        foreach (['tekNon', 'tekLuar', 'admin'] as $k) {
            pastikanApi(422, fn () => $x['alur']->tugaskan($l, $x[$k], $x['admin'], null));
        }
        pastikanApi(422, fn () => $x['alur']->tugaskan($l, 999999999, $x['admin'], null));
        pastikan(statusLap($pdo, $l) === 'Diverifikasi');
    });
});
uji('I04 Tugaskan: penugasan (admin, waktu, catatan) + status Ditugaskan + riwayat bertaut', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l = ($x['lap'])();
        $x['alur']->verifikasi($l, $x['admin'], 'Diverifikasi', null, null);
        $h = $x['alur']->tugaskan($l, $x['tek2'], $x['admin'], 'Cek switch lantai 2');
        $p = $pdo->query("SELECT * FROM penugasan_teknisi WHERE id = {$h['penugasan_id']}")->fetch();
        pastikan((int) $p['teknisi_id'] === $x['tek2'] && (int) $p['ditugaskan_oleh'] === $x['admin'] && $p['ditugaskan_pada'] !== null
            && $p['catatan_penugasan'] === 'Cek switch lantai 2' && $p['catatan_pengerjaan'] === null && $p['status_pekerjaan'] === 'Ditugaskan', json_encode($p));
        pastikan(statusLap($pdo, $l) === 'Ditugaskan');
        pastikan((int) $pdo->query("SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id = {$l} AND penugasan_id = {$h['penugasan_id']} AND status_baru = 'Ditugaskan'")->fetchColumn() === 1);
    });
});
uji('I05 Ganti teknisi: wajib sebut penugasan aktif; lama Dibatalkan, baru aktif; riwayat utuh', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l = ($x['lap'])();
        $x['alur']->verifikasi($l, $x['admin'], 'Diverifikasi', null, null);
        $p1 = $x['alur']->tugaskan($l, $x['tek1'], $x['admin'], 'Awal')['penugasan_id'];
        pastikanApi(409, fn () => $x['alur']->tugaskan($l, $x['tek2'], $x['admin'], null));            // tanpa ganti_penugasan_id
        pastikanApi(409, fn () => $x['alur']->tugaskan($l, $x['tek2'], $x['admin'], null, $p1 + 999));  // id penugasan salah
        pastikanApi(409, fn () => $x['alur']->tugaskan($l, $x['tek1'], $x['admin'], null, $p1));        // teknisi sama
        $h = $x['alur']->tugaskan($l, $x['tek2'], $x['admin'], 'Teknisi satu cuti', $p1);
        pastikan($h['diganti_penugasan_id'] === $p1);
        $rows = $pdo->query("SELECT id, status_pekerjaan, aktif_flag FROM penugasan_teknisi WHERE laporan_id = {$l} ORDER BY id")->fetchAll();
        pastikan(count($rows) === 2 && $rows[0]['status_pekerjaan'] === 'Dibatalkan' && $rows[0]['aktif_flag'] === null
            && $rows[1]['status_pekerjaan'] === 'Ditugaskan' && (int) $rows[1]['aktif_flag'] === 1, json_encode($rows));
        $riw = $pdo->query("SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id = {$l}")->fetchColumn();
        pastikan((int) $riw === 4, "riwayat={$riw}"); // kirim, verifikasi, tugaskan, ganti
        pastikan(str_contains((string) $pdo->query("SELECT catatan FROM riwayat_status_laporan WHERE laporan_id = {$l} ORDER BY id DESC LIMIT 1")->fetchColumn(), 'Teknisi Satu -> Teknisi Dua'));
    });
});
uji('I06 Database menolak penugasan aktif kedua langsung lewat SQL (1062)', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l = ($x['lap'])();
        $x['alur']->verifikasi($l, $x['admin'], 'Diverifikasi', null, null);
        $x['alur']->tugaskan($l, $x['tek1'], $x['admin'], null);
        try {
            (new PenugasanRepository($pdo))->buat($l, $x['tek2'], $x['admin'], null);
            pastikan(false, 'insert penugasan aktif kedua seharusnya ditolak');
        } catch (PDOException $e) {
            pastikan(AlatRepository::errnoMysql($e) === 1062, $e->getMessage());
        }
    });
});
uji('I07 Teknisi: mulai -> catatan -> selesai; validasi status; milik orang lain 404', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $a = $x['alur'];
        $l = ($x['lap'])();
        $a->verifikasi($l, $x['admin'], 'Diverifikasi', null, null);
        $p = $a->tugaskan($l, $x['tek2'], $x['admin'], 'Catatan admin')['penugasan_id'];
        pastikanApi(404, fn () => $a->mulai($p, $x['tek1']));               // bukan miliknya
        pastikanApi(404, fn () => $a->simpanCatatan($p, $x['tek1'], 'x'));
        pastikanApi(404, fn () => $a->mulai(999999999, $x['tek2']));
        pastikanApi(409, fn () => $a->selesai($p, $x['tek2'], 'Belum mulai')); // harus mulai dulu
        $a->simpanCatatan($p, $x['tek2'], 'Survei awal');                      // boleh sebelum mulai
        pastikan($a->mulai($p, $x['tek2'])['status_laporan'] === 'Dalam Perbaikan');
        pastikan(statusLap($pdo, $l) === 'Dalam Perbaikan');
        pastikanApi(409, fn () => $a->mulai($p, $x['tek2']));
        $a->simpanCatatan($p, $x['tek2'], 'Port 3 rusak, diganti');
        $pdo->prepare('UPDATE penugasan_teknisi SET catatan_pengerjaan = NULL WHERE id = ?')->execute([$p]);
        pastikanApi(422, fn () => $a->selesai($p, $x['tek2'], null));         // tanpa catatan
        pastikan($a->selesai($p, $x['tek2'], 'Switch diganti, jaringan normal')['status_laporan'] === 'Selesai');
        $b = $pdo->query("SELECT p.status_pekerjaan, p.catatan_pengerjaan, p.catatan_penugasan, l.status FROM penugasan_teknisi p JOIN laporan_kerusakan l ON l.id = p.laporan_id WHERE p.id = {$p}")->fetch();
        pastikan($b['status_pekerjaan'] === 'Selesai' && $b['status'] === 'Selesai' && $b['catatan_pengerjaan'] === 'Switch diganti, jaringan normal'
            && $b['catatan_penugasan'] === 'Catatan admin', json_encode($b));
        pastikanApi(409, fn () => $a->simpanCatatan($p, $x['tek2'], 'Ubah setelah selesai'));
        pastikanApi(409, fn () => $a->tugaskan($l, $x['tek1'], $x['admin'], null));   // selesai = final
        $jejak = $pdo->query("SELECT GROUP_CONCAT(CONCAT(IFNULL(status_lama,'-'),'>',status_baru) ORDER BY id) FROM riwayat_status_laporan WHERE laporan_id = {$l}")->fetchColumn();
        pastikan($jejak === '->Menunggu Verifikasi,Menunggu Verifikasi>Diverifikasi,Diverifikasi>Ditugaskan,Ditugaskan>Dalam Perbaikan,Dalam Perbaikan>Selesai', (string) $jejak);
    });
});
uji('I08 Teknisi lama setelah diganti: tugas Dibatalkan, tanpa akses detail/bukti/aksi', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l = ($x['lap'])();
        $x['alur']->verifikasi($l, $x['admin'], 'Diverifikasi', null, null);
        $p1 = $x['alur']->tugaskan($l, $x['tek1'], $x['admin'], null)['penugasan_id'];
        $p2 = $x['alur']->tugaskan($l, $x['tek2'], $x['admin'], null, $p1)['penugasan_id'];
        $repo = new PenugasanRepository($pdo);
        pastikan($repo->detailMilikTeknisi($p1, $x['tek1']) === null, 'detail penugasan batal masih terbuka');
        pastikan($repo->detailMilikTeknisi($p2, $x['tek1']) === null, 'detail milik teknisi lain terbuka');
        pastikan($repo->detailMilikTeknisi($p2, $x['tek2']) !== null);
        pastikan(!$repo->teknisiBerhakAtasLaporan($l, $x['tek1']) && $repo->teknisiBerhakAtasLaporan($l, $x['tek2']));
        pastikanApi(409, fn () => $x['alur']->mulai($p1, $x['tek1']));
        $daftar1 = $repo->daftarMilikTeknisi($x['tek1']);
        pastikan(count($daftar1) === 1 && $daftar1[0]['status_pekerjaan'] === 'Dibatalkan' && !isset($daftar1[0]['nama_pelapor']), json_encode($daftar1));
        pastikan(count($repo->daftarMilikTeknisi($x['tek2'])) === 1);
        pastikan($repo->ringkasanTeknisi($x['tek2'])['Ditugaskan'] === 1);
    });
});
uji('I09 ROLLBACK nyata: riwayat gagal -> status laporan & penugasan tidak berubah', function () use ($pdo, $repoLap, $laporanValid) {
    $x = siapkanAlurNyata($pdo, $repoLap, $laporanValid);
    $pdo->exec('DROP TRIGGER IF EXISTS trg_uji_gagal_riwayat');
    $pdo->exec("CREATE TRIGGER trg_uji_gagal_riwayat BEFORE INSERT ON riwayat_status_laporan FOR EACH ROW
        BEGIN
          IF NEW.status_baru = 'Ditugaskan' AND (SELECT nama_pelapor FROM laporan_kerusakan WHERE id = NEW.laporan_id) = 'UJI ROLLBACK ALUR' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'simulasi kegagalan riwayat';
          END IF;
        END");
    try {
        $gagal = false;
        try {
            $x['alur']->tugaskan($x['l'], $x['tek'], $x['admin'], null);
        } catch (PDOException) {
            $gagal = true;
        }
        pastikan($gagal && !$pdo->inTransaction(), 'tugaskan seharusnya gagal & transaksi tertutup');
        pastikan(statusLap($pdo, $x['l']) === 'Diverifikasi', 'status laporan berubah walau riwayat gagal');
        pastikan((int) $pdo->query("SELECT COUNT(*) FROM penugasan_teknisi WHERE laporan_id = {$x['l']}")->fetchColumn() === 0, 'penugasan tersisa');
    } finally {
        $pdo->exec('DROP TRIGGER IF EXISTS trg_uji_gagal_riwayat');
        bersihkanAlurNyata($pdo, $x);
    }
});
uji('I10 teknisiAktif: hanya aktif + allowlist; yang sesuai kategori di atas', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $d = $x['alur']->teknisiAktif('jaringan');
        pastikan(array_column($d, 'nama') === ['Teknisi Dua', 'Teknisi Satu'], json_encode($d));
        pastikan($d[0]['sesuai'] === true && $d[0]['keahlian'] === ['Jaringan'] && $d[1]['sesuai'] === false);
        pastikan(!isset($d[0]['email']), 'email teknisi tidak perlu dikirim');
        pastikan(array_column($x['alur']->teknisiAktif('furnitur'), 'sesuai') === [false, false], 'furnitur tanpa keahlian padanan');
        pastikan(KecocokanKeahlian::untukKategori('sanitasi') === ['Plumbing']);
    });
});
uji('I11 cari(): filter status/kategori/urgensi/tanggal/kata kunci + total; ringkasan per status', function () use ($pdo, $repoLap, $laporanValid) {
    dalamTransaksi($pdo, function () use ($pdo, $repoLap, $laporanValid) {
        $x = siapkanAlur($pdo, $repoLap, $laporanValid);
        $l1 = ($x['lap'])(['lokasi_gedung' => 'Gedung Rektorat Lt 2', 'kategori_fasilitas' => 'kelistrikan', 'tingkat_urgensi' => 'rendah']);
        $l2 = ($x['lap'])();
        $x['alur']->verifikasi($l2, $x['admin'], 'Diverifikasi', null, null);
        $x['alur']->tugaskan($l2, $x['tek2'], $x['admin'], null);
        $hari = date('Y-m-d');
        pastikan($repoLap->cari(['kategori' => 'kelistrikan'], 50, 0)['total'] === 1);
        pastikan($repoLap->cari(['urgensi' => 'rendah', 'status' => 'Menunggu Verifikasi'], 50, 0)['data'][0]['id'] === $l1);
        $h = $repoLap->cari(['status' => 'Ditugaskan'], 50, 0);
        pastikan($h['total'] === 1 && $h['data'][0]['teknisi_nama'] === 'Teknisi Dua', json_encode($h));
        pastikan($repoLap->cari(['q' => 'rektorat'], 50, 0)['total'] === 1);
        pastikan($repoLap->cari(['q' => "#{$l2}"], 50, 0)['data'][0]['id'] === $l2);
        pastikan($repoLap->cari(['q' => '%'], 50, 0)['total'] === 0, 'wildcard % harus di-escape');
        pastikan($repoLap->cari(['dari' => $hari, 'sampai' => $hari], 50, 0)['total'] === 2);
        pastikan($repoLap->cari(['sampai' => date('Y-m-d', strtotime('-1 day'))], 50, 0)['total'] === 0);
        pastikan($repoLap->cari([], 1, 0)['total'] === 2 && count($repoLap->cari([], 1, 0)['data']) === 1);
        $r = $repoLap->ringkasan();
        pastikan($r['Menunggu Verifikasi'] === 1 && $r['Ditugaskan'] === 1 && array_sum($r) === 2, json_encode($r));
    });
});

/** Data untuk uji rollback NYATA (tanpa transaksi luar) - dibersihkan manual di database uji. */
function siapkanAlurNyata(PDO $pdo, LaporanRepository $repoLap, array $laporanValid): array
{
    $h = password_hash('x', PASSWORD_DEFAULT);
    $pdo->prepare("INSERT INTO users (nama, email, password_hash, role) VALUES ('Admin RB', 'admin.rb@uji.invalid', ?, 'admin'), ('Teknisi RB', 'tek.rb@uji.invalid', ?, 'teknisi')")->execute([$h, $h]);
    $admin = (int) $pdo->query("SELECT id FROM users WHERE email = 'admin.rb@uji.invalid'")->fetchColumn();
    $tek = (int) $pdo->query("SELECT id FROM users WHERE email = 'tek.rb@uji.invalid'")->fetchColumn();
    $alur = new AlurLaporan($pdo, new DaftarEmailInternal(['admin.rb@uji.invalid', 'tek.rb@uji.invalid']));
    $l = $repoLap->buat(['nama_pelapor' => 'UJI ROLLBACK ALUR'] + LaporanValidator::untukBuat($laporanValid))['id'];
    $alur->verifikasi($l, $admin, 'Diverifikasi', null, null);
    return ['admin' => $admin, 'tek' => $tek, 'l' => $l, 'alur' => $alur];
}
function bersihkanAlurNyata(PDO $pdo, array $x): void
{
    $pdo->exec("DELETE FROM riwayat_status_laporan WHERE laporan_id = {$x['l']}");
    $pdo->exec("DELETE FROM penugasan_teknisi WHERE laporan_id = {$x['l']}");
    $pdo->exec("DELETE FROM laporan_kerusakan WHERE id = {$x['l']}");
    $pdo->exec("DELETE FROM users WHERE email IN ('admin.rb@uji.invalid', 'tek.rb@uji.invalid')");
}

// =====================================================================
// F. Data uji tidak tersisa
// =====================================================================
uji('F01 Database uji kembali ke kondisi seed', function () use ($pdo) {
    $n = $pdo->query("SELECT (SELECT COUNT(*) FROM alat), (SELECT COUNT(*) FROM laporan_kerusakan),
        (SELECT COUNT(*) FROM riwayat_status_laporan), (SELECT COUNT(*) FROM users),
        (SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema = DATABASE() AND trigger_name = 'trg_uji_gagal_riwayat')")->fetch(PDO::FETCH_NUM);
    pastikan(array_map('intval', $n) === [10, 0, 0, 0, 0], json_encode($n));
});
uji('F02 Sequence kembali ke nilai awal (semua uji di-rollback)', function () use ($repoAlat, $seqAwal) {
    pastikan($repoAlat->nomorTerakhir() === $seqAwal, 'seq=' . $repoAlat->nomorTerakhir() . " awal={$seqAwal}");
});

// ---------------------------------------------------------------------
$lulus = count(array_filter($hasil, fn ($h) => $h[1] === 'LULUS'));
foreach ($hasil as [$nama, $status, $detail]) {
    printf("%-5s %-70s %s\n", $status, $nama, $detail);
}
printf("\nRINGKASAN: %d LULUS / %d GAGAL / %d total (database: %s)\n", $lulus, count($hasil) - $lulus, count($hasil), $namaDb);
exit($lulus === count($hasil) ? 0 : 1);
