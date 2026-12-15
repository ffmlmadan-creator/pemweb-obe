-- =====================================================================
-- SIPERKA UBT - Migration 003: idempotensi laporan & rate limiting
-- ---------------------------------------------------------------------
--   mysql -uroot pemweb_obe < database/migrations/2026_11_15_003_idempotensi_dan_batas_laju.sql
--
-- Hanya MENAMBAH dua tabel baru. Tabel & data lama tidak diubah.
-- Idempotent (CREATE TABLE IF NOT EXISTS), tanpa DROP/TRUNCATE/DELETE.
-- =====================================================================

-- ---------------------------------------------------------------------
-- idempotensi_laporan : mencegah laporan ganda ketika pengiriman diulang
-- (mis. respons hilang karena jaringan). Key mentah dari header
-- Idempotency-Key TIDAK disimpan; hanya SHA-256-nya.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS idempotensi_laporan (
    kunci_hash    CHAR(64) NOT NULL COMMENT 'SHA-256 (hex) dari header Idempotency-Key',
    sidik_payload CHAR(64) NOT NULL COMMENT 'SHA-256 isi laporan tervalidasi + isi file bukti',
    laporan_id    BIGINT UNSIGNED NULL DEFAULT NULL COMMENT 'Laporan hasil; NULL hanya selama transaksi berjalan',
    created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (kunci_hash),
    UNIQUE KEY uq_idempotensi_laporan (laporan_id),
    CONSTRAINT fk_idempotensi_laporan FOREIGN KEY (laporan_id) REFERENCES laporan_kerusakan (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- batas_laju : penghitung rate limiting (fixed window).
-- kunci_hash = HMAC-SHA256(rahasia server, kebijakan|sumber), sehingga
-- alamat IP mentah tidak disimpan. Baris lama dibersihkan otomatis.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS batas_laju (
    kunci_hash    CHAR(64) NOT NULL COMMENT 'HMAC-SHA256(kebijakan|sumber); bukan IP mentah',
    jendela_mulai INT UNSIGNED NOT NULL COMMENT 'Unix time awal jendela',
    jumlah        INT UNSIGNED NOT NULL DEFAULT 0,
    updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (kunci_hash, jendela_mulai),
    KEY idx_batas_laju_jendela (jendela_mulai)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
