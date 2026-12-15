-- =====================================================================
-- SIPERKA UBT - Migration 004: dashboard & penugasan teknisi (Tahap 7)
-- ---------------------------------------------------------------------
-- A. Kolom penugasan_teknisi.catatan_pengerjaan (TEXT NULL)
--    Catatan yang ditulis TEKNISI selama pengerjaan. Terpisah dari
--    catatan_penugasan yang ditulis ADMIN saat menugaskan.
--
-- B. Satu penugasan aktif per laporan
--    Sebelumnya: UNIQUE uq_penugasan_aktif (laporan_id, teknisi_id, aktif_flag)
--      -> hanya mencegah teknisi yang SAMA aktif ganda; dua teknisi berbeda
--         masih bisa aktif bersamaan pada satu laporan.
--    Sesudahnya: UNIQUE uq_penugasan_aktif (laporan_id, aktif_flag)
--    aktif_flag adalah generated column STORED:
--         IF(status_pekerjaan IN ('Ditugaskan','Dikerjakan'), 1, NULL)
--      -> penugasan aktif bernilai 1 (maksimal satu per laporan);
--         penugasan Selesai / Dibatalkan bernilai NULL, dan InnoDB mengizinkan
--         NULL berulang pada UNIQUE, sehingga riwayat penugasan yang sudah
--         tidak aktif tetap dapat disimpan dalam jumlah berapa pun.
--
-- Jalankan setelah migration 003:
--   mysql -uroot pemweb_obe < database/migrations/2026_11_14_004_dashboard_penugasan.sql
--
-- Sifat : idempotent (aman dijalankan berulang), non-destruktif
--         (tanpa DROP TABLE/TRUNCATE/DELETE; data tidak diubah).
--         Bila ada laporan yang sudah memiliki >1 penugasan aktif, ALTER B
--         gagal dengan error 1062 dan struktur tabel TIDAK berubah (ALTER
--         bersifat atomik). Daftar laporan bermasalah ditampilkan di bawah.
-- Kompatibel MySQL 5.7 (tanpa ADD COLUMN IF NOT EXISTS).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Pemeriksaan awal (hanya menampilkan informasi)
-- ---------------------------------------------------------------------
SELECT column_name AS kolom, generation_expression AS ekspresi, is_nullable AS boleh_null
FROM information_schema.columns
WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi' AND column_name = 'aktif_flag';

SELECT laporan_id AS laporan_dengan_penugasan_aktif_ganda, COUNT(*) AS jumlah_aktif
FROM penugasan_teknisi
WHERE aktif_flag = 1
GROUP BY laporan_id
HAVING COUNT(*) > 1;

-- ---------------------------------------------------------------------
-- A. catatan_pengerjaan
-- ---------------------------------------------------------------------
SET @siperka_ada_kolom = (
    SELECT COUNT(*) FROM information_schema.columns
    WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi' AND column_name = 'catatan_pengerjaan'
);
SET @siperka_sql = IF(@siperka_ada_kolom = 0,
    'ALTER TABLE penugasan_teknisi ADD COLUMN catatan_pengerjaan TEXT NULL COMMENT ''Catatan pengerjaan oleh teknisi (bukan catatan admin)'' AFTER catatan_penugasan',
    'DO 0');
PREPARE siperka_stmt FROM @siperka_sql;
EXECUTE siperka_stmt;
DEALLOCATE PREPARE siperka_stmt;

-- ---------------------------------------------------------------------
-- B. UNIQUE satu penugasan aktif per laporan
--    DROP + ADD dalam SATU ALTER: FK fk_penugasan_laporan selalu memiliki
--    index berawalan laporan_id, dan perubahan berlaku seluruhnya atau tidak sama sekali.
-- ---------------------------------------------------------------------
SET @siperka_kolom_idx = (
    SELECT GROUP_CONCAT(column_name ORDER BY seq_in_index)
    FROM information_schema.statistics
    WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi' AND index_name = 'uq_penugasan_aktif'
);
SET @siperka_sql = CASE
    WHEN @siperka_kolom_idx = 'laporan_id,aktif_flag' THEN 'DO 0'
    WHEN @siperka_kolom_idx IS NULL THEN
        'ALTER TABLE penugasan_teknisi ADD UNIQUE KEY uq_penugasan_aktif (laporan_id, aktif_flag)'
    ELSE
        'ALTER TABLE penugasan_teknisi DROP INDEX uq_penugasan_aktif, ADD UNIQUE KEY uq_penugasan_aktif (laporan_id, aktif_flag)'
END;
PREPARE siperka_stmt FROM @siperka_sql;
EXECUTE siperka_stmt;
DEALLOCATE PREPARE siperka_stmt;

SET @siperka_ada_kolom = NULL;
SET @siperka_kolom_idx = NULL;
SET @siperka_sql = NULL;

-- ---------------------------------------------------------------------
-- Hasil
-- ---------------------------------------------------------------------
SELECT
    (SELECT COUNT(*) FROM information_schema.columns
      WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi'
        AND column_name = 'catatan_pengerjaan' AND data_type = 'text' AND is_nullable = 'YES') AS kolom_catatan_pengerjaan,
    (SELECT GROUP_CONCAT(column_name ORDER BY seq_in_index) FROM information_schema.statistics
      WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi'
        AND index_name = 'uq_penugasan_aktif' AND non_unique = 0) AS uq_penugasan_aktif,
    (SELECT COUNT(*) FROM penugasan_teknisi) AS jumlah_penugasan;
