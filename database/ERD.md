# ERD Database SIPERKA UBT

Struktur final setelah migration 001–004 (Tahap 2–7). MySQL 5.7, InnoDB, `utf8mb4_unicode_ci`.

| Berkas | Isi |
|---|---|
| [`erd.mmd`](erd.mmd) | Sumber diagram Mermaid (dapat diedit) |
| [`erd.svg`](erd.svg) / [`erd.png`](erd.png) | Gambar ERD hasil render |
| [`DATA_DICTIONARY.md`](DATA_DICTIONARY.md) | Kamus data per kolom |
| [`schema.sql`](schema.sql) | DDL instalasi baru |
| [`migrations/2026_11_04_001_struktur_final.sql`](migrations/2026_11_04_001_struktur_final.sql) | Migrasi dari struktur Tahap 1 |
| [`migrations/2026_11_14_002_urutan_kode_inventaris.sql`](migrations/2026_11_14_002_urutan_kode_inventaris.sql) | Sequence kode inventaris (tabel `urutan_kode`) |
| [`migrations/2026_11_15_003_idempotensi_dan_batas_laju.sql`](migrations/2026_11_15_003_idempotensi_dan_batas_laju.sql) | Anti-duplikat laporan (`idempotensi_laporan`, relasi 1:0..1 ke laporan) & rate limiting (`batas_laju`, tanpa relasi) |
| [`migrations/2026_11_14_004_dashboard_penugasan.sql`](migrations/2026_11_14_004_dashboard_penugasan.sql) | `penugasan_teknisi.catatan_pengerjaan` (catatan teknisi) & UNIQUE satu penugasan aktif per laporan. Urutan migration mengikuti nomor (001–004) |
| [`seed.sql`](seed.sql) | 10 item inventaris + 5 master keahlian |
| [`tests/test_database.sql`](tests/test_database.sql) | 83 uji struktur, relasi, trigger, dan alur data (mode `full`, seluruh perubahan di-ROLLBACK) atau 21 uji struktur saja (mode `struktur`) |
| [`tests/cek_konsistensi.sql`](tests/cek_konsistensi.sql) | 16 pemeriksaan konsistensi data (laporan, penugasan, riwayat, kode inventaris); **hanya membaca** (`START TRANSACTION READ ONLY`), aman untuk database asli |

## Migration & Urutan Penerapan

Database yang sudah berjalan diperbarui dengan migration **sesuai nomor urut**, bukan urutan abjad nama file:

| Urutan | File | Isi |
|---|---|---|
| 1 | `2026_11_04_001_struktur_final.sql` | Struktur Tahap 1 → struktur final (tabel, FK, trigger) |
| 2 | `2026_11_14_002_urutan_kode_inventaris.sql` | Tabel `urutan_kode` (sequence kode inventaris) |
| 3 | `2026_11_15_003_idempotensi_dan_batas_laju.sql` | Tabel `idempotensi_laporan` & `batas_laju` |
| 4 | `2026_11_14_004_dashboard_penugasan.sql` | Kolom `catatan_pengerjaan` & UNIQUE satu penugasan aktif per laporan |

```bash
mysql -uroot pemweb_obe < database/migrations/2026_11_04_001_struktur_final.sql
mysql -uroot pemweb_obe < database/migrations/2026_11_14_002_urutan_kode_inventaris.sql
mysql -uroot pemweb_obe < database/migrations/2026_11_15_003_idempotensi_dan_batas_laju.sql
mysql -uroot pemweb_obe < database/migrations/2026_11_14_004_dashboard_penugasan.sql
```

- **Nama file 004 bertanggal lebih awal (`2026_11_14`) daripada 003 (`2026_11_15`)**, sehingga pengurutan abjad menaruh 004 sebelum 003. Nama file **sengaja tidak diganti** karena keduanya sudah diterapkan ke database asli. Ikuti nomor 001 → 004.
- 003 dan 004 tidak saling bergantung (003 hanya membuat dua tabel baru, 004 hanya mengubah `penugasan_teknisi`). Pada Tahap 9 kedua urutan diuji pada salinan database Tahap 1 dan menghasilkan struktur yang sama dengan `schema.sql`; urutan nomor tetap menjadi acuan resmi.
- Semua migration idempotent (aman dijalankan ulang) dan tidak menghapus data. Selalu backup dulu, lalu uji pada salinan.
- **Peringatan restore backup.** Backup yang dibuat dengan `mysqldump --databases` (di folder ini: `…before_tahap2_…`, `…before_tahap3_1_…`, `…before_tahap5_1_…`) berisi `CREATE DATABASE` dan `USE pemweb_obe`. Me-restore file seperti itu ke database lain **tetap menulis ke `pemweb_obe`** dan menimpa tabelnya. Sebelum dipakai untuk database uji, buang dulu kedua baris itu, misalnya `sed -e '/^CREATE DATABASE /d' -e '/^USE /d' backup.sql | mysql -uroot siperka_uji_test`, lalu periksa `grep -c '^USE ' file` = 0. Backup baru sebaiknya dibuat **tanpa** `--databases`: `mysqldump -uroot --single-transaction --routines --triggers pemweb_obe > backup.sql`.
- Instalasi baru **tidak** memerlukan migration: cukup `schema.sql` lalu `seed.sql`.

## Data Awal (Seed)

`seed.sql` hanya mengisi data referensi; **tidak** membuat akun, laporan, maupun penugasan.

| Data | Isi | Aturan |
|---|---|---|
| Master keahlian (`keahlian`) | Kelistrikan, Jaringan, AC, Komputer, Plumbing | Kunci alami `nama`; baris yang sudah ada tidak diubah |
| Katalog inventaris (`alat`) | 10 item `INV-001`–`INV-010` | Kunci alami `kode_inventaris`; kode yang nomornya sudah pernah terbit (≤ `urutan_kode.nilai_terakhir`) tidak dimasukkan ulang |
| Sequence (`urutan_kode`) | Dinaikkan minimal ke kode tertinggi yang ada | Tidak pernah diturunkan |

`seed.sql` aman dijalankan berulang: hasilnya tetap 5 keahlian dan 10 alat, tanpa duplikat (diuji pada Tahap 9). Akun admin/teknisi dibuat lewat CLI (`docs/akun-internal.md`).

Render ulang gambar setelah mengubah `erd.mmd`:

```bash
npx -p @mermaid-js/mermaid-cli mmdc -i database/erd.mmd -o database/erd.svg -b white
```

![ERD SIPERKA](erd.png)

## Diagram (Mermaid)

```mermaid
erDiagram
    users ||--o{ teknisi_keahlian : "memiliki (teknisi)"
    keahlian ||--o{ teknisi_keahlian : "dimiliki"
    alat |o--o{ laporan_kerusakan : "dirujuk (opsional)"
    users |o--o{ laporan_kerusakan : "memverifikasi (admin)"
    laporan_kerusakan ||--o{ penugasan_teknisi : "ditugaskan"
    users ||--o{ penugasan_teknisi : "mengerjakan (teknisi)"
    users ||--o{ penugasan_teknisi : "menugaskan (admin)"
    laporan_kerusakan ||--o{ riwayat_status_laporan : "berriwayat"
    penugasan_teknisi |o--o{ riwayat_status_laporan : "terkait (opsional)"
    users |o--o{ riwayat_status_laporan : "mengubah (opsional)"
```

Versi lengkap dengan kolom ada di `erd.mmd`.

## Penjelasan Relasi

| # | Relasi | Kardinalitas | FK (ON DELETE) | Fungsi |
|---|---|---|---|---|
| 1 | `alat` → `laporan_kerusakan` | 0..1 : N | `laporan_kerusakan.alat_id` (RESTRICT) | Admin dapat menautkan laporan ke item katalog saat verifikasi. Opsional karena formulir publik tidak memilih alat. |
| 2 | `users` (admin) → `laporan_kerusakan` | 0..1 : N | `diverifikasi_oleh` (RESTRICT) | Mencatat admin yang memverifikasi/menolak laporan. |
| 3 | `users` (teknisi) ↔ `keahlian` | M : N | via `teknisi_keahlian` | Satu teknisi punya banyak tag keahlian; satu keahlian dimiliki banyak teknisi. |
| 3a | `users` → `teknisi_keahlian` | 1 : N | `teknisi_id` (**CASCADE**) | Satu-satunya CASCADE: hanya menghapus tag, bukan riwayat. |
| 3b | `keahlian` → `teknisi_keahlian` | 1 : N | `keahlian_id` (RESTRICT) | Keahlian yang masih dipakai tidak bisa dihapus. |
| 4 | `laporan_kerusakan` → `penugasan_teknisi` | 1 : N | `laporan_id` (RESTRICT) | Satu laporan dapat memiliki beberapa penugasan (riwayat penggantian), tetapi **maksimal satu yang aktif** (migration 004). |
| 5 | `users` (teknisi) → `penugasan_teknisi` | 1 : N | `teknisi_id` (RESTRICT) | Teknisi yang mengerjakan. |
| 6 | `users` (admin) → `penugasan_teknisi` | 1 : N | `ditugaskan_oleh` (RESTRICT) | Admin yang memberi penugasan. |
| 7 | `laporan_kerusakan` → `riwayat_status_laporan` | 1 : N | `laporan_id` (RESTRICT) | Jejak setiap perubahan status. |
| 8 | `penugasan_teknisi` → `riwayat_status_laporan` | 0..1 : N | `penugasan_id` (RESTRICT) | Menautkan perubahan status pengerjaan ke penugasan terkait. |
| 9 | `users` → `riwayat_status_laporan` | 0..1 : N | `diubah_oleh` (RESTRICT) | Pelaku perubahan; NULL = pengajuan dari formulir publik. |

**Prinsip:**
- **Pelapor tidak memiliki akun.** Identitas pelapor disimpan langsung di `laporan_kerusakan` (nama, NPM/NIP, email), tanpa FK ke `users`.
- **Riwayat tidak bisa terhapus berantai.** Semua FK yang menyentuh laporan, penugasan, dan riwayat memakai RESTRICT. Akun teknisi atau admin yang sudah tidak aktif cukup diubah `status_akun = 'nonaktif'`, tidak perlu dihapus.
- **Peran dijaga oleh trigger.** FK hanya menjamin `users.id` ada, sedangkan trigger menjamin perannya benar:
  - `diverifikasi_oleh` dan `ditugaskan_oleh` harus admin.
  - `teknisi_id` harus teknisi, dan khusus penugasan baru, akunnya harus aktif.
- **Mengganti teknisi tanpa menghapus riwayat.** Penugasan lama diubah menjadi `Dibatalkan`, lalu dibuat baris penugasan baru. `aktif_flag` (kolom generated: `1` saat aktif, `NULL` saat selesai/dibatalkan) dengan UNIQUE `(laporan_id, aktif_flag)` membuat satu laporan hanya memiliki satu penugasan aktif; penugasan lama yang bernilai NULL tetap tersimpan tanpa batas (migration 004).
- **`urutan_kode` berdiri sendiri (tanpa relasi).** Tabel ini menyimpan nomor terakhir `kode_inventaris` yang sudah diterbitkan. Ia sengaja tidak berelasi dengan `alat`, agar penghapusan alat tidak pernah membuat kodenya tersedia kembali. Detailnya ada di `DATA_DICTIONARY.md` bagian 2a.

## Siklus Status Laporan

```mermaid
stateDiagram-v2
    [*] --> MenungguVerifikasi : formulir dikirim
    MenungguVerifikasi --> Diverifikasi : admin memvalidasi
    MenungguVerifikasi --> Ditolak : admin menolak (catatan_verifikasi)
    Diverifikasi --> Ditugaskan : admin membuat penugasan
    Ditugaskan --> Ditugaskan : admin mengganti teknisi
    DalamPerbaikan --> Ditugaskan : admin mengganti teknisi
    Ditugaskan --> DalamPerbaikan : teknisi mulai bekerja
    DalamPerbaikan --> Selesai : teknisi menyelesaikan
    Ditolak --> [*]
    Selesai --> [*]
```

| Status (`laporan_kerusakan.status`) | Makna | Diubah oleh |
|---|---|---|
| `Menunggu Verifikasi` | Laporan baru masuk dari formulir, belum diperiksa | Sistem (default) |
| `Diverifikasi` | Admin menyatakan laporan valid, menunggu penugasan | Admin |
| `Ditolak` | Laporan tidak valid/duplikat; alasan di `catatan_verifikasi` | Admin |
| `Ditugaskan` | Sudah ada penugasan teknisi aktif, belum dikerjakan | Admin |
| `Dalam Perbaikan` | Teknisi sedang mengerjakan | Teknisi |
| `Selesai` | Perbaikan tuntas (final) | Teknisi pemilik penugasan |

| Status pekerjaan (`penugasan_teknisi.status_pekerjaan`) | Makna | Aktif? |
|---|---|---|
| `Ditugaskan` | Penugasan dibuat, belum mulai | Ya |
| `Dikerjakan` | Teknisi sedang bekerja | Ya |
| `Selesai` | Pekerjaan teknisi tuntas | Tidak |
| `Dibatalkan` | Teknisi diganti admin. Nama teknisi lama/baru dan catatan admin tercatat di `riwayat_status_laporan.catatan` | Tidak |

Status lama Tahap 1 dipetakan oleh migration 001: `Diajukan` → `Menunggu Verifikasi`, `Diproses` → `Dalam Perbaikan`. Seluruh perpindahan status divalidasi backend di `src/Layanan/AlurLaporan.php` (detail: `docs/api.md`, bagian Dashboard).

## Pemetaan Kategori

Kategori laporan mengikuti `<select name="kategori_fasilitas">` di `index.html` dan `kategoriValid` di `js/app.js`. Kategori alat mengikuti label yang tampil di halaman inventaris.

| `laporan_kerusakan.kategori_fasilitas` | Label formulir | `alat.kategori` yang terkait |
|---|---|---|
| `kelistrikan` | Kelistrikan & Penerangan | `Kelistrikan` |
| `elektronik` | Peralatan Elektronik (AC / Proyektor) | `Elektronik` |
| `furnitur` | Furnitur (Meja / Kursi / Lemari) | `Furnitur` |
| `sanitasi` | Sanitasi & Plumbing (Toilet / Air) | `Sanitasi` |
| `jaringan` | Infrastruktur Komputer / Jaringan | `Jaringan`, `Komputer` |
