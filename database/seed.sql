-- =====================================================================
-- SIPERKA UBT - Seed data awal
-- ---------------------------------------------------------------------
--   mysql -uroot pemweb_obe < database/seed.sql
--
-- Aman dijalankan berulang (idempotent) dan TIDAK menimpa data yang ada:
--   * Kunci alami alat  : alat.kode_inventaris (UNIQUE)
--   * Kunci alami keahlian : keahlian.nama (UNIQUE)
--   * Hanya baris yang belum ada yang di-insert (NOT EXISTS); baris yang
--     sudah ada TIDAK di-update, jadi nama/jumlah/kondisi yang sudah
--     diubah lewat aplikasi tetap dipertahankan.
--
-- Sumber data inventaris: array `inventaris` (10 item) pada versi lama
-- js/inventaris.js (commit 8efa7c6), sebelum halaman beralih ke API.
--
-- Sequence kode (tabel urutan_kode, migration 002):
--   * Kode seed yang nomornya <= nomor terakhir yang sudah diterbitkan
--     TIDAK dimasukkan/diadopsi lagi. Contoh: INV-010 yang sudah dihapus di
--     database berjalan tidak akan muncul kembali saat seed diulang.
--   * Setelah seed, sequence dinaikkan minimal ke kode tertinggi yang ada.
-- =====================================================================

START TRANSACTION;

-- ---------------------------------------------------------------------
-- 1. Master keahlian teknisi
-- ---------------------------------------------------------------------
-- NOT EXISTS: hanya baris yang belum ada yang di-insert, sehingga
-- eksekusi ulang tidak "menghabiskan" nomor AUTO_INCREMENT.
INSERT INTO keahlian (nama, deskripsi)
SELECT s.nama, s.deskripsi FROM (
    SELECT 1 AS urut, 'Kelistrikan' AS nama, 'Instalasi listrik, penerangan, stopkontak, panel' AS deskripsi
    UNION ALL SELECT 2, 'Jaringan', 'Router, switch, kabel LAN, Wi-Fi'
    UNION ALL SELECT 3, 'AC',       'Pendingin ruangan (AC split/central)'
    UNION ALL SELECT 4, 'Komputer', 'PC, laptop, proyektor, perangkat elektronik'
    UNION ALL SELECT 5, 'Plumbing', 'Saluran air, toilet, wastafel, dispenser'
) s
WHERE NOT EXISTS (SELECT 1 FROM keahlian k WHERE k.nama = s.nama)
ORDER BY s.urut;

-- ---------------------------------------------------------------------
-- 2. Katalog inventaris (10 item)
-- ---------------------------------------------------------------------
CREATE TEMPORARY TABLE IF NOT EXISTS tmp_seed_alat (
    kode_inventaris VARCHAR(20)  NOT NULL PRIMARY KEY,
    nama            VARCHAR(120) NOT NULL,
    kategori        VARCHAR(20)  NOT NULL,
    jumlah          INT UNSIGNED NOT NULL,
    kondisi         VARCHAR(20)  NOT NULL,
    lokasi          VARCHAR(150) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO tmp_seed_alat VALUES
    ('INV-001', 'AC Split Daikin 2 PK',     'Elektronik',  6,  'Baik',      'Gedung Kuliah Bersama'),
    ('INV-002', 'Proyektor LCD Epson',      'Elektronik',  4,  'Perlu Cek', 'Gedung SBSN'),
    ('INV-003', 'PC Desktop Lab Komputer',  'Komputer',    25, 'Baik',      'Gedung Fakultas Teknik'),
    ('INV-004', 'Router Wi-Fi MikroTik',    'Jaringan',    5,  'Baik',      'Gedung UPT TIK'),
    ('INV-005', 'Kursi Kuliah Lipat',       'Furnitur',    40, 'Perlu Cek', 'Gedung Kuliah Bersama'),
    ('INV-006', 'Lampu LED Koridor 18W',    'Kelistrikan', 12, 'Perlu Cek', 'Gedung Rektorat'),
    ('INV-007', 'Switch Hub Cisco 24 Port', 'Jaringan',    3,  'Baik',      'Gedung SBSN'),
    ('INV-008', 'Papan Tulis Whiteboard',   'Furnitur',    8,  'Baik',      'Gedung Fakultas Teknik'),
    ('INV-009', 'Stopkontak Kabel Roll',    'Kelistrikan', 15, 'Baik',      'Gedung Fakultas Teknik'),
    ('INV-010', 'Dispenser Air Galon',      'Sanitasi',    2,  'Perlu Cek', 'Gedung Rektorat')
ON DUPLICATE KEY UPDATE kode_inventaris = kode_inventaris;

-- Baris sequence wajib ada (gagal di sini = migration 002 belum dijalankan).
INSERT INTO urutan_kode (nama, nilai_terakhir)
SELECT 'alat_inventaris', 0 FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM urutan_kode WHERE nama = 'alat_inventaris');

-- Nomor terakhir yang sudah diterbitkan; dikunci sampai COMMIT agar tidak
-- bentrok dengan penerbitan kode oleh API yang berjalan bersamaan.
SET @seq_terbit = (SELECT nilai_terakhir FROM urutan_kode WHERE nama = 'alat_inventaris' FOR UPDATE);

-- 2a. Adopsi: baris lama tanpa kode yang merupakan item seed yang sama
--     (lokasi sama, nama diawali nama seed - mis. "AC Split Daikin 2 PK
--     (Diperbaiki)") diberi kode, tanpa mengubah kolom lain.
--     Hanya baris dengan id terkecil per kode yang diadopsi.
UPDATE alat a
JOIN (
    SELECT t.kode_inventaris, MIN(x.id) AS alat_id
    FROM tmp_seed_alat t
    JOIN alat x
      ON x.kode_inventaris IS NULL
     AND x.lokasi = t.lokasi
     AND x.nama LIKE CONCAT(t.nama, '%')
    WHERE NOT EXISTS (SELECT 1 FROM alat y WHERE y.kode_inventaris = t.kode_inventaris)
      AND CAST(SUBSTRING(t.kode_inventaris, 5) AS UNSIGNED) > @seq_terbit
    GROUP BY t.kode_inventaris
) m ON m.alat_id = a.id
SET a.kode_inventaris = m.kode_inventaris,
    a.updated_at      = a.updated_at;  -- cegah ON UPDATE CURRENT_TIMESTAMP menimpa waktu asli

-- 2b. Tambahkan item yang belum ada (urut kode -> id berurutan di DB baru)
INSERT INTO alat (kode_inventaris, nama, kategori, jumlah, kondisi, lokasi)
SELECT t.kode_inventaris, t.nama, t.kategori, t.jumlah, t.kondisi, t.lokasi
FROM tmp_seed_alat t
WHERE NOT EXISTS (SELECT 1 FROM alat y WHERE y.kode_inventaris = t.kode_inventaris)
  AND CAST(SUBSTRING(t.kode_inventaris, 5) AS UNSIGNED) > @seq_terbit
ORDER BY t.kode_inventaris;

-- 2c. Sequence minimal = kode INV tertinggi yang ada (tidak pernah diturunkan)
UPDATE urutan_kode
SET nilai_terakhir = GREATEST(
        nilai_terakhir,
        (SELECT COALESCE(MAX(CAST(SUBSTRING(kode_inventaris, 5) AS UNSIGNED)), 0)
           FROM alat WHERE kode_inventaris REGEXP '^INV-[0-9]+$'))
WHERE nama = 'alat_inventaris';

DROP TEMPORARY TABLE IF EXISTS tmp_seed_alat;

COMMIT;
