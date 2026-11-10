# ERD Database SIPERKA UBT

Struktur final Tahap 2 (MySQL 5.7, InnoDB, `utf8mb4_unicode_ci`).

| Berkas | Isi |
|---|---|
| [`erd.mmd`](erd.mmd) | Sumber diagram Mermaid (dapat diedit) |
| [`erd.svg`](erd.svg) / [`erd.png`](erd.png) | Gambar ERD hasil render |
| [`DATA_DICTIONARY.md`](DATA_DICTIONARY.md) | Kamus data per kolom |
| [`schema.sql`](schema.sql) | DDL instalasi baru |
| [`migrations/2026_11_04_001_struktur_final.sql`](migrations/2026_11_04_001_struktur_final.sql) | Migrasi dari struktur Tahap 1 |
| [`seed.sql`](seed.sql) | 10 item inventaris + 5 master keahlian |
| [`tests/test_database.sql`](tests/test_database.sql) | 74 uji struktur & relasi (ROLLBACK) |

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
| 4 | `laporan_kerusakan` → `penugasan_teknisi` | 1 : N | `laporan_id` (RESTRICT) | Satu laporan dapat memiliki beberapa penugasan (riwayat penggantian/tim). |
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
- **Mengganti teknisi tanpa menghapus riwayat.** Penugasan lama diubah menjadi `Dibatalkan`, lalu dibuat baris penugasan baru. `aktif_flag` (kolom generated) dengan UNIQUE `(laporan_id, teknisi_id, aktif_flag)` mencegah teknisi yang sama memiliki dua penugasan aktif pada satu laporan.

## Siklus Status Laporan

```mermaid
stateDiagram-v2
    [*] --> MenungguVerifikasi : formulir dikirim
    MenungguVerifikasi --> Diverifikasi : admin memvalidasi
    MenungguVerifikasi --> Ditolak : admin menolak (catatan_verifikasi)
    Diverifikasi --> Ditugaskan : admin membuat penugasan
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
| `Selesai` | Perbaikan tuntas | Teknisi / Admin |

| Status pekerjaan (`penugasan_teknisi.status_pekerjaan`) | Makna | Aktif? |
|---|---|---|
| `Ditugaskan` | Penugasan dibuat, belum mulai | Ya |
| `Dikerjakan` | Teknisi sedang bekerja | Ya |
| `Selesai` | Pekerjaan teknisi tuntas | Tidak |
| `Dibatalkan` | Penugasan dihentikan/teknisi diganti (alasan di catatan) | Tidak |

Status lama Tahap 1 dipetakan oleh migration: `Diajukan` → `Menunggu Verifikasi`, `Diproses` → `Dalam Perbaikan`. Nilai `Menunggu Verifikasi`, `Dalam Perbaikan`, dan `Selesai` sama dengan yang dipakai `js/app.js`.

## Pemetaan Kategori

Kategori laporan mengikuti `<select name="kategori_fasilitas">` di `index.html` dan `kategoriValid` di `js/app.js`. Kategori alat mengikuti label yang tampil di halaman inventaris.

| `laporan_kerusakan.kategori_fasilitas` | Label formulir | `alat.kategori` yang terkait |
|---|---|---|
| `kelistrikan` | Kelistrikan & Penerangan | `Kelistrikan` |
| `elektronik` | Peralatan Elektronik (AC / Proyektor) | `Elektronik` |
| `furnitur` | Furnitur (Meja / Kursi / Lemari) | `Furnitur` |
| `sanitasi` | Sanitasi & Plumbing (Toilet / Air) | `Sanitasi` |
| `jaringan` | Infrastruktur Komputer / Jaringan | `Jaringan`, `Komputer` |
