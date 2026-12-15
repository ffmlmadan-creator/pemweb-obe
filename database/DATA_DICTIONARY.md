# Data Dictionary SIPERKA UBT

Database `pemweb_obe` · MySQL 5.7 · InnoDB · `utf8mb4` / `utf8mb4_unicode_ci` · `sql_mode` STRICT_TRANS_TABLES.

Keterangan kolom **Kunci**: PK = primary key, FK = foreign key, UK = unique, IDX = index biasa.
Semua `id` bertipe UNSIGNED AUTO_INCREMENT. Semua FK memakai `ON UPDATE RESTRICT`.

---

## 1. `users` — akun internal (Admin/Sarpras & Teknisi)

Pelapor **tidak** memiliki akun dan tidak disimpan di tabel ini.

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `id` | BIGINT UNSIGNED | Tidak | auto | PK | Identitas akun |
| `nama` | VARCHAR(100) | Tidak | — | | Nama lengkap |
| `nomor_induk` | VARCHAR(30) | Ya | NULL | UK | NIP/NIK pegawai, opsional; unik bila diisi |
| `email` | VARCHAR(190) | Tidak | — | UK | Email login, disimpan huruf kecil. Hanya alamat di `INTERNAL_EMAIL_ALLOWLIST` (.env) yang dapat login; pemeriksaan di lapisan autentikasi (Tahap 6) |
| `password_hash` | VARCHAR(255) | Tidak | — | | Hasil `password_hash()` PHP; password asli tidak pernah disimpan |
| `role` | ENUM('admin','teknisi') | Tidak | `teknisi` | IDX | Peran akun; default hak terendah |
| `status_akun` | ENUM('aktif','nonaktif') | Tidak | `aktif` | IDX | Akun dinonaktifkan, bukan dihapus, agar riwayat tetap utuh |
| `created_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP | | Waktu dibuat |
| `updated_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP, ON UPDATE | | Waktu diubah terakhir |

Index: `uq_users_email`, `uq_users_nomor_induk`, `idx_users_role_status (role, status_akun)`.

---

## 2. `alat` — katalog inventaris fasilitas kampus

Dipakai oleh `api/alats.php` (GET/POST/PUT/DELETE) dan `inventaris.html`.

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `id` | BIGINT UNSIGNED | Tidak | auto | PK | Identitas alat |
| `kode_inventaris` | VARCHAR(20) | Ya | NULL | UK | Kode aset (format `INV-001`). Diterbitkan otomatis dari sequence `urutan_kode` (bagian 2a) dan tidak pernah dipakai ulang. Kunci alami seed. NULL hanya untuk data lama yang dibuat sebelum ada kode |
| `nama` | VARCHAR(120) | Tidak | — | | Nama fasilitas/alat |
| `kategori` | ENUM('Elektronik','Komputer','Jaringan','Furnitur','Kelistrikan','Sanitasi') | Tidak | — | IDX | Kategori baku; nilai lain ditolak DB |
| `jumlah` | INT UNSIGNED | Tidak | 0 | | Jumlah unit, tidak boleh negatif |
| `kondisi` | ENUM('Baik','Perlu Cek','Rusak') | Tidak | `Baik` | | Sama dengan `kondisiValid` di `api/alats.php` |
| `lokasi` | VARCHAR(150) | Tidak | — | | Gedung / lab penempatan |
| `created_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP | | Waktu dibuat |
| `updated_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP, ON UPDATE | | Waktu diubah terakhir |

Index: `uq_alat_kode_inventaris`, `idx_alat_kategori`.
Dirujuk oleh `laporan_kerusakan.alat_id` (RESTRICT): alat yang sudah dilaporkan tidak dapat dihapus.

---

## 2a. `urutan_kode` — sequence nomor kode yang sudah diterbitkan

Ditambahkan oleh migration `2026_11_14_002_urutan_kode_inventaris.sql`. Tabel ini sengaja **tidak** memiliki FK: isinya penghitung, bukan data bisnis.

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `nama` | VARCHAR(30) | Tidak | — | PK | Nama sequence. Saat ini hanya `alat_inventaris` |
| `nilai_terakhir` | INT UNSIGNED | Tidak | 0 | | Nomor **terakhir yang sudah diterbitkan**. Hanya naik, tidak pernah turun |
| `updated_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP, ON UPDATE | | Waktu penerbitan terakhir |

Aturan penerbitan (`AlatRepository::buat()`):
1. Dalam satu transaksi: `UPDATE urutan_kode SET nilai_terakhir = LAST_INSERT_ID(nilai_terakhir + 1) WHERE nama = 'alat_inventaris'`, lalu `INSERT INTO alat` dengan kode `INV-` + nomor (minimal 3 digit).
2. **Request bersamaan** antre pada row lock baris sequence, sehingga tidak ada nomor ganda.
3. **INSERT gagal** membuat kenaikan sequence ikut di-rollback, sehingga tidak ada duplikasi dan tidak ada nomor terbit tanpa data.
4. **Menghapus alat tidak menurunkan sequence**, sehingga kodenya tidak pernah diterbitkan ulang.
5. Jika nomor ternyata sudah dipakai baris lain (data lama yang diisi manual), nomor itu dilewati.

Nilai awal pada migration adalah nilai terbesar dari dua hal: kode `INV-<angka>` tertinggi yang ada, dan angka 10 jika data seed pernah dimasukkan (seluruh kode seed `INV-001`..`INV-010` dianggap sudah terbit). `seed.sql` tidak memasukkan ulang kode seed yang nomornya ≤ `nilai_terakhir`.

---

## 3. `laporan_kerusakan` — laporan dari formulir publik

Nama kolom sama dengan atribut `name=""` pada `<form id="lapor-form">` di `index.html`.

| Kolom | Tipe | Null | Default | Kunci | Field formulir | Fungsi / Aturan |
|---|---|---|---|---|---|---|
| `id` | BIGINT UNSIGNED | Tidak | auto | PK | — | Nomor tiket laporan |
| `alat_id` | BIGINT UNSIGNED | Ya | NULL | FK → `alat.id` (RESTRICT) | — | Ditautkan admin saat verifikasi (opsional) |
| `nama_pelapor` | VARCHAR(100) | Tidak | — | | `nama_pelapor` | Form: 3–100 karakter |
| `identitas_nomor` | VARCHAR(30) | Tidak | — | | `identitas_nomor` | NPM/NIP; teks agar nol di depan tidak hilang |
| `email_pelapor` | VARCHAR(190) | Tidak | — | | `email_pelapor` | Kontak pelapor (satu-satunya kontak di formulir) |
| `kategori_fasilitas` | ENUM('kelistrikan','elektronik','furnitur','sanitasi','jaringan') | Tidak | — | IDX | `kategori_fasilitas` | Identik dengan opsi `<select>` dan `kategoriValid` |
| `tingkat_urgensi` | ENUM('rendah','sedang','tinggi') | Tidak | — | | `tingkat_urgensi` | Identik dengan opsi `<select>` dan `urgensiValid` |
| `jumlah_fasilitas` | SMALLINT UNSIGNED | Tidak | 1 | | `jumlah_fasilitas` | Minimal 1 (dijaga trigger `trg_laporan_bi/bu`) |
| `lokasi_gedung` | VARCHAR(150) | Tidak | — | | `lokasi_gedung` | Gedung / lantai / ruang |
| `tanggal_ditemukan` | DATE | Tidak | — | | `tanggal_ditemukan` | Form: tidak boleh melebihi hari ini |
| `bukti_kerusakan` | VARCHAR(255) | Ya | NULL | | `bukti_kerusakan` | Path relatif file unggahan (opsional); file disimpan di disk, bukan di DB |
| `deskripsi_laporan` | TEXT | Tidak | — | | `deskripsi_laporan` | Form: minimal 10 karakter |
| `status` | ENUM('Menunggu Verifikasi','Diverifikasi','Ditolak','Ditugaskan','Dalam Perbaikan','Selesai') | Tidak | `Menunggu Verifikasi` | IDX | — | Status terkini; makna di `ERD.md` |
| `diverifikasi_oleh` | BIGINT UNSIGNED | Ya | NULL | FK → `users.id` (RESTRICT) | — | Admin verifikator (dijaga trigger: role admin) |
| `diverifikasi_pada` | DATETIME | Ya | NULL | | — | Waktu verifikasi/penolakan |
| `catatan_verifikasi` | TEXT | Ya | NULL | | — | Catatan admin / alasan penolakan |
| `created_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP | IDX | — | **Tanggal laporan** dikirim |
| `updated_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP, ON UPDATE | | — | Waktu diubah terakhir |

Index: `fk_laporan_alat`, `idx_laporan_status`, `idx_laporan_kategori`, `idx_laporan_created`, `fk_laporan_verifikator`.

---

## 3a. `idempotensi_laporan` — pencegah laporan ganda (migration 003)

Satu baris untuk setiap pengiriman formulir yang membawa header `Idempotency-Key`.

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `kunci_hash` | CHAR(64) | Tidak | — | PK | SHA-256 (hex) dari `Idempotency-Key`. **Key mentah tidak disimpan** |
| `sidik_payload` | CHAR(64) | Tidak | — | | SHA-256 dari isi laporan yang sudah divalidasi (JSON kanonik) ditambah isi file bukti |
| `laporan_id` | BIGINT UNSIGNED | Ya | NULL | UK, FK → `laporan_kerusakan.id` (RESTRICT) | Laporan hasil pengiriman. NULL hanya selama transaksi berjalan |
| `created_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP | | Waktu key pertama kali dipakai |

Cara kerja:
1. **Key diklaim di awal transaksi.** Di dalam transaksi pembuatan laporan, key diklaim dengan `INSERT` ke tabel ini sebelum laporan dibuat. PRIMARY KEY membuat request bersamaan dengan key yang sama **mengantre**.
2. **Jika transaksi pertama berhasil (COMMIT)**, transaksi kedua gagal dengan error 1062 dan di-rollback, lalu server membalas ulang hasil pertama (201 + `Idempotent-Replayed: true`).
3. **Jika transaksi pertama gagal (ROLLBACK)**, klaim key ikut batal. Pengiriman ulang dengan key yang sama aman dan akan diproses normal.
4. **Key yang sama dengan sidik berbeda** ditolak dengan **409**.

---

## 3b. `batas_laju` — penghitung rate limiting (migration 003)

Tabel ini sengaja tidak memiliki FK: isinya hanya penghitung sementara. Baris yang lebih tua dari 1 hari dihapus otomatis oleh aplikasi.

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `kunci_hash` | CHAR(64) | Tidak | — | PK (1) | `HMAC-SHA256(rahasia server, kebijakan\|sumber)`. **IP mentah tidak disimpan**, dan tanpa rahasia server hash ini tidak bisa dicocokkan kembali ke IP |
| `jendela_mulai` | INT UNSIGNED | Tidak | — | PK (2), IDX | Unix time awal jendela waktu (fixed window) |
| `jumlah` | INT UNSIGNED | Tidak | 0 | | Jumlah kejadian dalam jendela. Dinaikkan secara atomik dengan `INSERT ... ON DUPLICATE KEY UPDATE` |
| `updated_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP, ON UPDATE | | Waktu kejadian terakhir |

Kebijakan dan cara mengaturnya dijelaskan di `docs/api.md` (bagian "Rate limiting").

---

## 4. `keahlian` — master tag keahlian teknisi

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `id` | INT UNSIGNED | Tidak | auto | PK | Identitas keahlian |
| `nama` | VARCHAR(50) | Tidak | — | UK | Nama tag (seed: Kelistrikan, Jaringan, AC, Komputer, Plumbing) |
| `deskripsi` | VARCHAR(255) | Ya | NULL | | Cakupan keahlian |
| `created_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP | | Waktu dibuat |

---

## 5. `teknisi_keahlian` — penghubung M:N teknisi ↔ keahlian

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `teknisi_id` | BIGINT UNSIGNED | Tidak | — | PK, FK → `users.id` (**CASCADE**) | Harus user ber-role `teknisi` (trigger) |
| `keahlian_id` | INT UNSIGNED | Tidak | — | PK, FK → `keahlian.id` (RESTRICT) | Keahlian yang dimiliki |
| `created_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP | | Waktu tag ditambahkan |

PK gabungan `(teknisi_id, keahlian_id)` mencegah tag ganda. CASCADE hanya menghapus tag milik user yang dihapus, bukan riwayat.

---

## 6. `penugasan_teknisi` — penugasan & riwayat penggantian teknisi

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `id` | BIGINT UNSIGNED | Tidak | auto | PK | Identitas penugasan |
| `laporan_id` | BIGINT UNSIGNED | Tidak | — | FK → `laporan_kerusakan.id` (RESTRICT), UK* | Laporan yang ditangani |
| `teknisi_id` | BIGINT UNSIGNED | Tidak | — | FK → `users.id` (RESTRICT), IDX | Teknisi aktif ber-role `teknisi` (trigger) |
| `ditugaskan_oleh` | BIGINT UNSIGNED | Tidak | — | FK → `users.id` (RESTRICT) | Admin pemberi tugas (trigger: role admin) |
| `ditugaskan_pada` | DATETIME | Tidak | CURRENT_TIMESTAMP | | Waktu penugasan |
| `status_pekerjaan` | ENUM('Ditugaskan','Dikerjakan','Selesai','Dibatalkan') | Tidak | `Ditugaskan` | IDX | Status pekerjaan teknisi |
| `catatan_penugasan` | TEXT | Ya | NULL | | Catatan **admin** saat menugaskan (instruksi) |
| `catatan_pengerjaan` | TEXT | Ya | NULL | | Catatan **teknisi** selama pengerjaan; dapat diperbarui selama penugasan aktif, terkunci setelah Selesai/Dibatalkan (migration 004) |
| `aktif_flag` | TINYINT(1) GENERATED STORED | Ya | otomatis | UK* | `1` bila Ditugaskan/Dikerjakan, selain itu NULL |
| `updated_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP, ON UPDATE | | Waktu diubah terakhir |

\* `uq_penugasan_aktif (laporan_id, aktif_flag)` (migration 004): **satu laporan hanya boleh memiliki satu penugasan aktif**, siapa pun teknisinya. `aktif_flag` bernilai `1` untuk penugasan aktif dan `NULL` untuk yang selesai/dibatalkan; NULL boleh berulang pada UNIQUE, sehingga riwayat penugasan lama tersimpan tanpa batas. Pergantian teknisi = penugasan lama diubah menjadi `Dibatalkan` lalu penugasan baru dibuat, dalam satu transaksi dengan baris laporan dikunci (`SELECT ... FOR UPDATE`). Index tambahan: `idx_penugasan_teknisi_status`, `fk_penugasan_admin`.

---

## 7. `riwayat_status_laporan` — log perubahan status

| Kolom | Tipe | Null | Default | Kunci | Fungsi / Aturan |
|---|---|---|---|---|---|
| `id` | BIGINT UNSIGNED | Tidak | auto | PK | Urutan kejadian |
| `laporan_id` | BIGINT UNSIGNED | Tidak | — | FK → `laporan_kerusakan.id` (RESTRICT), IDX | Laporan yang berubah |
| `penugasan_id` | BIGINT UNSIGNED | Ya | NULL | FK → `penugasan_teknisi.id` (RESTRICT) | Penugasan terkait (untuk status pengerjaan) |
| `status_lama` | ENUM(6 status laporan) | Ya | NULL | | NULL = pengajuan awal |
| `status_baru` | ENUM(6 status laporan) | Tidak | — | | Status setelah perubahan |
| `diubah_oleh` | BIGINT UNSIGNED | Ya | NULL | FK → `users.id` (RESTRICT) | Pelaku; NULL = formulir publik/sistem |
| `catatan` | TEXT | Ya | NULL | | Keterangan perubahan |
| `created_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP | IDX | Waktu perubahan |

Index: `idx_riwayat_laporan_waktu (laporan_id, created_at)`, `fk_riwayat_penugasan`, `fk_riwayat_user`.
Baris riwayat ditulis oleh backend setiap kali `laporan_kerusakan.status` berubah, dalam transaksi yang sama.

---

## Trigger Integritas

| Trigger | Tabel / Waktu | Aturan |
|---|---|---|
| `trg_laporan_bi`, `trg_laporan_bu` | `laporan_kerusakan` BEFORE INSERT/UPDATE | `jumlah_fasilitas >= 1`; `diverifikasi_oleh` harus admin |
| `trg_teknisi_keahlian_bi`, `_bu` | `teknisi_keahlian` BEFORE INSERT/UPDATE | `teknisi_id` harus ber-role teknisi |
| `trg_penugasan_bi`, `_bu` | `penugasan_teknisi` BEFORE INSERT/UPDATE | `teknisi_id` harus teknisi **aktif**; `ditugaskan_oleh` harus admin |

Pelanggaran trigger menghasilkan error `SQLSTATE 45000` (MySQL errno 1644). Nilai ENUM yang tidak valid menghasilkan errno 1265 (strict mode).

## Catatan Tipe Data

- **TIMESTAMP** dipakai untuk waktu audit baris (`created_at`, `updated_at`), konsisten dengan struktur awal.
- **DATETIME** dipakai untuk waktu kejadian bisnis (`diverifikasi_pada`, `ditugaskan_pada`).
- **DATE** dipakai untuk `tanggal_ditemukan`, sesuai `<input type="date">`.
- MySQL 5.7 mengabaikan `CHECK`. Karena itu aturan nilai ditegakkan dengan ENUM, UNSIGNED, UNIQUE, dan trigger.
- **Zona waktu.** Koneksi aplikasi menjalankan `SET time_zone = '+08:00'` (`config/database.php`), sehingga waktu yang ditulis dan dibaca aplikasi adalah WITA (Asia/Makassar). Kolom TIMESTAMP disimpan MySQL dalam UTC dan otomatis dikonversi per sesi.

## Migration, Seed, dan Pemeriksaan

- Urutan penerapan migration 001–004 dan isi data awal: lihat `ERD.md`, bagian **Migration & Urutan Penerapan** dan **Data Awal (Seed)**.
- Uji struktur & relasi: `tests/test_database.sql` (jalankan pada database uji untuk mode `full`).
- Pemeriksaan konsistensi data yang hanya membaca (aman untuk database asli): `tests/cek_konsistensi.sql`.
