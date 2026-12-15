# Dokumentasi API SIPERKA UBT

Base URL lokal: `http://localhost/pemweb-obe/api/` (atau `http://pemweb-obe.test/api/`).

## Format Response

| Jenis | Bentuk |
|---|---|
| Sukses | `{"data": ..., "message"?: "..."}` |
| Sukses hapus | `204 No Content` tanpa body |
| Gagal | `{"error": "pesan umum", "details"?: {"field": "pesan"}, "ref"?: "kode-log"}` |

- `details` hanya muncul pada **422** (validasi), berisi pesan per field.
- `ref` hanya muncul pada **500**. Kode ini dicatat di `error_log` server bersama detail teknisnya; response browser tidak pernah memuat detail SQL, path, atau kredensial.
- Endpoint `/api/...` yang tidak ada menghasilkan **JSON 404** (via `api/.htaccess`).

| Status | Arti |
|---|---|
| 200 | Berhasil |
| 201 | Data berhasil dibuat |
| 204 | Penghapusan berhasil |
| 400 | Request tidak valid (Content-Type salah, JSON rusak, parameter `id` bukan bilangan bulat positif) |
| 401 | Belum login / sesi tidak valid atau kedaluwarsa / akun nonaktif / login gagal |
| 403 | Login, tetapi role tidak berwenang; atau request pengubah data dari situs lain (`Origin`) |
| 404 | Data atau endpoint tidak ditemukan |
| 405 | Method tidak didukung (header `Allow` berisi method yang tersedia) |
| 409 | Konflik data atau relasi (mis. alat masih dipakai laporan, `Idempotency-Key` dipakai untuk isi berbeda) |
| 422 | Validasi field gagal |
| 429 | Terlalu banyak request (rate limiting); header `Retry-After` berisi detik tunggu |
| 500 | Kesalahan internal (termasuk database tidak tersedia) |

Contoh error validasi (422) dan error internal (500):

```json
422 {"error":"Validasi data gagal","details":{"jumlah":"Jumlah harus berupa bilangan bulat.","lokasi":"Lokasi wajib diisi."}}
500 {"error":"Terjadi kesalahan pada server. Silakan coba lagi nanti.","ref":"9184f0fd"}
```

## Ringkasan Endpoint

| Method | URL | Akses | Parameter / Body | Sukses | Gagal |
|---|---|---|---|---|---|
| GET | `/api/health.php` | publik | – | 200 `{"status":"ok"}` | 405 |
| GET | `/api/` | publik | – | 200 `{"service": ...}` | 405 |
| POST | `/api/login.php` | publik | JSON `email`, `password` | 200 + cookie | 400, 401, 403, 429 |
| POST | `/api/logout.php` | siapa saja | – | 200 | 403 (Origin asing), 405 |
| GET | `/api/me.php` | admin, teknisi | – | 200 | 401 |
| GET | `/api/alats.php` | publik | `?kategori=`, `?id=` | 200 | 400, 404, 422 |
| POST | `/api/alats.php` | admin | JSON `nama`, `kategori`, `jumlah`, `kondisi`?, `lokasi` | 201 | 400, 401, 403, 409, 422 |
| PUT / PATCH | `/api/alats.php?id=` | admin | JSON (PUT: semua field, PATCH: sebagian) | 200 | 400, 401, 403, 404, 422 |
| DELETE | `/api/alats.php?id=` | admin | – | 204 | 400, 401, 403, 404, 409 |
| POST | `/api/laporan.php` | publik | multipart/form-data (lihat Body POST), header `Idempotency-Key`? | 201 | 400, 409, 422, 429, 500 |
| GET | `/api/laporan.php` | admin | `?status=&kategori=&urgensi=&dari=&sampai=&q=&limit=&offset=` | 200 | 401, 403, 422 |
| GET | `/api/laporan.php?id=` | admin | – | 200 | 400, 401, 403, 404 |
| GET | `/api/ringkasan.php` | admin | – | 200 | 401, 403 |
| POST | `/api/verifikasi.php?id=` | admin | JSON `keputusan`, `catatan_verifikasi`?, `alat_id`? | 200 | 400, 401, 403, 404, 409, 422 |
| GET | `/api/teknisi.php` | admin | `?kategori=` | 200 | 401, 403, 422 |
| POST | `/api/penugasan.php?laporan_id=` | admin | JSON `teknisi_id`, `catatan_penugasan`?, `ganti_penugasan_id`? | 201 | 400, 401, 403, 404, 409, 422 |
| GET | `/api/tugas.php` | teknisi | `?status=&q=` | 200 | 401, 403, 422 |
| GET | `/api/tugas.php?id=` | teknisi (pemilik) | – | 200 | 400, 401, 403, 404 |
| PATCH | `/api/tugas.php?id=` | teknisi (pemilik) | JSON `aksi` (`mulai`/`catatan`/`selesai`), `catatan_pengerjaan`? | 200 | 400, 401, 403, 404, 409, 422 |
| GET | `/api/bukti.php?laporan_id=` | admin; teknisi yang ditugaskan | – | 200 / 206 (file) | 400, 401, 404, 416 |

Method lain pada setiap URL → **405** dengan header `Allow`. Request pengubah data (POST/PUT/PATCH/DELETE) yang memakai session dan membawa `Origin` situs lain → **403**.

## Autentikasi & Otorisasi

Akun internal hanya dua role: `admin` (Admin Sarpras) dan `teknisi`. Pelapor **tidak** login. Tidak ada endpoint registrasi; akun dibuat lewat CLI (`docs/akun-internal.md`).

### Endpoint

| Method & URL | Akses | Hasil |
|---|---|---|
| `POST /api/login.php` | publik | Body JSON `{"email","password"}`. **200** `{data: {id, nama, email, role}}` + cookie session. **401** `Email atau password salah.` **400** body tidak valid / bukan JSON. **429** terlalu banyak percobaan |
| `POST /api/logout.php` | siapa saja | **200**. Session dihapus di server (`session_destroy`) dan cookie dikedaluwarsakan. Aman dipanggil tanpa session. GET → 405 |
| `GET /api/me.php` | admin, teknisi | **200** `{data: {id, nama, email, role, izin: {kelola_inventaris, lihat_laporan, verifikasi_laporan, tugaskan_teknisi, kerjakan_tugas}, dashboard}}`. **401** tanpa session sah |

`izin` dan `dashboard` (`admin.html` / `teknisi.html`) hanya untuk mengatur tampilan frontend. Setiap endpoint tetap memeriksa haknya sendiri di server.

Contoh:

```http
POST /api/login.php
Content-Type: application/json

{"email":"petugas@domain","password":"********"}
```

```json
200 {"message":"Login berhasil.","data":{"id":1,"nama":"Nama Petugas","email":"petugas@domain","role":"admin"}}
401 {"error":"Email atau password salah."}
429 {"error":"Terlalu banyak percobaan login. Silakan coba lagi dalam sekitar 12 menit."}
```

```json
GET /api/me.php -> 200
{"data":{"id":1,"nama":"Nama Petugas","email":"petugas@domain","role":"admin",
 "izin":{"kelola_inventaris":true,"lihat_laporan":true,"verifikasi_laporan":true,"tugaskan_teknisi":true,"kerjakan_tugas":false},
 "dashboard":"admin.html"}}
```

### Syarat login

Login berhasil hanya bila **semua** syarat terpenuhi:

1. Email (dinormalisasi: `trim` + huruf kecil) tercantum di `INTERNAL_EMAIL_ALLOWLIST`.
2. Akun ada dan `status_akun = 'aktif'`.
3. Role `admin` atau `teknisi`.
4. `password_verify()` cocok.

Semua kegagalan (akun tidak ada, di luar allowlist, nonaktif, password salah) menghasilkan **401 dengan body yang identik**, dan `password_verify()` tetap dijalankan terhadap hash pengganti bila akun tidak ada, sehingga keberadaan akun tidak bocor lewat pesan maupun waktu respons. Hash dimutakhirkan otomatis (`password_needs_rehash`) setelah login berhasil.

### Allowlist email (`INTERNAL_EMAIL_ALLOWLIST`)

- Berisi **alamat email lengkap** dipisah koma (spasi, titik koma, atau baris baru juga diterima). Tidak ada wildcard atau pola domain; entri berisi `*` atau format tidak valid diabaikan dan dicatat di `error_log`.
- **Kosong = tidak ada yang bisa login** (fail-closed).
- Diperiksa di tiga tempat dengan normalisasi yang sama: login, setiap request terautentikasi, dan CLI `bin/buat_akun.php`.

### Session

| Aspek | Nilai |
|---|---|
| Cookie | `SIPERKA_SESI`, `HttpOnly`, `SameSite=Strict`, path = folder aplikasi (mis. `/pemweb-obe/`), tanpa `Expires` (hilang saat browser ditutup) |
| `Secure` | Otomatis bila HTTPS, atau `X-Forwarded-Proto: https` dari proxy di `TRUSTED_PROXIES`. `SESSION_COOKIE_SECURE=1` memaksanya |
| ID session | `session.use_strict_mode=1` (ID buatan klien ditolak), `session_regenerate_id(true)` setiap login |
| Isi session | `user_id`, sidik kredensial (SHA-256 dari hash password, bukan hash itu sendiri), `login_pada`, `aktif_pada`. Role **tidak** disimpan |
| Batas menganggur | `SESSION_IDLE_MENIT` (bawaan 30, rentang 5–720) |
| Umur maksimum | `SESSION_MAKS_JAM` sejak login (bawaan 8, rentang 1–24) |

Pada setiap request terautentikasi, `wajibkanRole()` di `api/helpers.php`:

1. Menolak request pengubah data (selain GET/HEAD) yang `Origin`-nya bukan host ini, atau `Sec-Fetch-Site: cross-site` → **403**.
2. Tanpa cookie `SIPERKA_SESI` → **401**.
3. Session kosong, kedaluwarsa (menganggur / umur maksimum) → **401**, session dihapus.
4. Membaca ulang akun dari database. Akun hilang, nonaktif, email dikeluarkan dari allowlist, atau password diganti (sidik berbeda) → **401**, session dihapus.
5. Role tidak termasuk yang diizinkan → **403**.

Karena role dan status dibaca ulang setiap request, perubahan di database **langsung** berlaku pada session yang sedang aktif. Akun yang dinonaktifkan lalu diaktifkan lagi tetap harus login ulang.

### Hak akses

| Operasi | Publik | Teknisi | Admin |
|---|---|---|---|
| `GET /api/alats.php` | ✓ | ✓ | ✓ |
| `POST/PUT/PATCH/DELETE /api/alats.php` | 401 | 403 | ✓ |
| `POST /api/laporan.php` (kirim laporan) | ✓ | ✓ | ✓ |
| `GET /api/laporan.php` (data pelapor) | 401 | 403 | ✓ |
| `GET /api/me.php` | 401 | ✓ | ✓ |

Hak akses dashboard (verifikasi, penugasan, tugas teknisi, file bukti) ada di bagian **Dashboard Admin & Teknisi**.

### Pembatasan percobaan login

Memakai mekanisme yang sama dengan rate limiting laporan (tabel `batas_laju`, kunci HMAC, tanpa IP/email mentah):

| Kebijakan | Env | Bawaan | Dihitung |
|---|---|---|---|
| Per sumber jaringan | `RATE_LIMIT_LOGIN_SUMBER` | 30 per 15 menit | Semua percobaan login dari satu sumber |
| Per sumber + email | `RATE_LIMIT_LOGIN_AKUN` | 5 per 15 menit | Percobaan untuk satu email dari satu sumber; **direset setelah login berhasil** |

Melebihi batas → **429** + `Retry-After`, termasuk bila password yang dikirim benar. Batas dihitung sebelum verifikasi password, sehingga tidak bisa dihindari dengan request paralel. Karena dikunci per sumber + email, penyerang dari jaringan lain tidak dapat mengunci pemilik akun yang login dari jaringannya sendiri. `X-Forwarded-For` hanya dipercaya dari `TRUSTED_PROXIES`. Format dan cara menonaktifkan sama dengan rate limiting laporan.

Endpoint tulis yang menerima JSON mewajibkan `Content-Type: application/json`. Aturan ini, bersama `SameSite=Strict` dan pemeriksaan `Origin`, mencegah request lintas situs (CSRF).

### Keamanan HTTP & akses file

- `.htaccess` memblokir akses web ke dotfile/dotfolder (`.env`, `.git/`, `.htaccess`), `composer.*`, file `*.sql|log|bak|ini|sh|lock`, serta folder `vendor/`, `config/`, `database/`, `src/`, `storage/`, `tests/`, `bin/`, `postman/` (403), dan mematikan directory listing.
- Header pada semua respons: `X-Frame-Options: SAMEORIGIN` (anti-clickjacking), `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`. Header `X-Powered-By` (versi PHP) dihapus.
- Semua query memakai prepared statement; semua data dari pengguna ditampilkan frontend lewat `textContent`.
- Diuji oleh `tests/uji_akses_file.sh` (Apache, hanya membaca) dan `tests/uji_keamanan.sh` (database uji).

---

## Inventaris — `/api/alats.php`

| Method | URL | Akses | Keterangan | Sukses | Gagal |
|---|---|---|---|---|---|
| GET | `/api/alats.php` | Publik | Semua alat, terbaru dulu | 200 | 500 |
| GET | `/api/alats.php?kategori=Jaringan` | Publik | Filter kategori | 200 | 422 (kategori tidak valid) |
| GET | `/api/alats.php?id={id}` | Publik | Detail alat | 200 | 400, 404 |
| POST | `/api/alats.php` | **admin** | Tambah alat; `kode_inventaris` dibuat otomatis | 201 | 400, 401, 403, 409, 422 |
| PUT | `/api/alats.php?id={id}` | **admin** | Ganti **seluruh** field yang dapat diubah | 200 | 400, 401, 403, 404, 422 |
| PATCH | `/api/alats.php?id={id}` | **admin** | Ubah **sebagian** field | 200 | 400, 401, 403, 404, 422 |
| DELETE | `/api/alats.php?id={id}` | **admin** | Hapus alat | 204 | 400, 401, 403, 404, **409** |

### Field (JSON)

| Field | Aturan | POST | PUT | PATCH |
|---|---|---|---|---|
| `nama` | teks 1–120 karakter | wajib | wajib | opsional |
| `kategori` | `Elektronik`, `Komputer`, `Jaringan`, `Furnitur`, `Kelistrikan`, `Sanitasi` (huruf persis) | wajib | wajib | opsional |
| `jumlah` | bilangan bulat 0–4294967295 (`5` atau `"5"`; bukan `5.5`/`true`) | wajib | wajib | opsional |
| `kondisi` | `Baik`, `Perlu Cek`, `Rusak` | default `Baik` | wajib | opsional |
| `lokasi` | teks 1–150 karakter | wajib | wajib | opsional |

`id`, `kode_inventaris`, `created_at`, dan `updated_at` dikelola sistem; jika dikirim klien, field ini **diabaikan**. PATCH tanpa satu pun field yang dapat diubah menghasilkan 422.

### Kode inventaris

- Formatnya `INV-001`, `INV-002`, dan seterusnya (minimal 3 digit; setelah 999 berlanjut ke `INV-1000`).
- Nomor diambil dari sequence tabel **`urutan_kode`** (migration 002), **bukan** dari `id` dan bukan dari `MAX(kode)` tabel alat.
- **Kode yang sudah terbit tidak pernah dipakai ulang.** Menghapus alat tidak menurunkan sequence.
- Request bersamaan antre pada row lock sequence, sehingga tidak mungkin mendapat nomor yang sama. UNIQUE `uq_alat_kode_inventaris` menjadi pengaman lapis kedua.
- Jika INSERT gagal, kenaikan sequence ikut di-rollback, sehingga tidak ada duplikasi atau nomor yang hilang.
- **409** hanya muncul bila 5 nomor berturut-turut ternyata sudah dipakai data yang diisi manual di luar API.

### Contoh

```http
POST /api/alats.php
Content-Type: application/json

{"nama":"Proyektor BenQ","kategori":"Elektronik","jumlah":2,"lokasi":"Gedung SBSN"}
```

```json
201 {"message":"Data alat berhasil ditambahkan","data":{"id":11,"kode_inventaris":"INV-011","nama":"Proyektor BenQ","kategori":"Elektronik","jumlah":2,"kondisi":"Baik","lokasi":"Gedung SBSN","created_at":"...","updated_at":"..."}}
```

```json
409 {"error":"Alat tidak dapat dihapus karena masih digunakan oleh 2 laporan kerusakan."}
```

---

## Laporan Kerusakan — `/api/laporan.php`

| Method | URL | Akses | Keterangan | Sukses | Gagal |
|---|---|---|---|---|---|
| POST | `/api/laporan.php` | **Publik** (tanpa login) | Kirim laporan dari formulir `index.html` | 201 | 400, 409 (Idempotency-Key untuk isi berbeda), 422, 429, 500 |
| GET | `/api/laporan.php` | **admin** | Daftar ringkas + `meta.total`: `?status=`, `?kategori=`, `?urgensi=`, `?dari=`, `?sampai=`, `?q=`, `?limit=` (1–100, default 50), `?offset=` | 200 | 401, 403, 422 |
| GET | `/api/laporan.php?id={id}` | **admin** | Detail lengkap + riwayat status + riwayat penugasan + info bukti | 200 | 400, 401, 403, 404 |

Tidak ada pembacaan laporan untuk publik karena laporan memuat data pribadi. Daftar ringkas juga tidak memuat email, NPM/NIP, maupun deskripsi. Verifikasi dan penugasan: bagian **Dashboard Admin & Teknisi**.

### Body POST

Content-Type yang diterima: `multipart/form-data` (sama dengan `<form enctype>` di `index.html`, dan wajib bila mengunggah bukti), `application/x-www-form-urlencoded`, atau `application/json`. Nama field sama dengan atribut `name=""` di formulir.

| Field | Aturan |
|---|---|
| `nama_pelapor` | wajib, 3–100 karakter |
| `identitas_nomor` | wajib, NPM/NIP 1–30 karakter, angka (boleh dipisah spasi/titik/tanda hubung) |
| `email_pelapor` | wajib, format email valid, maks. 190 |
| `kategori_fasilitas` | wajib: `kelistrikan`, `elektronik`, `furnitur`, `sanitasi`, `jaringan` |
| `tingkat_urgensi` | wajib: `rendah`, `sedang`, `tinggi` |
| `jumlah_fasilitas` | wajib, bilangan bulat 1–65535 |
| `lokasi_gedung` | wajib, 1–150 karakter |
| `tanggal_ditemukan` | wajib, `YYYY-MM-DD` yang valid, tidak melebihi hari ini (WITA) |
| `deskripsi_laporan` | wajib, 10–5000 karakter, boleh multi-baris |
| `bukti_kerusakan` | opsional, satu file maks. 10 MB. Jenis file diperiksa dari **isinya**: JPG, PNG, WEBP, MP4, WEBM, MOV |
| `alat_id` | opsional, ID alat yang ada di katalog |

Proses penyimpanan:
1. **Rate limit per sumber jaringan** diperiksa (lihat "Rate limiting").
2. Semua field divalidasi. Tanggal "hari ini" dihitung dalam **WITA (Asia/Makassar)**.
3. **Idempotensi.** Jika `Idempotency-Key` sudah pernah dipakai, hasil lama dibalas ulang (lihat di bawah).
4. **Rate limit per pelapor** diperiksa.
5. File bukti disimpan dengan nama acak di `storage/bukti/YYYY/MM/`. Folder ini diblokir dari akses web.
6. **Penyimpanan dalam satu transaksi:** klaim key di `idempotensi_laporan`, `laporan_kerusakan` (status `Menunggu Verifikasi`), dan `riwayat_status_laporan` (`NULL` menjadi `Menunggu Verifikasi`). Jika salah satu gagal, transaksi di-rollback dan file bukti dihapus kembali.

Response 201 **tidak** mengembalikan data pribadi:

```json
{"message":"Laporan berhasil dikirim dan menunggu verifikasi petugas Sarpras.","data":{"id":17,"status":"Menunggu Verifikasi","created_at":"2026-11-14 22:10:03"}}
```

### Idempotency-Key (mencegah laporan ganda)

Header opsional `Idempotency-Key: <16–128 karakter A–Z a–z 0–9 _ ->`, contohnya UUID v4. Formulir `index.html` selalu mengirimnya.

| Situasi | Hasil |
|---|---|
| Key baru | Laporan dibuat (**201**) |
| Key yang sudah berhasil dipakai, isi **sama** | **Tidak** membuat laporan baru. Balasan **201** berisi data laporan pertama, ditambah header `Idempotent-Replayed: true` |
| Key yang sudah dipakai, isi **berbeda** | **409**. Klien harus membuat key baru |
| Dua request bersamaan dengan key yang sama | Yang kedua menunggu yang pertama. Satu laporan tersimpan, keduanya mendapat nomor yang sama |
| Percobaan sebelumnya gagal (rollback) | Key tidak tercatat, sehingga pengiriman ulang dengan key yang sama diproses normal |
| Format key tidak valid | **400** |

Aturan penyimpanan dan perbandingan:
- **Isi yang dibandingkan** adalah hash SHA-256 dari data yang sudah divalidasi dan dinormalisasi (spasi di awal/akhir dibuang), ditambah hash isi file bukti.
- **Key mentah tidak disimpan.** Server hanya menyimpan SHA-256-nya di tabel `idempotensi_laporan`.
- **Key di frontend** hanya disimpan di memori, tidak di `localStorage`. Key yang sama dipakai ulang selama isian tidak berubah dan hasil sebelumnya belum diketahui. Key diganti saat isian berubah atau setelah pengiriman berhasil.

### Rate limiting

Pembatasan dilakukan **di server** dengan tabel `batas_laju` (fixed window). Penghitung dinaikkan secara atomik sehingga aman untuk request bersamaan. Batas yang terlampaui menghasilkan **429**, header `Retry-After`, dan pesan yang ramah. Isian formulir tetap tersimpan di browser.

| Kebijakan | Env (format `maks/detik`) | Default | Yang dihitung |
|---|---|---|---|
| Per sumber jaringan | `RATE_LIMIT_LAPORAN_SUMBER` | `60/600` (60 per 10 menit) | Semua POST laporan dari satu sumber |
| Per pelapor | `RATE_LIMIT_LAPORAN_PELAPOR` | `5/600` (5 per 10 menit) | Laporan baru yang valid dari sumber + email pelapor yang sama. Balasan ulang idempotensi tidak dihitung |

Catatan kebijakan:
- **Jaringan kampus bersama.** Banyak pengguna di balik satu IP NAT berbagi kuota per sumber, karena itu batasnya dibuat longgar. Pembatas yang lebih ketat diterapkan per pelapor (sumber + email), sehingga satu pengguna yang berlebihan tidak menghabiskan kuota pengguna lain.
- **Sumber jaringan** ditentukan dari `REMOTE_ADDR`. `X-Forwarded-For` **hanya** dipercaya jika `REMOTE_ADDR` termasuk `TRUSTED_PROXIES` (daftar IP dipisah koma, default kosong). IPv6 diringkas ke prefiks /64.
- **IP mentah tidak disimpan.** Yang disimpan adalah `HMAC-SHA256(rahasia, kebijakan|sumber)`. Rahasia diambil dari `RATE_LIMIT_SECRET` (minimal 32 karakter). Jika kosong, rahasia acak dibuat otomatis di `storage/.kunci_batas_laju`, yang diblokir dari web dan diabaikan Git.
- **Pembersihan otomatis.** Baris penghitung yang lebih tua dari 1 hari dihapus oleh aplikasi.
- **Menonaktifkan.** Isi env dengan `0`, misalnya untuk server uji otomatis. Untuk pengujian normal, gunakan nilai yang longgar.

---

## Dashboard Admin & Teknisi (Tahap 7)

Halaman: `admin.html` (Admin Sarpras) dan `teknisi.html` (Teknisi). Keduanya menanyakan sesi ke `api/me.php` (`data.dashboard` berisi halaman yang sesuai role) dan tidak menampilkan konten bila role tidak cocok. Itu hanya tampilan; setiap endpoint di bawah memeriksa session, role, dan kepemilikan di server.

### Endpoint

| Method & URL | Akses | Keterangan |
|---|---|---|
| `GET /api/ringkasan.php` | admin | `{total, per_status: {6 status}, teknisi_aktif}` |
| `GET /api/laporan.php` | admin | Daftar + `meta.total`. Filter: `status`, `kategori`, `urgensi`, `dari`, `sampai` (tanggal kirim WITA, inklusif), `q` (nama pelapor, lokasi, deskripsi, atau `#nomor`), `limit` 1–100, `offset`. Setiap baris memuat `teknisi_nama` yang sedang menangani |
| `GET /api/laporan.php?id=` | admin | Detail + identitas pelapor + `bukti` (`{jenis, url}` atau null; path storage tidak dikirim) + `riwayat` status + `penugasan` (seluruh riwayat penugasan, termasuk `mulai_pada`/`selesai_pada`) + `penugasan_aktif` + `keahlian_disarankan` |
| `POST /api/verifikasi.php?id=` | admin | `{"keputusan": "Diverifikasi"\|"Ditolak", "catatan_verifikasi"?, "alat_id"?}`. Penolakan wajib catatan ≥ 10 karakter |
| `GET /api/teknisi.php?kategori=` | admin | Teknisi aktif `{id, nama, keahlian[], beban_aktif, sesuai}`; yang `sesuai` kategori diurutkan di atas. Tidak memilih otomatis |
| `POST /api/penugasan.php?laporan_id=` | admin | `{"teknisi_id", "catatan_penugasan"?, "ganti_penugasan_id"?}` → 201 |
| `GET /api/tugas.php` | teknisi | Tugas **milik sendiri** + `meta.ringkasan` + `meta.notifikasi`. Filter `status` (status pekerjaan), `q` |
| `GET /api/tugas.php?id=` | teknisi | Detail tugas milik sendiri (tanpa nama/NPM/email pelapor) + `bukti` + riwayat penugasan itu |
| `PATCH /api/tugas.php?id=` | teknisi | `{"aksi": "mulai"\|"catatan"\|"selesai", "catatan_pengerjaan"?}` |
| `GET /api/bukti.php?laporan_id=` | admin; teknisi yang ditugaskan | Isi file foto/video (lihat di bawah) |

`id` pada `tugas.php` adalah ID **penugasan**. Teknisi aktif = role `teknisi`, `status_akun = 'aktif'`, dan email ada di allowlist (syarat yang sama dengan login).

### Alur status (divalidasi di backend: `src/Layanan/AlurLaporan.php`)

| Dari | Aksi | Ke | Oleh |
|---|---|---|---|
| Menunggu Verifikasi | verifikasi | Diverifikasi | admin |
| Menunggu Verifikasi | tolak (catatan wajib) | **Ditolak** (final, tidak dapat ditugaskan) | admin |
| Diverifikasi | tugaskan | Ditugaskan (penugasan baru `Ditugaskan`) | admin |
| Ditugaskan / Dalam Perbaikan | ganti teknisi | Ditugaskan (penugasan lama `Dibatalkan`, penugasan baru dibuat) | admin |
| Ditugaskan | mulai | Dalam Perbaikan (penugasan `Dikerjakan`) | teknisi pemilik |
| Dalam Perbaikan | selesai (catatan pengerjaan wajib ada) | **Selesai** (final; penugasan `Selesai`) | teknisi pemilik |

Perpindahan lain ditolak **409** dengan pesan yang menjelaskan status saat ini. Setiap aksi berjalan dalam **satu transaksi**: baris laporan dikunci (`SELECT ... FOR UPDATE`), lalu penugasan, kemudian laporan, penugasan, dan `riwayat_status_laporan` diubah bersama. Bila salah satu gagal, semuanya dibatalkan.

**Pergantian teknisi** wajib menyertakan `ganti_penugasan_id` = ID penugasan aktif saat ini. Jika dua admin bertindak bersamaan, yang kedua mendapat 409 dan tidak menimpa diam-diam. Database juga menolak penugasan aktif kedua (UNIQUE `uq_penugasan_aktif`, migration 004).

**Catatan:** `catatan_penugasan` ditulis admin saat menugaskan. `catatan_pengerjaan` ditulis teknisi, dapat diperbarui selama penugasan aktif (`Ditugaskan`/`Dikerjakan`), dan terkunci setelah selesai atau dialihkan.

**Notifikasi** tugas baru adalah penugasan milik teknisi yang berstatus `Ditugaskan`: `{penugasan_id, laporan_id, ringkasan_kerusakan, lokasi_gedung, tingkat_urgensi, ditugaskan_pada}`. Notifikasi hilang otomatis setelah teknisi menekan **Mulai Kerjakan**. Tidak ada email atau WhatsApp.

### Contoh request & response

```http
POST /api/verifikasi.php?id=18
Content-Type: application/json

{"keputusan":"Diverifikasi","catatan_verifikasi":"Valid, perlu teknisi jaringan."}
```

```json
200 {"message":"Laporan berhasil diverifikasi.","data":{"id":18,"status":"Diverifikasi"}}
409 {"error":"Laporan ini sudah diproses (status: Diverifikasi). Muat ulang data."}
422 {"error":"Validasi data gagal","details":{"catatan_verifikasi":"Alasan penolakan wajib diisi (minimal 10 karakter)."}}
```

```http
POST /api/penugasan.php?laporan_id=18
Content-Type: application/json

{"teknisi_id":14,"catatan_penugasan":"Cek AP di plafon dekat pintu."}
```

```json
201 {"message":"Laporan ditugaskan kepada Teknisi Jaringan.","data":{"penugasan_id":1,"laporan_id":18,"teknisi_id":14,"teknisi_nama":"Teknisi Jaringan","status":"Ditugaskan","diganti_penugasan_id":null}}
409 {"error":"Laporan yang ditolak tidak dapat ditugaskan kepada teknisi."}
409 {"error":"Laporan ini sedang ditangani Teknisi Jaringan. Muat ulang data lalu pilih Ganti Teknisi."}
```

Mengganti teknisi: kirim body yang sama ditambah `"ganti_penugasan_id": <id penugasan aktif>`.

```http
PATCH /api/tugas.php?id=1
Content-Type: application/json

{"aksi":"selesai","catatan_pengerjaan":"Adaptor AP diganti, sinyal normal."}
```

```json
200 {"message":"Pekerjaan ditandai selesai.","data":{"id":1,"laporan_id":18,"status_pekerjaan":"Selesai","status_laporan":"Selesai","catatan_penugasan":"...","catatan_pengerjaan":"Adaptor AP diganti, sinyal normal.","bukti":{"jenis":"foto","url":"api/bukti.php?laporan_id=18"},"riwayat":[...]}}
409 {"error":"Mulai pekerjaan terlebih dahulu sebelum menandai selesai."}
404 {"error":"Tugas tidak ditemukan"}
```

`GET /api/tugas.php` → `{"data":[tugas...],"meta":{"ringkasan":{"Ditugaskan":1,"Dikerjakan":0,"Selesai":3,"Dibatalkan":0},"notifikasi":[{"penugasan_id":5,"laporan_id":21,"ringkasan_kerusakan":"...","lokasi_gedung":"...","tingkat_urgensi":"tinggi","ditugaskan_pada":"2026-11-17 09:30:00"}]}}`

### Kepemilikan & IDOR

- Semua query teknisi memakai `teknisi_id` dari **session**, bukan dari parameter. Tugas milik teknisi lain, ID fiktif, maupun penugasan miliknya yang sudah `Dibatalkan` (dialihkan) menghasilkan **404** yang sama, sehingga keberadaan data lain tidak bocor.
- Teknisi → endpoint admin (`laporan`, `ringkasan`, `teknisi`, `verifikasi`, `penugasan`, CRUD `alats`) **403**. Admin → `tugas.php` **403**.
- Request pengubah data dengan `Origin` situs lain → **403**.

### File bukti — `api/bukti.php`

- File tersimpan di `storage/` (akses web langsung 403). JSON tidak pernah memuat path storage.
- Admin: semua laporan. Teknisi: hanya laporan dengan penugasan miliknya berstatus `Ditugaskan`, `Dikerjakan`, atau `Selesai`. Lainnya **404**, tanpa session **401**.
- Path dari database divalidasi (pola nama acak) dan `realpath` harus berada di `storage/bukti`. `Content-Type` diambil dari isi file (finfo).
- Header: `X-Content-Type-Options: nosniff`, `Content-Security-Policy: default-src 'none'; sandbox`, `Cache-Control: private, no-store`, `Cross-Origin-Resource-Policy: same-origin`.
- Mendukung `Range` (206) untuk pemutaran video.

### Hak akses Tahap 7

| Operasi | Publik | Teknisi | Admin |
|---|---|---|---|
| Ringkasan, daftar/detail laporan, identitas pelapor | 401 | 403 | ✓ |
| Verifikasi / tolak laporan | 401 | 403 | ✓ |
| Daftar teknisi, tugaskan / ganti teknisi | 401 | 403 | ✓ |
| Daftar & detail tugas | 401 | hanya miliknya | 403 |
| Mulai, catatan, selesai | 401 | hanya miliknya | 403 |
| File bukti | 401 | hanya laporan yang ditugaskan kepadanya | ✓ |

---

## Pengujian

```bash
# 1. Database uji (sekali; tidak menyentuh pemweb_obe)
sed 's/pemweb_obe/siperka_api_test/g' database/schema.sql | mysql -uroot
mysql -uroot siperka_api_test < database/seed.sql
#    Database uji lama: jalankan migration 002, 003, lalu 004 (urut nomor, lihat database/ERD.md)
mysql -uroot -t siperka_api_test < database/tests/test_database.sql   # 83 uji struktur & relasi (ROLLBACK)

# 2. Uji terisolasi: validator, repository, transaksi, otorisasi
TEST_DB_NAME=siperka_api_test php tests/run_tests.php

# 3. Uji HTTP end-to-end (server uji diarahkan ke database uji)
DB_NAME=siperka_api_test INTERNAL_EMAIL_ALLOWLIST=admin.http@uji.invalid,teknisi.http@uji.invalid   php -d variables_order=EGPCS -S 127.0.0.1:8099 -t .
TEST_DB_NAME=siperka_api_test bash tests/http_test.sh

# 4. Uji request bersamaan untuk kode inventaris (proses PHP paralel)
TEST_DB_NAME=siperka_api_test bash tests/uji_paralel.sh 8 25

# 5. Idempotensi laporan, race key sama, rate limiting, proxy tepercaya
#    (skrip menjalankan server php -S sendiri; database uji perlu migration 003)
TEST_DB_NAME=siperka_api_test bash tests/uji_idempotensi.sh

# 6. Login, session, otorisasi, allowlist, batas percobaan login, CSRF, CLI akun
#    (skrip menjalankan server php -S sendiri dan membuat akun uji di database uji)
TEST_DB_NAME=siperka_api_test bash tests/uji_auth.sh

# 7. Dashboard: verifikasi, penugasan/ganti teknisi, tugas teknisi, bukti terlindungi, IDOR,
#    penugasan bersamaan (2 server). Database uji perlu migration 004. Akun teknisi dibuat
#    lewat CLI bin/buat_akun.php + bin/atur_keahlian.php di database uji.
TEST_DB_NAME=siperka_api_test bash tests/uji_dashboard.sh

# 8. Keamanan aplikasi: SQL injection, XSS, validasi upload, path traversal,
#    kebocoran informasi (500 saat database mati, X-Powered-By, hash), session & akun
TEST_DB_NAME=siperka_api_test bash tests/uji_keamanan.sh

# 9. Akses file & header keamanan lewat Apache (HANYA membaca, aman untuk instalasi asli)
bash tests/uji_akses_file.sh http://localhost/pemweb-obe

# 10. Konsistensi data (HANYA membaca, aman untuk database asli)
mysql -uroot -t pemweb_obe < database/tests/cek_konsistensi.sql

# Catatan: suite HTTP mengirim banyak laporan. Untuk server uji manual, longgarkan batas:
#   RATE_LIMIT_LAPORAN_SUMBER=1000/600 RATE_LIMIT_LAPORAN_PELAPOR=1000/600 DB_NAME=... php -d variables_order=EGPCS -S ...
```

Semua skrip yang menulis data (`run_tests.php`, `http_test.sh`, `uji_*.sh` selain `uji_akses_file.sh`) menolak berjalan terhadap `pemweb_obe`, memeriksa baris penanda agar yakin server memakai database uji, lalu membersihkan seluruh data ujinya. Rekap hasil pengujian terakhir: `docs/TEST_MATRIX.md`.
