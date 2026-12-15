-- =====================================================================
-- SIPERKA UBT - Migration 002: sequence kode inventaris
-- ---------------------------------------------------------------------
-- Masalah : kode dihitung dari MAX(kode di tabel alat) + 1, sehingga kode
--           tertinggi yang pernah dihapus akan diterbitkan ulang.
-- Solusi  : tabel `urutan_kode` menyimpan nomor TERAKHIR yang pernah
--           diterbitkan. Nomor hanya bertambah, tidak pernah turun, dan
--           tidak bergantung pada isi tabel alat (DELETE tidak memengaruhinya).
--
-- Jalankan setelah migration 001:
--   mysql -uroot pemweb_obe < database/migrations/2026_11_14_002_urutan_kode_inventaris.sql
--
-- Sifat : idempotent, non-destruktif (tanpa DROP/TRUNCATE/DELETE),
--         data tabel alat tidak diubah sama sekali.
-- =====================================================================

CREATE TABLE IF NOT EXISTS urutan_kode (
    nama           VARCHAR(30) NOT NULL COMMENT 'Nama sequence, mis. alat_inventaris',
    nilai_terakhir INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'Nomor terakhir yang sudah diterbitkan',
    updated_at     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (nama)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Nilai awal = nomor tertinggi yang terbukti pernah diterbitkan:
--   a) angka terbesar dari kode INV-<angka> yang masih ada di tabel alat;
--   b) 10 bila data seed (INV-001..INV-010) pernah dimasukkan - seluruh
--      kode seed dianggap sudah diterbitkan walaupun sebagian sudah dihapus
--      (contoh: INV-010 di database pemweb_obe).
-- GREATEST(...) memastikan nilai yang sudah ada tidak pernah diturunkan.
INSERT INTO urutan_kode (nama, nilai_terakhir)
SELECT 'alat_inventaris', 0 FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM urutan_kode WHERE nama = 'alat_inventaris');

UPDATE urutan_kode
SET nilai_terakhir = GREATEST(
        nilai_terakhir,
        (SELECT COALESCE(MAX(CAST(SUBSTRING(kode_inventaris, 5) AS UNSIGNED)), 0)
           FROM alat WHERE kode_inventaris REGEXP '^INV-[0-9]+$'),
        IF((SELECT COUNT(*) FROM alat WHERE kode_inventaris IN
              ('INV-001','INV-002','INV-003','INV-004','INV-005',
               'INV-006','INV-007','INV-008','INV-009','INV-010')) > 0, 10, 0)
    )
WHERE nama = 'alat_inventaris';

SELECT nama, nilai_terakhir, CONCAT('INV-', LPAD(nilai_terakhir + 1, 3, '0')) AS kode_berikutnya
FROM urutan_kode WHERE nama = 'alat_inventaris';
