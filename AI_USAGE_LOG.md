## AI Usage Log (Catatan Penggunaan AI)

Penggunaan kecerdasan buatan (Artificial Intelligence) pada modul ini difokuskan sebagai sarana diskusi pemahaman konsep, validasi standar aksesibilitas, serta panduan pemecahan kendala teknis Git. Seluruh implementasi kode, pengujian, dan penyesuaian dilakukan secara mandiri.

| No | Tanggal | Topik / Fokus Diskusi | Bentuk Interaksi / Pertanyaan | Verifikasi & Implementasi Mandiri |
| :---: | :---: | :--- | :--- | :--- |
| 1 | 2026-09-07 | **Konsep Git Branching** | Mendiskusikan fungsi dan alur kerja pembuatan percabangan (*branch*) terisolasi sebelum digabungkan (*merge*) ke branch utama. | Menguji perintah `git checkout -b` secara langsung di terminal dan memeriksa pergerakan branch via `git branch`. |
| 2 | 2026-09-07 | **Standar Aksesibilitas Web (WCAG)** | Mengklarifikasi kriteria aksesibilitas dasar (pengaruh atribut `lang="id"`, hierarki heading yang runtut, dan asosiasi `label` dengan `input`). | Memeriksa seluruh elemen form pada kode secara manual, menguji klik label untuk memastikan kursor fokus ke input, serta menguji navigasi tombol `Tab`. |
| 3 | 2026-09-07 | **Troubleshooting Alur Git** | Menganalisis penyebab error saat berpindah branch dengan status *staged changes* dan solusi pengembalian commit ke branch yang tepat. | Mengeksekusi langkah perbaikan di terminal lokal, memastikan perubahan tersimpan di branch `feature/struktur-home`, dan memeriksa riwayat log commit. |
| 4 | 2026-09-07 | **Struktur Informasi (Sitemap)** | Berkonsultasi mengenai hierarki penyusunan halaman layanan publik kampus yang logis dan efisien. | Menyusun dan merealisasikan diagram sitemap secara mandiri pada tools desain (Figma) sesuai kasus SIPERKA. |

## Penggunaan AI pada Tahap 1–9 (Claude Code)

Bagian ini melengkapi tabel di atas. Pada Tahap 1–9, asisten AI **Claude Code** (model Claude dari Anthropic) dipakai sebagai **agen pemrograman** langsung di repositori ini. Pemilik project memberikan instruksi tertulis per tahap. AI kemudian membaca kode, menulis dan mengubah kode serta dokumentasi, menjalankan perintah, membuat skrip uji, menjalankan pengujian terhadap **database uji**, dan melaporkan hasilnya. Keputusan penting diambil pemilik project, misalnya pilihan desain migration 004 dan pengisian allowlist email.

**Berbeda dengan entri no. 1–4, implementasi pada tahap-tahap ini dikerjakan oleh AI, bukan secara mandiri.** Tanggal di bawah diambil dari catatan waktu instruksi pada sesi Claude Code (WITA). Log ini hanya mencakup sesi yang mengerjakan Tahap 1–9; penggunaan AI di luar sesi itu (jika ada) dicatat terpisah oleh pemilik project.

| No | Tanggal | Tahap / Topik | Bentuk Interaksi / Pekerjaan AI | Verifikasi |
| :---: | :---: | :--- | :--- | :--- |
| 5 | 2026-11-04 | **Tahap 1 – Pengamanan & backup** | Audit file sensitif; membuat `.htaccess` dan `.gitignore`; melepas `.env`/`vendor` dari pelacakan Git tanpa menghapus file lokal; menghapus `tes_db.php`; backup database. | Uji akses URL sensitif (403/404) dan pemeriksaan isi backup. |
| 6 | 2026-11-04 | **Tahap 2 – Database & ERD** | Menyusun struktur final (users, alat, laporan, keahlian, penugasan, riwayat), migration 001, seed, ERD, dan data dictionary. | `database/tests/test_database.sql` pada database uji. |
| 7 | 2026-11-04, 2026-11-14 | **Tahap 3 – REST API & CRUD** | Membangun batas API (`helpers.php`), Repository + PDO prepared statement, validasi, format error JSON, CRUD inventaris, dan POST laporan publik. | `tests/run_tests.php` dan `tests/http_test.sh` pada database uji. |
| 8 | 2026-11-14 | **Tahap 3.1 – Keamanan & kode inventaris** | Menghapus `register_seed.php`, membuat CLI `bin/buat_akun.php`, sequence kode inventaris (migration 002). | `tests/uji_paralel.sh` (kode unik pada request bersamaan). |
| 9 | 2026-11-14 | **Tahap 4 – Frontend katalog** | Integrasi katalog dengan API (loading/error/retry) dan komponen CRUD admin. | Uji browser otomatis (Puppeteer). |
| 10 | 2026-11-14 | **Tahap 5 – Formulir pelaporan** | Integrasi formulir, unggah bukti, validasi klien & server. | Uji HTTP + browser pada database uji. |
| 11 | 2026-11-14 | **Tahap 5.1 – Keamanan formulir** | Idempotency-Key, zona waktu WITA, rate limiting server (migration 003). | `tests/uji_idempotensi.sh`. |
| 12 | 2026-11-14 | **Tahap 6 – Login & otorisasi** | Allowlist email, session aman, batas percobaan login, halaman login. | `tests/uji_auth.sh` + uji browser. |
| 13 | 2026-11-14 s.d. 2026-11-15 | **Tahap 7 – Dashboard admin & teknisi** | AI menjelaskan kebutuhan migration lebih dulu, pemilik project memilih opsinya; lalu migration 004, verifikasi, penugasan, tugas teknisi, bukti terlindungi. | `tests/uji_dashboard.sh` + uji browser. |
| 14 | 2026-11-15 | **Tanya jawab password admin** | AI menjelaskan bahwa password tidak dapat dilihat (hanya hash bcrypt) dan memberi langkah reset melalui hash baru. | – |
| 15 | 2026-11-17 | **Tahap 8 – Pembersihan** | Menghapus data dummy & direktori pengguna, file tak terpakai, menambah favicon, menyeragamkan warna CSS ke token. | Regresi seluruh suite. |
| 16 | 2026-11-17 | **Tahap 9 – Final testing & dokumentasi** | Uji end-to-end browser, uji keamanan & database, uji UI 3 ukuran layar, header keamanan, dan finalisasi dokumentasi. | Hasil lengkap di `docs/TEST_MATRIX.md`. |
| 17 | 2026-12-15 | **Modul 14 – Testing, Lighthouse, Deployment & CI** | Membantu penyusunan `TEST_PLAN.md` (14 TC), diagnosis & perbaikan 4 temuan Lighthouse (`index.html`, `logo-ubt-104.webp`, `.htaccess`), ekspor SQL UTF-8 bersih & paket deploy InfinityFree, serta penyusunan `.github/workflows/php-ci.yml`. | Seluruh 14 TC diuji langsung di Postman & Chrome DevTools; audit Lighthouse ulang di Incognito (`85 → 99`, CLS `0`); verifikasi online di `http://siperka-ubt.infinityfreeapp.com/` + `php -l` 39 file (0 error). |
| 18 | 2026-12-15 | **Modul 15 – Code Review, Finalisasi Dokumentasi & RC** | Membantu checklist *Definition of Done*, *code review* konsistensi optimasi pada 4 halaman HTML lainnya (`CR-01`, `CR-02`), pelengkapan 13 komponen `Readme.MD`, refactor duplikasi kode, dan penyusunan *release notes* `v1.0.0-rc1`. | Commit perbaikan terverifikasi (`git show`), seluruh halaman HTTP `200`, dokumentasi direview manual, dan tag `v1.0.0-rc1` dibuat serta diverifikasi di Git. |

Catatan: seluruh pengujian yang mengubah data dijalankan AI pada database uji. Perubahan pada database asli hanya berupa penerapan migration 001–004 dan seed awal pada tahap terkait, masing-masing setelah backup dan uji coba pada salinan; selebihnya database asli hanya dibaca (pemeriksaan struktur & konsistensi). Sesuaikan pengungkapan penggunaan AI ini dengan kebijakan mata kuliah.
