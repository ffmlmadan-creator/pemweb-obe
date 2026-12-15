# SIPERKA - Sistem Pelaporan Kerusakan Fasilitas Kampus
Proyek Praktikum Pemrograman Web (OBE 2026)  
Program Studi Sarjana Teknik Komputer, Universitas Borneo Tarakan

## Deskripsi Singkat
SIPERKA adalah sistem pelaporan fasilitas kampus berbasis web yang dirancang menggunakan standar semantik HTML5 dan aksesibilitas dasar (WCAG 2.1).

Mahasiswa, dosen, dan staf melaporkan kerusakan fasilitas (listrik, elektronik, furnitur, sanitasi, jaringan) **tanpa perlu akun**. Admin Sarpras memverifikasi laporan dan menugaskan teknisi; teknisi mengerjakan tugasnya dan mencatat hasil perbaikan. Setiap perubahan status tercatat sebagai riwayat.

## Tujuan Aplikasi
- Menyediakan satu kanal resmi pelaporan kerusakan fasilitas kampus yang cepat dan terdata.
- Membantu Sarpras memilah laporan (terima/tolak), menetapkan teknisi yang sesuai keahliannya, dan memantau progres.
- Memberi teknisi daftar pekerjaan pribadi yang jelas, lengkap dengan lokasi, urgensi, dan bukti foto/video.
- Menjaga data pribadi pelapor: hanya admin yang dapat melihatnya.

## Fitur
| Peran | Fitur |
| :--- | :--- |
| **Publik** (tanpa login) | Formulir laporan + unggah bukti foto/video (maks. 10 MB), tanda terima bernomor, katalog inventaris (cari, filter kondisi/kategori, detail), mode gelap |
| **Admin Sarpras** | Dashboard ringkasan, cari & filter laporan (status, kategori, urgensi, tanggal), detail + identitas pelapor + bukti, verifikasi/tolak, tugaskan & ganti teknisi (dengan tag keahlian), riwayat status & penugasan, CRUD inventaris |
| **Teknisi** | Dashboard tugas pribadi, notifikasi tugas baru, detail kerusakan + bukti, Mulai Kerjakan, catatan pengerjaan, Tandai Selesai, riwayat tugas |

## Teknologi
| Lapisan | Teknologi |
| :--- | :--- |
| Frontend | HTML5 semantik, CSS3 (custom properties, tanpa framework), JavaScript ES Modules (vanilla, Fetch API), font Poppins (Google Fonts) |
| Backend | PHP 8.4 (diuji dengan 8.4.25; memakai fitur PHP 8.1+), REST API JSON, PDO prepared statement, pola Repository, autoload PSR-4 Composer (`Siperka\` → `src/`) |
| Database | MySQL 5.7 (diuji dengan 5.7.33), InnoDB, `utf8mb4_unicode_ci`, trigger integritas peran |
| Library | `vlucas/phpdotenv` ^5.7 (konfigurasi `.env`) |
| Server lokal | Laragon 5: Apache 2.4 (`mod_rewrite`, `mod_headers`, `.htaccess` aktif) + MySQL |
| Pengujian | Bash (Git Bash) + curl, PHP CLI, SQL; uji browser dengan Puppeteer (di luar repositori) |

## Persyaratan Instalasi
- Laragon 5 (atau Apache 2.4 + PHP 8.4 + MySQL 5.7 setara) dengan ekstensi PHP `pdo_mysql`, `fileinfo`, `mbstring`.
- Composer.
- Git Bash (untuk menjalankan skrip uji `.sh`).

## Cara Menjalankan Menggunakan Laragon 5
1. Jalankan aplikasi Laragon dan klik **Start All** (Apache + MySQL).
2. Pastikan proyek berada di direktori `C:\laragon\www\pemweb-obe` (atau `D:\laragon\www\pemweb-obe`).
3. **Instalasi Composer** (sekali; folder `vendor/` tidak disimpan di Git):
   ```bash
   composer install
   ```
4. **Konfigurasi `.env`** (salin dari contoh, lalu sesuaikan):
   ```bash
   cp .env.example .env
   ```
5. **Import database** (instalasi baru):
   ```bash
   mysql -uroot < database/schema.sql            # membuat database pemweb_obe beserta tabel & trigger
   mysql -uroot pemweb_obe < database/seed.sql   # 5 master keahlian + 10 item inventaris
   ```
   Database lama diperbarui dengan file di `database/migrations/` sesuai **nomor** urut 001 → 004 (lihat `database/ERD.md`, bagian *Migration & Urutan Penerapan*).
6. **Buat akun petugas** (lihat bagian berikutnya), lalu buka `http://localhost/pemweb-obe/` atau `http://pemweb-obe.test/`.

Server yang dipakai adalah **Apache dari Laragon**. Server bawaan `php -S` hanya dipakai skrip pengujian, karena tidak membaca aturan keamanan `.htaccess`.

### Konfigurasi `.env`
| Variabel | Fungsi | Bawaan |
| :--- | :--- | :--- |
| `DB_HOST`, `DB_NAME`, `DB_USER`, `DB_PASS` | Koneksi MySQL | `127.0.0.1`, `pemweb_obe`, `root`, kosong |
| `INTERNAL_EMAIL_ALLOWLIST` | Email lengkap petugas yang boleh login, dipisah koma. **Kosong = tidak ada yang bisa login** | kosong |
| `RATE_LIMIT_LAPORAN_SUMBER` / `_PELAPOR` | Batas kirim laporan (`maks/detik`) per jaringan / per pelapor | `60/600` / `5/600` |
| `RATE_LIMIT_LOGIN_SUMBER` / `_AKUN` | Batas percobaan login per jaringan / per jaringan+email | `30/900` / `5/900` |
| `RATE_LIMIT_SECRET` | Rahasia HMAC rate limit (≥ 32 karakter); kosong = dibuat otomatis di `storage/` | kosong |
| `TRUSTED_PROXIES` | IP reverse proxy tepercaya (untuk `X-Forwarded-For`/`-Proto`) | kosong |
| `SESSION_IDLE_MENIT` / `SESSION_MAKS_JAM` | Batas menganggur / umur maksimum session | `30` / `8` |
| `SESSION_COOKIE_SECURE` | `1` = paksa cookie `Secure` (produksi HTTPS) | kosong |
| `APP_ENV`, `APP_NAME` | Label lingkungan & nama layanan (`APP_NAME` tampil di `GET /api/`) | `local`, `SIPERKA UBT REST API` |

`.env` berisi kredensial: jangan di-commit (sudah di `.gitignore`) dan diblokir dari akses web.

## Akun Internal (Admin & Teknisi)
Tidak ada registrasi publik. Akun dibuat lewat CLI dan emailnya harus ada di `INTERNAL_EMAIL_ALLOWLIST`:
```bash
php bin/buat_akun.php --nama="Nama" --email=alamat@domain --role=admin --ya       # password diketik saat diminta (min. 12)
php bin/buat_akun.php --nama="Nama" --email=alamat@domain --role=teknisi --ya
php bin/atur_keahlian.php --email=teknisi@domain --keahlian="Jaringan,Kelistrikan" --ya
```
Panduan lengkap dan **status aktivasi akun produksi** (masih menunggu daftar email resmi UBT dari pemilik project): [`docs/akun-internal.md`](docs/akun-internal.md).

## Panduan Penggunaan
**Pelapor**
1. Buka beranda → **Buat Laporan Kerusakan** (atau menu *Formulir Lapor*).
2. Isi identitas, kategori, urgensi, lokasi, tanggal ditemukan, dan uraian; lampirkan foto/video bila ada.
3. Klik **Kirim Laporan Kerusakan**. Simpan nomor laporan pada tanda terima. Laporan berstatus *Menunggu Verifikasi*.

**Admin Sarpras**
1. Buka **Login Petugas** (tautan di footer) → masuk → **Buka Dashboard Admin**.
2. Cari/saring laporan, klik **Detail** untuk melihat identitas pelapor, bukti, dan riwayat.
3. **Simpan Keputusan**: setujui, atau tolak dengan alasan (min. 10 karakter).
4. Untuk laporan yang disetujui, pilih teknisi (tag keahlian yang cocok ditandai *Sesuai kategori*), isi catatan bila perlu, lalu **Tugaskan Teknisi**. **Ganti Teknisi** tersedia selama pekerjaan belum selesai; riwayat penugasan lama tetap tersimpan.
5. Pantau progres (status pekerjaan, catatan teknisi, waktu mulai/selesai) di detail laporan. Inventaris dikelola di **Katalog Fasilitas** (tombol Tambah/Edit/Hapus muncul untuk admin).

**Teknisi**
1. Login → **Buka Dashboard Teknisi**. Tugas baru tampil sebagai notifikasi.
2. Buka **Detail**, periksa lokasi, uraian, bukti, dan catatan admin → **Mulai Kerjakan**.
3. Isi dan perbarui **Catatan Pengerjaan** → **Tandai Selesai** setelah perbaikan tuntas.

## Struktur Folder
| Lokasi | Isi |
| :--- | :--- |
| `index.html`, `inventaris.html`, `login.html`, `admin.html`, `teknisi.html`, `styles.css`, `favicon.png` | Halaman, gaya tampilan, ikon |
| `js/` | Modul JavaScript per halaman dan klien API (`auth-api`, `inventaris-api`, `laporan-api`, `dashboard-api`) |
| `api/` | Endpoint REST (JSON); `helpers.php` berisi bootstrap, session, dan otorisasi |
| `src/` | Kelas PHP (namespace `Siperka\`): `Auth`, `Layanan` (alur status), `Repositories`, `Support`, `Validation`, `Exceptions` |
| `config/` | Koneksi database (membaca `.env`) |
| `bin/` | CLI pembuatan akun & keahlian teknisi |
| `database/` | `schema.sql`, `seed.sql`, `migrations/` (001–004), `tests/`, ERD, Data Dictionary, `backups/` (tidak masuk Git) |
| `storage/` | File bukti unggahan & kunci rate limit (diblokir dari web, tidak masuk Git) |
| `tests/` | Skrip pengujian unit, HTTP, keamanan, dan akses file |
| `docs/` | Dokumentasi API, akun internal, dan test matrix |

Folder `config/`, `src/`, `bin/`, `database/`, `storage/`, `tests/`, `vendor/`, `postman/`, serta dotfile seperti `.env` dan `.git/` diblokir dari akses web lewat `.htaccess`.

## Pengujian
Pengujian yang menulis data hanya berjalan terhadap **database uji** (nama mengandung `test`), tidak pernah terhadap `pemweb_obe`. Langkah lengkap ada di [`docs/api.md`](docs/api.md#pengujian); rekap hasil terakhir di [`docs/TEST_MATRIX.md`](docs/TEST_MATRIX.md).
```bash
TEST_DB_NAME=siperka_api_test php tests/run_tests.php
TEST_DB_NAME=siperka_api_test bash tests/uji_dashboard.sh
bash tests/uji_akses_file.sh http://localhost/pemweb-obe          # hanya membaca
mysql -uroot -t pemweb_obe < database/tests/cek_konsistensi.sql    # hanya membaca
```

## Deployment & Fallback Demo Lokal
- **URL Staging/Production:** `http://siperka-ubt.infinityfreeapp.com/` (InfinityFree — Apache + PHP + MySQL `if0_43699211_siperka`, `APP_ENV=production`).
- **Fallback Demo Lokal (Laragon 5 + PHP 8.4):** jika internet atau server eksternal tidak tersedia saat presentasi, jalankan **Start All** pada Laragon 5, pastikan `.env` mengarah ke MySQL lokal (`DB_NAME=pemweb_obe`), lalu buka `http://localhost/pemweb-obe/`. Dump database bersih siap impor tersedia pada `database/backups/siperka_prod.sql` (atau instalasi ulang melalui `database/schema.sql` dan `database/seed.sql`).

## Ringkasan Dokumentasi API
Dokumentasi lengkap berada di [`docs/api.md`](docs/api.md). Berikut ringkasan endpoint aktual:

| Method | Endpoint | Tujuan | Auth / Role | Request | Response | Status Code |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/health.php` | Cek status layanan API | Publik | – | `{"status":"ok"}` | `200`, `405` |
| `POST` | `/api/login.php` | Login petugas & terbitkan sesi + CSRF | Publik (allowlist) | JSON `{email, password}` | `{data: {id, nama, email, role}, csrf_token}` + cookie `SIPERKA_SESI` | `200`, `400`, `401`, `429` |
| `POST` | `/api/logout.php` | Mengakhiri sesi aktif | Login | Header `X-CSRF-Token` (browser) | `{"message":"Logout berhasil."}` | `200`, `401` |
| `GET` | `/api/me.php` | Cek profil sesi aktif | Login | Cookie sesi | `{data: {id, nama, email, role}, csrf_token}` | `200`, `401` |
| `GET` | `/api/alats.php` | Daftar/filter/detail inventaris | Publik | Query `?kategori=`, `?id=` | `{data: [...]}` | `200`, `404`, `422` |
| `POST` / `PATCH` / `DELETE` | `/api/alats.php` | Tambah, ubah, hapus inventaris | Admin | JSON field alat (`?id=` utk PATCH/DELETE) | `{message, data}` / kosong (DELETE) | `201`, `200`, `204`, `401`, `403`, `409`, `422` |
| `POST` | `/api/laporan.php` | Kirim laporan kerusakan + bukti | Publik | JSON / multipart + opsional `Idempotency-Key` | `{message, data: {id, status, created_at}}` | `201`, `409`, `422`, `429` |
| `GET` | `/api/laporan.php` | Daftar & detail laporan + pelapor | Admin | Query `?status=`, `?kategori=`, `?id=` | `{data, meta}` | `200`, `401`, `403`, `404` |
| `POST` | `/api/verifikasi.php?id=` | Setujui / tolak laporan | Admin | JSON `{keputusan, catatan_verifikasi}` | `{message, data: {id, status}}` | `200`, `401`, `403`, `409`, `422` |
| `POST` | `/api/penugasan.php?id=` | Tugaskan / ganti teknisi | Admin | JSON `{teknisi_id, catatan_penugasan}` | `{message, data}` | `201`, `401`, `403`, `409`, `422` |
| `GET` / `PATCH` | `/api/tugas.php` | Daftar & update progres tugas teknisi | Teknisi | JSON `{aksi, catatan_pengerjaan}` | `{data}` | `200`, `401`, `403`, `404`, `409`, `422` |
| `GET` | `/api/bukti.php?id=` | Unduh/tampil bukti foto/video | Admin / Teknisi terkait | Cookie sesi | Stream media + `nosniff` + CSP sandbox | `200`, `206`, `401`, `404` |

## Ringkasan Testing, Keamanan & Audit Kualitas (Modul 13–14)
- **Pengujian Fungsional & Integrasi:** 14 test case pada [`TEST_PLAN.md`](TEST_PLAN.md) (TC-01 s/d TC-14) seluruhnya berstatus **LULUS** (auth, RBAC, CRUD, validasi 422, idempotensi 201/409, verifikasi, empty state, API error 404/405/500, responsive 320px).
- **Audit Lighthouse (Mobile — Before → After):**
  - Performance: **`85` → `99`** (+14), FCP `2,6 s` → `1,6 s`, LCP `2,8 s` → `2,0 s`, CLS **`0,163` → `0`**.
  - Accessibility: **`100`**, Best Practices: **`100`**, SEO: **`100`**.
  - Perbaikan: `logo-ubt-104.webp` (`254 KiB` → `4,2 KiB`) diterapkan konsisten di seluruh 5 halaman HTML, Google Fonts *non-blocking* (`display=optional`), rasio hero `640×360` + `fetchpriority="high"`, dan `Cache-Control: public, max-age=604800` pada `.htaccess`.
- **Keamanan Production:** `ini_set('display_errors', '0')` terkunci pada `api/helpers.php`, `.env` tidak di-track Git dan diblokir akses web (`ERR_EMPTY_RESPONSE` di production), session `HttpOnly; SameSite=Strict`, CSRF token, PDO prepared statement, dan rate limiting.
- **CI (Opsional):** [`.github/workflows/php-ci.yml`](.github/workflows/php-ci.yml) menjalankan `php -l` (PHP 8.4) terhadap seluruh 39 berkas PHP (0 error).

## Dokumentasi
- [`TEST_PLAN.md`](TEST_PLAN.md): rencana uji berbasis risiko & hasil 14 test case (lokal & production).
- [`docs/api.md`](docs/api.md): ringkasan endpoint, request/response, status code, hak akses, autentikasi, dashboard, rate limiting, pengujian.
- [`docs/akun-internal.md`](docs/akun-internal.md): allowlist email, pembuatan akun, keahlian teknisi, status aktivasi produksi.
- [`docs/TEST_MATRIX.md`](docs/TEST_MATRIX.md): matriks pengujian akhir (fitur, skenario sukses/gagal, hasil aktual).
- [`database/ERD.md`](database/ERD.md) dan [`database/DATA_DICTIONARY.md`](database/DATA_DICTIONARY.md): struktur database, migration, dan seed.
- [`AI_USAGE_LOG.md`](AI_USAGE_LOG.md): catatan transparan penggunaan AI dan verifikasinya.

## Kontributor, Pengungkapan AI & Lisensi
- **Kontributor:** Rizki Ramadhan — Program Studi Sarjana Teknik Komputer, Fakultas Teknik, Universitas Borneo Tarakan (Proyek Individu Semester 5, Pemrograman Web OBE 2026).
- **AI Usage Disclosure:** Asisten AI digunakan sebagai alat bantu analisis, perancangan, penulisan kode, pengujian, dan dokumentasi; seluruh keluaran diverifikasi langsung oleh mahasiswa melalui pengujian lokal dan production. Rincian lengkap dicatat pada [`AI_USAGE_LOG.md`](AI_USAGE_LOG.md).
- **Lisensi & Sumber Aset:** Proyek ini disusun untuk keperluan akademik (Universitas Borneo Tarakan). Aset eksternal: font **Poppins** (Google Fonts — SIL Open Font License), library **`vlucas/phpdotenv`** (BSD-3-Clause), serta logo & foto Kampus Universitas Borneo Tarakan untuk konteks layanan kampus.

## Catatan Git
- File berikut tidak masuk Git: `.env`, `vendor/`, `database/backups/`, `storage/bukti/`, `storage/.kunci_batas_laju`.
- Line ending diatur `.gitattributes`: repositori menyimpan LF, skrip `.sh` selalu LF; di Windows (`core.autocrlf=true`) working tree boleh CRLF.

## Checklist Aksesibilitas Dasar
| Parameter | Implementasi pada Kode | Status |
| :--- | :--- | :---: |
| `lang` | Menggunakan `<html lang="id">` untuk bahasa Indonesia | ✓ |
| Heading | Terstruktur runtut dari h1, h2, hingga h3 | ✓ |
| `alt` | Gambar informatif memiliki deskripsi jelas, ikon dekoratif alt="" | ✓ |
| Label Form | Setiap input terhubung dengan label via for dan id | ✓ |
| Teks Link | Deskriptif (misal: "Alur Layanan", "Pusat Bantuan") | ✓ |
| Keyboard | Dapat dinavigasi via tombol Tab dan memiliki skip link | ✓ |
| Pesan dinamis | Status & error memakai `role="status"` / `aria-live`, kolom terhubung ke pesan error via `aria-describedby` | ✓ |
| Fokus | `:focus-visible` dengan outline emas pada tautan, tombol, input, dan dialog | ✓ |
