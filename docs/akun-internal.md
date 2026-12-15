# Pembuatan Akun Internal SIPERKA (Admin / Teknisi)

SIPERKA **tidak menyediakan endpoint registrasi publik**. Endpoint lama `api/register_seed.php` sudah dihapus pada Tahap 3.1, karena endpoint itu menerima `role` dari request sehingga siapa pun bisa membuat akun admin.

Akun admin dan teknisi dibuat oleh pengelola server melalui salah satu cara terkontrol berikut.

## Status Aktivasi Akun Produksi

> **MENUNGGU DATA PEMILIK PROJECT.** Daftar alamat email resmi UBT untuk petugas belum diserahkan kepada pengembang. Pengembang tidak mengisi, menebak, atau mengubah allowlist dan tidak membuat akun di database asli.

Kondisi yang diperiksa pada 2026-11-17 (Tahap 9). Alamat email sengaja tidak dicantumkan di dokumen ini:

| Item | Kondisi | Tindak lanjut pemilik project |
|---|---|---|
| `INTERNAL_EMAIL_ALLOWLIST` (`.env` lokal, tidak masuk Git) | Terisi 2 alamat valid ber-domain `borneo.ac.id`, diisi oleh pemilik project | Konfirmasi bahwa keduanya alamat resmi yang final |
| Akun admin | 1 akun aktif, email tercantum di allowlist | – |
| Akun teknisi | 1 akun aktif (dibuat 2026-11-17), email tercantum di allowlist, **belum memiliki tag keahlian** | Atur keahlian dengan `bin/atur_keahlian.php` |
| Petugas lain | Belum ada | Serahkan daftar email resmi, lalu ikuti checklist di bawah |
| `.env.example` (masuk Git) | `INTERNAL_EMAIL_ALLOWLIST=` kosong, tanpa email contoh | – |

### Checklist aktivasi setelah daftar email UBT diterima

1. Backup database: `mysqldump -uroot --single-transaction --routines --triggers pemweb_obe > database/backups/pemweb_obe_<tanggal>.sql` (folder ini tidak masuk Git).
2. Tambahkan alamat **lengkap** ke `.env`: `INTERNAL_EMAIL_ALLOWLIST=alamat1@borneo.ac.id,alamat2@borneo.ac.id`. Jangan meng-commit `.env`.
3. Buat akun per petugas: `php bin/buat_akun.php --nama="..." --email=... --role=admin|teknisi --ya` (password minimal 12 karakter, diketik saat diminta).
4. Atur keahlian setiap teknisi: `php bin/atur_keahlian.php --email=... --keahlian="Jaringan,Kelistrikan" --ya`, lalu periksa dengan `--daftar`.
5. Uji login setiap akun di `login.html`: admin harus masuk ke `admin.html`, teknisi ke `teknisi.html`.
6. Akun yang tidak dipakai: ubah `status_akun = 'nonaktif'` dan hapus emailnya dari allowlist (data akun tidak dihapus).
7. Di server HTTPS: isi `SESSION_COOKIE_SECURE=1` dan `RATE_LIMIT_SECRET` (≥ 32 karakter acak) di `.env`.
8. Verifikasi akhir (hanya membaca): `bash tests/uji_akses_file.sh <URL>` dan `mysql -uroot -t pemweb_obe < database/tests/cek_konsistensi.sql`.

## Langkah 0 — Daftarkan email di allowlist

Hanya email yang tercantum di `INTERNAL_EMAIL_ALLOWLIST` (file `.env`) yang boleh memiliki dan memakai akun internal. Tulis **alamat lengkap**, dipisah koma:

```dotenv
INTERNAL_EMAIL_ALLOWLIST=alamat1@domain,alamat2@domain
```

- Tidak ada wildcard atau pola domain; setiap petugas didaftarkan satu per satu.
- Huruf besar/kecil dan spasi di tepi diabaikan (dinormalisasi menjadi huruf kecil).
- **Kosong berarti tidak ada yang bisa login.** Ini kondisi bawaan sampai daftar email diisi.
- Menghapus email dari daftar langsung mencabut akses: session yang sedang aktif ditolak pada request berikutnya, dan login berikutnya gagal. Data akun di database tidak dihapus.
- Setelah mengubah `.env`, tidak perlu restart: nilai dibaca pada setiap request.

## Cara 1 — CLI (disarankan)

```bash
php bin/buat_akun.php --nama="Nama Lengkap" --email=nama@domain --role=admin --nomor-induk=198001012005011001 --ya
```

| Opsi | Keterangan |
|---|---|
| `--nama` | wajib, 3–100 karakter |
| `--email` | wajib, format email valid, unik, **harus ada di `INTERNAL_EMAIL_ALLOWLIST`**. Disimpan dalam huruf kecil |
| `--role` | wajib, `admin` atau `teknisi` |
| `--nomor-induk` | opsional, NIP/NIK (angka) |
| `--ya` | wajib untuk benar-benar menulis. Tanpa opsi ini, skrip hanya menampilkan database tujuan dan data akun |

**Password tidak diberikan sebagai argumen**, supaya tidak tersimpan di riwayat shell. Ada dua cara mengisinya:
- diketik saat diminta (minimal 12 karakter, diulang dua kali); di Windows ketikan password terlihat di layar;
- atau lewat variabel environment `SIPERKA_PASSWORD` untuk otomasi. Hapus variabel itu setelah dipakai.

Perilaku skrip:
- **Database tujuan** mengikuti `DB_NAME` di `.env` dan selalu ditampilkan sebelum menulis.
- **Akses web ditutup.** Skrip hanya berjalan di CLI (`PHP_SAPI === 'cli'`), dan folder `bin/` diblokir `.htaccess` (403).
- **Penyimpanan password.** Yang disimpan hanya hasil `password_hash()` (bcrypt), lewat `UserRepository::buat()` dengan prepared statement.
- **Email ganda ditolak**, begitu juga role selain `admin` atau `teknisi` dan email di luar allowlist.

## Cara 2 — SQL terkontrol (cadangan)

Pakai cara ini hanya bila CLI tidak bisa digunakan. Langkahnya:

1. Buat hash password di terminal lokal. Jangan menempelkan password asli ke file SQL atau chat.

   ```bash
   php -r 'echo password_hash(trim(fgets(STDIN)), PASSWORD_DEFAULT), PHP_EOL;'
   ```

2. Pastikan email sudah ada di `INTERNAL_EMAIL_ALLOWLIST`, lalu jalankan SQL dengan hash tersebut (email ditulis huruf kecil):

   ```sql
   INSERT INTO users (nama, nomor_induk, email, password_hash, role, status_akun)
   VALUES ('Nama Lengkap', NULL, 'nama@domain', '<hasil password_hash>', 'admin', 'aktif');
   ```

## Menonaktifkan akun

Akun yang sudah tidak dipakai **tidak dihapus**, karena riwayat laporan dan penugasan tetap merujuk ke akun tersebut. Cukup nonaktifkan:

```sql
UPDATE users SET status_akun = 'nonaktif' WHERE email = 'nama@domain';
```

Setiap request terautentikasi membaca ulang status akun, sehingga session akun yang dinonaktifkan langsung ditolak (401) dan dihapus. Mengaktifkan kembali akun tidak menghidupkan session lama; pengguna harus login ulang.

## Mengubah role atau password

- **Role** (`admin` ↔ `teknisi`) diubah lewat SQL: `UPDATE users SET role = 'teknisi' WHERE email = 'nama@domain';`. Berlaku pada request berikutnya tanpa perlu logout.
- **Password**: buat hash baru seperti Cara 2 langkah 1, lalu `UPDATE users SET password_hash = '<hash baru>' WHERE email = 'nama@domain';`. Semua session lama akun itu otomatis tidak berlaku (session menyimpan sidik hash password).

## Keahlian teknisi (untuk penugasan)

Tag keahlian ditampilkan di dashboard admin saat memilih teknisi, dan teknisi yang keahliannya cocok dengan kategori laporan ditandai "Sesuai kategori". Ini hanya saran; admin tetap memilih sendiri. Keahlian diatur lewat CLI:

```bash
php bin/atur_keahlian.php --daftar
php bin/atur_keahlian.php --email=teknisi@domain --keahlian="Jaringan,Kelistrikan" --ya
```

- Nama keahlian harus ada di master `keahlian` (Kelistrikan, Jaringan, AC, Komputer, Plumbing).
- `--keahlian` **mengganti** seluruh keahlian teknisi tersebut; isi `""` untuk mengosongkan.
- Hanya akun ber-role teknisi. Database tujuan selalu ditampilkan, dan perubahan baru disimpan bila diberi `--ya`.

Padanan kategori laporan → keahlian (`src/Layanan/KecocokanKeahlian.php`): kelistrikan → Kelistrikan; jaringan → Jaringan; elektronik → Komputer, AC; sanitasi → Plumbing; furnitur → (tidak ada).

Urutan menyiapkan teknisi baru: (1) tambahkan email ke `INTERNAL_EMAIL_ALLOWLIST`, (2) `php bin/buat_akun.php ... --role=teknisi --ya`, (3) `php bin/atur_keahlian.php ... --ya`.

## Login

Petugas login di halaman `login.html` (tautan "Login Petugas" di footer beranda dan katalog), lalu membuka dashboard sesuai role: `admin.html` atau `teknisi.html`. Ketentuan login, session, dan batas percobaan ada di `docs/api.md` bagian **Autentikasi & Otorisasi**.
