# Test Matrix SIPERKA UBT (Tahap 9)

Pengujian akhir dijalankan pada **2026-11-17** setelah seluruh perbaikan Tahap 9.

| Lingkungan | Versi |
|---|---|
| PHP / MySQL / Apache | 8.4.25 / 5.7.33 / 2.4.47 (Laragon, Windows 11) |
| Browser otomatis | Google Chrome headless melalui Puppeteer 23.11.1 |
| Database uji | `siperka_api_test` (+ database sementara untuk instalasi baru & jalur migration, dihapus setelah uji) |
| Database asli | `pemweb_obe`: hanya **dibaca** oleh pengujian (lihat catatan insiden di bawah) |

## Ringkasan per suite

| Suite | Lokasi | Cakupan | Hasil |
|---|---|---|---|
| Unit & repository | `tests/run_tests.php` | Validator, repository, transaksi/rollback, otorisasi, allowlist, alur status, idempotensi, rate limit, zona waktu | **70 / 70** |
| Struktur & relasi DB | `database/tests/test_database.sql` | 11 FK, 6 trigger, enum, UNIQUE, alur data (di-ROLLBACK) | **83 / 83** |
| HTTP end-to-end | `tests/http_test.sh` | Katalog, CRUD admin, laporan publik, upload, pembacaan terbatas | **91 / 91** |
| Login & otorisasi | `tests/uji_auth.sh` | Login, allowlist, session fixation, logout, idle, CSRF, rate limit login, perubahan role | **54 / 54** |
| Idempotensi & rate limit | `tests/uji_idempotensi.sh` | Replay key, race, 409, 429, proxy tepercaya | **24 / 24** |
| Request bersamaan | `tests/uji_paralel.sh` | Kode inventaris unik pada 8 proses paralel | **9 / 9** |
| Dashboard & penugasan | `tests/uji_dashboard.sh` | Verifikasi, penugasan, ganti teknisi, tugas teknisi, IDOR, bukti, race 2 server | **48 / 48** |
| Keamanan aplikasi | `tests/uji_keamanan.sh` | SQL injection, XSS, upload berbahaya, path traversal, kebocoran informasi, session | **21 / 21** |
| Akses file & header (Apache) | `tests/uji_akses_file.sh` | File/folder sensitif, kode sumber PHP, listing, header keamanan | **71 / 72** per host (lihat B-01) |
| Konsistensi data | `database/tests/cek_konsistensi.sql` | 16 aturan laporan–penugasan–riwayat–kode | **16 / 16** (DB uji berisi data E2E, instalasi baru, DB hasil migration) |
| Browser end-to-end | Puppeteer (di luar repositori) | Alur pelapor → admin → teknisi → admin melalui browser, API, dan DB | **31 / 31** |
| Browser UI/UX | Puppeteer (di luar repositori) | 90 kombinasi (3 peran × 5 halaman × 375/768/1366 px × terang/gelap), navigasi, state | **15 / 15** |
| Browser regresi | Puppeteer (di luar repositori) | Katalog 45, CRUD admin 24, formulir 45, formulir 5.1 18, login 25, dashboard 38 | **195 / 195** |

Skrip uji browser dijalankan dari lingkungan kerja asisten AI dan tidak disertakan di repositori (membutuhkan Node.js + Puppeteer).

## Matriks fitur

| No | Fitur | Skenario sukses | Skenario gagal / serangan | Hasil aktual | Status |
|:---:|---|---|---|---|:---:|
| 1 | Halaman publik & katalog | Beranda, katalog, login, dashboard tampil di 375/768/1366 px, terang & gelap | Halaman dashboard dibuka tanpa login | 90 kombinasi tanpa overflow, error JS, request gagal, gambar rusak; dashboard menampilkan "Silakan login" | LULUS |
| 2 | Cari, filter, detail inventaris | Cari kode/nama, filter kondisi & kategori, dialog detail | Filter kategori berisi SQL | Hasil sesuai; payload SQL → 422 | LULUS |
| 3 | CRUD inventaris (admin) | Tambah (kode otomatis), edit, hapus | Tanpa login 401, teknisi 403, alat dipakai laporan 409, data tidak valid 422 | Sesuai; kode `INV-xxx` tidak pernah dipakai ulang (sequence) | LULUS |
| 4 | Formulir laporan & validasi | Kirim lewat browser → nomor + tanda terima, status Menunggu Verifikasi, riwayat awal | Kolom kosong/format salah, tanggal masa depan (WITA) | 201 + data tersimpan sesuai isian; validasi tampil per kolom | LULUS |
| 5 | Upload foto/video | Foto 1200 px tersimpan dengan nama acak, isi identik; video diputar via Range (206) | PHP berkedok .jpg, SVG ber-script, HTML berkedok .png, GIF, > 10 MB, dua file | Semua upload berbahaya 422 tanpa file tersisa; polyglot PNG disimpan .png & disajikan dengan `nosniff` + CSP sandbox | LULUS |
| 6 | Idempotency & rate limiting | Kirim ulang key sama → nomor sama, tidak tercatat dua kali | Key sama isi beda 409; melebihi batas 429 + Retry-After; `X-Forwarded-For` palsu | Sesuai (24/24, 54/54) | LULUS |
| 7 | Login & logout | Admin & teknisi login, panel sesi sesuai role, logout kembali ke login | Password salah, email di luar allowlist, akun nonaktif, payload SQL di email | 401 dengan pesan identik; session lama setelah logout → 401 | LULUS |
| 8 | Session | Cookie `HttpOnly` + `SameSite=Strict`, ID baru tiap login | ID buatan penyerang, session palsu, idle melewati batas, password diganti | Semua ditolak 401 | LULUS |
| 9 | Pembatasan role | Admin: fungsi admin; teknisi: tugas miliknya | Teknisi → endpoint admin 403; admin → `tugas.php` 403; manipulasi role dari klien | Sesuai | LULUS |
| 10 | Dashboard admin | Ringkasan 8 angka, daftar, cari/filter, detail + identitas pelapor + bukti | API 500 / jaringan putus | Pesan ramah, halaman tetap berjalan | LULUS |
| 11 | Verifikasi laporan | Setujui (verifikator, waktu, catatan tersimpan) | Tolak tanpa alasan ≥ 10 karakter 422; verifikasi ulang 409 | Sesuai | LULUS |
| 12 | Penugasan teknisi | Tag keahlian tampil, teknisi sesuai kategori ditandai, admin memilih sendiri | Laporan ditolak/belum diverifikasi 409; admin sebagai teknisi 422 | Sesuai; tidak ada pemilihan otomatis | LULUS |
| 13 | Ganti teknisi & konsistensi | Penugasan lama `Dibatalkan`, baru aktif, riwayat utuh | Dua admin menugaskan/mengganti bersamaan; INSERT aktif kedua via SQL | Tepat 1×201 + 1×409 (5 kali); SQL → error 1062 | LULUS |
| 14 | Dashboard teknisi | Notifikasi (nomor, ringkasan, lokasi, waktu), daftar tugas pribadi, detail + bukti | Tugas teknisi lain / ID fiktif | 404 tanpa membocorkan data; identitas pelapor tidak tampil ke teknisi | LULUS |
| 15 | Status & catatan pengerjaan | Mulai → Dalam Perbaikan; catatan diisi & diperbarui; Selesai | Selesai sebelum mulai 409; tanpa catatan 422; ubah setelah selesai 409; klik ganda | Klik ganda bersamaan: 1×200 + 1×409, satu riwayat | LULUS |
| 16 | Riwayat status | Rantai lengkap & berurutan beserta pelaku dan penugasan | – | Laporan selesai: 5 entri; laporan ditolak: 2 entri; `cek_konsistensi` 16/16 | LULUS |
| 17 | Bukti berotorisasi | Admin & teknisi yang ditugaskan dapat membuka | Publik 401, teknisi lain/lama 404, session palsu 401, `../../.env` 400, path DB dimanipulasi 404 | Sesuai; folder `storage/` 403 lewat web | LULUS |
| 18 | SQL injection | – | Payload di login, `kategori`, `id`, `q`, `status` | 401/400/422/0 hasil; tabel utuh; tidak ada hash bocor | LULUS |
| 19 | XSS | Teks berisi HTML tersimpan apa adanya | `<script>`, `<img onerror>`, `<svg onload>` di laporan | Dikirim sebagai JSON + `nosniff`; ditampilkan sebagai teks (`textContent`), tanpa eksekusi | LULUS |
| 20 | Kebocoran informasi | – | Database mati, JSON rusak, method salah | 500 dengan pesan umum + `ref`; tanpa SQLSTATE/path; tanpa `X-Powered-By`; Console tanpa data pribadi | LULUS |
| 21 | File & folder sensitif | Halaman & aset publik 200 | `.env`, `.git/`, `vendor/`, `config/`, `database/` (termasuk backup), `src/`, `tests/`, `bin/`, `storage/`, `postman/`, `composer.*` | Semua 403/404; kode PHP tidak pernah terkirim; listing mati | LULUS |
| 22 | Header keamanan | `X-Frame-Options`, `nosniff`, `Referrer-Policy` pada halaman, aset, dan API | – | Ketiganya ada (tanpa duplikat); respons 403 membawa `X-Frame-Options` & `Referrer-Policy` | LULUS |
| 23 | Struktur database | Instalasi baru (`schema.sql` + `seed.sql`) | Seed dijalankan dua kali | 83/83; seed ulang tetap 5 keahlian, 10 alat, tanpa duplikat | LULUS |
| 24 | Migration 001–004 | Dari salinan backup Tahap 1, urutan 001→002→003→004 dan 001→002→004→003 | – | Kedua urutan identik satu sama lain & dengan instalasi baru (selain urutan index lama `laporan_kerusakan`); + seed 83/83 | LULUS |
| 25 | Navigasi sesuai role | Login → dashboard sesuai role; katalog → kembali ke dashboard | Teknisi membuka `admin.html` | Ditolak + tombol ke dashboard teknisi | LULUS |
| 26 | Mode gelap & responsif | Tema tersimpan lintas halaman; 375/768/1366 px tanpa scroll horizontal halaman | `localStorage` diblokir | Halaman tetap berjalan, tema tetap berganti | LULUS |
| 27 | Instalasi asli (Apache + `pemweb_obe`) | Katalog publik `GET /api/alats.php` | – | **500** setelah insiden B-01 | **GAGAL** |

## Temuan terbuka

| Kode | Temuan | Dampak | Status |
|---|---|---|---|
| B-01 | **Insiden pengujian (2026-11-17 ±18.00 WITA):** saat menguji jalur migration, file backup Tahap 1 yang memuat `USE pemweb_obe` di-restore dan **menimpa tabel `users`, `alat`, `laporan_kerusakan` di database asli** dengan isi Tahap 1. | Katalog & login di instalasi asli error 500. Akun teknisi yang dibuat pemilik project pada 2026-11-17 16:56 tidak ada di backup mana pun. | Snapshot kondisi rusak sudah dibuat (`database/backups/pemweb_obe_insiden_tahap9_20261117_180225.sql`). Pemulihan dari backup Tahap 7 + migration 004 **menunggu persetujuan pemilik project** (lihat laporan Tahap 9). |
| B-02 | Tabel admin (9 kolom) pada lebar 768 px digulir di dalam wadahnya | Tidak ada overflow halaman; tombol Detail perlu digeser | Diterima (pola sama dengan katalog) |
