# Test Plan & Hasil Pengujian — SIPERKA UBT (`pemweb-obe`)

- **Aplikasi:** SIPERKA UBT (Sistem Pelaporan Kerusakan Fasilitas Kampus)
- **Baseline Lokal:** Laragon 5 (Apache 2.4, PHP 8.4, MySQL 5.7) — `http://localhost/pemweb-obe/`
- **Alat Uji:** Postman (API Testing) & Chrome DevTools (UI, Responsive 320px, Lighthouse)
- **URL Staging/Production:** `http://siperka-ubt.infinityfreeapp.com/`
- **Tanggal Uji:** 2026-12-15
- **Penguji:** Rizki Ramadhan

## 1. Fitur Utama & Risiko

| Kode | Fitur Utama | Pengguna | Risiko Jika Gagal | Prioritas |
| :--- | :--- | :--- | :--- | :---: |
| F1 | Login & sesi petugas | Admin, Teknisi | Akun dibobol, enumerasi email, sesi dicuri | Tinggi |
| F2 | Pembatasan role (RBAC) | Admin, Teknisi | Teknisi/publik dapat mengubah/menghapus data admin | Tinggi |
| F3 | CRUD inventaris (`alat`) | Admin | Data inventaris rusak/hilang, kode inventaris ganda | Tinggi |
| F4 | Formulir laporan kerusakan publik | Publik | Laporan ganda, data tidak valid masuk database | Tinggi |
| F5 | Verifikasi & alur status laporan | Admin | Status laporan tidak konsisten, laporan terlewat | Sedang |
| F6 | Katalog publik, API error & tampilan responsif | Publik | Pesan error membocorkan detail server, layout rusak di HP | Sedang |

## 2. Lingkup Uji

- **Diuji:** authentication, role, CRUD, validation, empty state, API error, error dependency (database), responsive flow.
- **Jenis uji:** functional/integration test via Postman (API) dan manual test via browser (UI).
- **Tidak diuji pada modul ini:** load/stress test, uji penetrasi lanjutan.
- **Kriteria lulus:** Actual Result sama dengan Expected Result (status code + isi respons/tampilan).

## 3. Daftar 12 Test Case Utama

| ID | Fitur | Kategori | Skenario Uji & Endpoint / Halaman | Expected Result | Actual Result (Lokal) | Actual Result (Production) | Status | Bukti SS |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :---: | :--- |
| **TC-01** | F1 | Authentication (Valid) | Login admin valid via `POST /api/login.php` (Postman) | HTTP `200 OK`, JSON memuat `data.role: "admin"` & `csrf_token`, cookie `SIPERKA_SESI` berflag `HttpOnly; SameSite=Strict` | `200 OK`, `data.role: "admin"`, `csrf_token` diterima, cookie `SIPERKA_SESI` HttpOnly | Login admin via `login.html` berhasil masuk Dashboard Admin | LULUS | `02_tc01_login_valid.png` |
| **TC-02** | F1 | Authentication (Invalid) | Login dengan password salah via `POST /api/login.php` (Postman) | HTTP `401 Unauthorized`, pesan generik `"Email atau password salah."` | `401 Unauthorized`, pesan generik `"Email atau password salah."` | Ditolak dengan pesan generik yang sama | LULUS | `03_tc02_login_gagal.png` |
| **TC-03** | F2 | Role / Authorization | Akses `DELETE /api/alats.php?id=1` tanpa sesi (atau dengan role non-admin) | Tanpa sesi: `401 Unauthorized`; role non-admin: `403 Forbidden` | Tanpa sesi: `401`; sesi teknisi: `403 Forbidden`, data tidak terhapus | Proteksi RBAC & sesi aktif di server production | LULUS | `04_tc03_role_rbac.png` |
| **TC-04** | F3 | CRUD (Create) | Admin menambah data inventaris valid via `POST /api/alats.php` | HTTP `201 Created`, data tersimpan, `kode_inventaris` terbit otomatis (`INV-XXX`) | `201 Created`, `id: 11`, `kode_inventaris: "INV-012"` terbit otomatis | Katalog inventaris terhubung ke MySQL production (`if0_43699211_siperka`) | LULUS | `05_tc04_crud_create.png` |
| **TC-05** | F3 | Input Validation | Admin mengirim `POST /api/alats.php` dengan `nama` kosong & `jumlah` negatif | HTTP `422 Unprocessable Entity`, JSON memuat `"error"` & `"details"` per field | `422 Unprocessable Entity`, `"details"` memuat pesan error `nama` & `jumlah` | Validasi server PHP aktif identik dengan lokal | LULUS | `06_tc05_validasi_422.png` |
| **TC-06** | F3 | CRUD (Update & Delete) | Admin mengubah data alat uji (`PATCH /api/alats.php?id=11`) lalu menghapusnya (`DELETE /api/alats.php?id=11`) | PATCH: `200 OK` (data terbarui); DELETE: `204 No Content` | PATCH `id=11`: `200 OK` (`jumlah: 5`, `kondisi: "Perlu Cek"`); DELETE `id=11`: `204 No Content` | CRUD admin berjalan stabil di production | LULUS | `07_tc06_crud_update_delete.png` |
| **TC-07** | F4 | Laporan Publik & Idempotensi | Kirim laporan valid via `POST /api/laporan.php` 2 kali dengan `Idempotency-Key` sama | Kirim 1: `201 Created`; Kirim 2: `201 Created` dengan ID sama + header `Idempotent-Replayed: true` | Kirim 1 & 2: `201 Created` dengan `id: 1` sama + header `Idempotent-Replayed: true` | Endpoint laporan publik aktif di production | LULUS | `08_tc07_laporan_publik.png` |
| **TC-08** | F5 | Workflow Verifikasi | Admin memverifikasi laporan uji via `POST /api/verifikasi.php?id=2` | HTTP `200 OK`, status berubah dari `Menunggu Verifikasi` menjadi `Diverifikasi` | `200 OK`, laporan `id: 2` berubah status menjadi `"Diverifikasi"` | Dashboard & alur verifikasi admin aktif di production | LULUS | `09_tc08_workflow_laporan.png` |
| **TC-09** | F6 | Empty State | Pencarian kata kunci tidak cocok (`zzz999`) pada `inventaris.html` di browser | Menampilkan pesan data kosong (*empty state*), layout rapi, Console tanpa error | Pesan *empty state* tampil rapi saat pencarian `zzz999`, Console tanpa error JS | Katalog & fitur cari di `inventaris.html` berjalan normal | LULUS | `10_tc09_empty_state.png` |
| **TC-10** | F6 | API Error Handling | Akses `GET /api/tidak-ada` dan `DELETE /api/health.php` | `404 Not Found` (JSON) dan `405 Method Not Allowed` (JSON + header `Allow: GET`) | `404 Not Found` (JSON) dan `405 Method Not Allowed` + header `Allow: GET` | `/api/tidak-ada` mengembalikan JSON `{"error":"Endpoint tidak ditemukan"}` | LULUS | `11_tc10_api_error.png` |
| **TC-11** | F6 | Error Dependency / DB | Simulasi koneksi DB gagal (`DB_NAME` salah) lalu akses `GET /api/alats.php` | HTTP `500`, JSON generik `{"error":"Terjadi kesalahan pada server...","ref":"..."}` tanpa stack trace | `500 Internal Server Error`, JSON generik + `ref`, tanpa stack trace/SQLSTATE | `display_errors=0` terkunci di `api/helpers.php`, `.env` diblokir (`ERR_EMPTY_RESPONSE`) | LULUS | `12_tc11_db_error_500.png` |
| **TC-12** | F6 | Responsive Flow (320px) | Membuka `index.html` pada lebar layar `320px` di DevTools | Tidak ada *horizontal scroll* (`document.documentElement.scrollWidth <= window.innerWidth` = `true`) | Layout `320px` rapi, `scrollWidth <= innerWidth` = `true` (tanpa horizontal scroll) | Tampilan beranda responsif identik di production | LULUS | `13_tc12_responsive_320px.png` |
| **TC-13** | F4 | Negative Test — Idempotency Conflict | Kirim `POST /api/laporan.php` dengan `Idempotency-Key` sama (`uji-modul14-idempotensi-001`) tetapi isi payload diubah | HTTP `409 Conflict`, pesan penolakan kunci dipakai untuk isi berbeda | `409 Conflict`, laporan tidak dibuat ulang & payload berbeda ditolak | Logika idempotensi identik di production | LULUS | `28_latihan1_tc13_conflict_409.png` |
| **TC-14** | F4 | Negative Test — Invalid Date & Short Desc | Kirim `POST /api/laporan.php` dengan `tanggal_ditemukan` masa depan (`2099-01-01`) & `deskripsi_laporan` < 10 karakter (`"Rusak"`) | HTTP `422 Unprocessable Entity`, JSON `"details"` menolak `tanggal_ditemukan` & `deskripsi_laporan` | `422 Unprocessable Entity`, `"details"` menampilkan pesan error kedua field | Validasi server PHP aktif identik di production | LULUS | `29_latihan1_tc14_invalid_date_422.png` |