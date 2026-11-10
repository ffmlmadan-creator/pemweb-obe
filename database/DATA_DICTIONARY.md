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
| `email` | VARCHAR(190) | Tidak | — | UK | Email login. Pembatasan domain UBT diterapkan di lapisan autentikasi (belum ditentukan) |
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
| `kode_inventaris` | VARCHAR(20) | Ya | NULL | UK | Kode aset (format `INV-001`). Kunci alami seed. NULL untuk data yang dibuat lewat API sebelum fitur CRUD mengisinya |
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
| `teknisi_id` | BIGINT UNSIGNED | Tidak | — | FK → `users.id` (RESTRICT), UK*, IDX | Teknisi aktif ber-role `teknisi` (trigger) |
| `ditugaskan_oleh` | BIGINT UNSIGNED | Tidak | — | FK → `users.id` (RESTRICT) | Admin pemberi tugas (trigger: role admin) |
| `ditugaskan_pada` | DATETIME | Tidak | CURRENT_TIMESTAMP | | Waktu penugasan |
| `status_pekerjaan` | ENUM('Ditugaskan','Dikerjakan','Selesai','Dibatalkan') | Tidak | `Ditugaskan` | IDX | Status pekerjaan teknisi |
| `catatan_penugasan` | TEXT | Ya | NULL | | Instruksi / alasan pembatalan |
| `aktif_flag` | TINYINT(1) GENERATED STORED | Ya | otomatis | UK* | `1` bila Ditugaskan/Dikerjakan, selain itu NULL |
| `updated_at` | TIMESTAMP | Tidak | CURRENT_TIMESTAMP, ON UPDATE | | Waktu diubah terakhir |

\* `uq_penugasan_aktif (laporan_id, teknisi_id, aktif_flag)`: teknisi yang sama tidak bisa memiliki dua penugasan aktif pada satu laporan. Penugasan yang selesai/dibatalkan (`aktif_flag` NULL) tidak dibatasi, sehingga riwayat tetap tersimpan. Index tambahan: `idx_penugasan_teknisi_status`, `fk_penugasan_admin`.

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
