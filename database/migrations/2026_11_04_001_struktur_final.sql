-- =====================================================================
-- SIPERKA UBT - Migration 001: struktur Tahap 1 -> struktur final Tahap 2
-- ---------------------------------------------------------------------
-- Jalankan pada database yang SUDAH ADA (data dipertahankan):
--   mysql -uroot pemweb_obe < database/migrations/2026_11_04_001_struktur_final.sql
--
-- Sifat migration:
--   * Idempotent : aman dijalankan berulang (cek information_schema).
--   * Non-destruktif : tanpa DROP TABLE / TRUNCATE / DELETE.
--     Satu-satunya kolom yang dibuang adalah laporan_kerusakan.user_id,
--     dan itu HANYA dilakukan bila tabel laporan masih kosong (lihat guard).
--   * Guard dijalankan lebih dulu; bila gagal, migration berhenti sebelum
--     ada perubahan struktur (DDL MySQL auto-commit, tidak bisa di-rollback).
--
-- WAJIB backup sebelum menjalankan:
--   mysqldump -uroot --single-transaction --routines --triggers --databases pemweb_obe > backup.sql
-- =====================================================================

-- ---------------------------------------------------------------------
-- Prosedur bantu (dihapus kembali di akhir file)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS _siperka_exec;
DROP PROCEDURE IF EXISTS _siperka_add_column;
DROP PROCEDURE IF EXISTS _siperka_rename_column;
DROP PROCEDURE IF EXISTS _siperka_drop_column;
DROP PROCEDURE IF EXISTS _siperka_add_index;
DROP PROCEDURE IF EXISTS _siperka_rename_index;
DROP PROCEDURE IF EXISTS _siperka_add_fk;
DROP PROCEDURE IF EXISTS _siperka_drop_fk;
DROP PROCEDURE IF EXISTS _siperka_guard;

DELIMITER $$

CREATE PROCEDURE _siperka_exec(IN p_sql TEXT)
BEGIN
    SET @_siperka_sql = p_sql;
    PREPARE _stmt FROM @_siperka_sql;
    EXECUTE _stmt;
    DEALLOCATE PREPARE _stmt;
END$$

CREATE PROCEDURE _siperka_add_column(IN p_tbl VARCHAR(64), IN p_col VARCHAR(64), IN p_def TEXT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema = DATABASE() AND table_name = p_tbl AND column_name = p_col) THEN
        CALL _siperka_exec(CONCAT('ALTER TABLE `', p_tbl, '` ADD COLUMN `', p_col, '` ', p_def));
    END IF;
END$$

CREATE PROCEDURE _siperka_rename_column(IN p_tbl VARCHAR(64), IN p_old VARCHAR(64), IN p_new VARCHAR(64), IN p_def TEXT)
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = DATABASE() AND table_name = p_tbl AND column_name = p_old)
       AND NOT EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = DATABASE() AND table_name = p_tbl AND column_name = p_new) THEN
        CALL _siperka_exec(CONCAT('ALTER TABLE `', p_tbl, '` CHANGE COLUMN `', p_old, '` `', p_new, '` ', p_def));
    END IF;
END$$

CREATE PROCEDURE _siperka_drop_column(IN p_tbl VARCHAR(64), IN p_col VARCHAR(64))
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = DATABASE() AND table_name = p_tbl AND column_name = p_col) THEN
        CALL _siperka_exec(CONCAT('ALTER TABLE `', p_tbl, '` DROP COLUMN `', p_col, '`'));
    END IF;
END$$

CREATE PROCEDURE _siperka_add_index(IN p_tbl VARCHAR(64), IN p_idx VARCHAR(64), IN p_def TEXT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.statistics
                   WHERE table_schema = DATABASE() AND table_name = p_tbl AND index_name = p_idx) THEN
        CALL _siperka_exec(CONCAT('ALTER TABLE `', p_tbl, '` ADD ', p_def));
    END IF;
END$$

CREATE PROCEDURE _siperka_rename_index(IN p_tbl VARCHAR(64), IN p_old VARCHAR(64), IN p_new VARCHAR(64))
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = DATABASE() AND table_name = p_tbl AND index_name = p_old)
       AND NOT EXISTS (SELECT 1 FROM information_schema.statistics
               WHERE table_schema = DATABASE() AND table_name = p_tbl AND index_name = p_new) THEN
        CALL _siperka_exec(CONCAT('ALTER TABLE `', p_tbl, '` RENAME INDEX `', p_old, '` TO `', p_new, '`'));
    END IF;
END$$

CREATE PROCEDURE _siperka_add_fk(IN p_tbl VARCHAR(64), IN p_fk VARCHAR(64), IN p_def TEXT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.referential_constraints
                   WHERE constraint_schema = DATABASE() AND table_name = p_tbl AND constraint_name = p_fk) THEN
        CALL _siperka_exec(CONCAT('ALTER TABLE `', p_tbl, '` ADD CONSTRAINT `', p_fk, '` ', p_def));
    END IF;
END$$

CREATE PROCEDURE _siperka_drop_fk(IN p_tbl VARCHAR(64), IN p_fk VARCHAR(64))
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.referential_constraints
               WHERE constraint_schema = DATABASE() AND table_name = p_tbl AND constraint_name = p_fk) THEN
        CALL _siperka_exec(CONCAT('ALTER TABLE `', p_tbl, '` DROP FOREIGN KEY `', p_fk, '`'));
    END IF;
END$$

-- Guard: hentikan migration bila ada data yang tidak bisa dipetakan otomatis
CREATE PROCEDURE _siperka_guard()
BEGIN
    IF DATABASE() IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Pilih database dulu: mysql -uroot pemweb_obe < migration.sql';
    END IF;

    -- users: role 'pelapor' dihapus dari desain (pelapor tidak punya akun)
    IF (SELECT COUNT(*) FROM users WHERE CAST(role AS CHAR) = 'pelapor') > 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'GUARD: ada users ber-role pelapor; petakan manual sebelum migrasi';
    END IF;

    -- alat: kategori harus termasuk daftar baku
    IF (SELECT COUNT(*) FROM alat
        WHERE CAST(kategori AS CHAR) NOT IN ('Elektronik', 'Komputer', 'Jaringan', 'Furnitur', 'Kelistrikan', 'Sanitasi')) > 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'GUARD: ada alat.kategori di luar daftar baku; seragamkan dulu';
    END IF;

    -- laporan: struktur lama tidak menyimpan identitas pelapor; bila sudah
    -- ada data, kolom wajib baru tidak bisa diisi otomatis -> berhenti.
    IF EXISTS (SELECT 1 FROM information_schema.columns
               WHERE table_schema = DATABASE() AND table_name = 'laporan_kerusakan' AND column_name = 'user_id')
       AND (SELECT COUNT(*) FROM laporan_kerusakan) > 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'GUARD: laporan_kerusakan lama berisi data; perlu pemetaan manual';
    END IF;
END$$

DELIMITER ;

CALL _siperka_guard();

-- =====================================================================
-- A. users
-- =====================================================================
UPDATE users SET created_at = CURRENT_TIMESTAMP WHERE created_at IS NULL;

ALTER TABLE users
    MODIFY COLUMN role ENUM('admin', 'teknisi') NOT NULL DEFAULT 'teknisi',
    MODIFY COLUMN created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    MODIFY COLUMN email VARCHAR(190) NOT NULL COMMENT 'Email login; pembatasan domain UBT di lapisan autentikasi',
    MODIFY COLUMN password_hash VARCHAR(255) NOT NULL COMMENT 'Hasil password_hash() PHP, bukan password asli';

CALL _siperka_add_column('users', 'nomor_induk', "VARCHAR(30) NULL DEFAULT NULL COMMENT 'NIP/NIK pegawai (opsional)' AFTER nama");
CALL _siperka_add_column('users', 'status_akun', "ENUM('aktif', 'nonaktif') NOT NULL DEFAULT 'aktif' AFTER role");
CALL _siperka_add_column('users', 'updated_at', 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP AFTER created_at');

CALL _siperka_rename_index('users', 'email', 'uq_users_email');
CALL _siperka_add_index('users', 'uq_users_nomor_induk', 'UNIQUE KEY uq_users_nomor_induk (nomor_induk)');
CALL _siperka_add_index('users', 'idx_users_role_status', 'KEY idx_users_role_status (role, status_akun)');

-- =====================================================================
-- B. alat  (data lama dipertahankan; kategori dikunci ke daftar baku)
-- =====================================================================
UPDATE alat SET created_at = CURRENT_TIMESTAMP WHERE created_at IS NULL;
UPDATE alat SET updated_at = created_at WHERE updated_at IS NULL;

CALL _siperka_add_column('alat', 'kode_inventaris', "VARCHAR(20) NULL DEFAULT NULL COMMENT 'Kode aset unik, contoh INV-001' AFTER id");

ALTER TABLE alat
    MODIFY COLUMN kategori ENUM('Elektronik', 'Komputer', 'Jaringan', 'Furnitur', 'Kelistrikan', 'Sanitasi') NOT NULL,
    MODIFY COLUMN created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    MODIFY COLUMN updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP;

CALL _siperka_add_index('alat', 'uq_alat_kode_inventaris', 'UNIQUE KEY uq_alat_kode_inventaris (kode_inventaris)');
CALL _siperka_rename_index('alat', 'idx_kategori', 'idx_alat_kategori');
CALL _siperka_add_index('alat', 'idx_alat_kategori', 'KEY idx_alat_kategori (kategori)');

-- =====================================================================
-- C. laporan_kerusakan  (disesuaikan dengan formulir index.html)
-- =====================================================================
-- C.1 Lepas relasi wajib ke akun pelapor (pelapor tidak punya akun)
CALL _siperka_drop_fk('laporan_kerusakan', 'fk_laporan_user');
CALL _siperka_drop_column('laporan_kerusakan', 'user_id');

-- C.2 alat_id menjadi opsional (formulir tidak memilih alat)
CALL _siperka_drop_fk('laporan_kerusakan', 'fk_laporan_alat');
ALTER TABLE laporan_kerusakan
    MODIFY COLUMN alat_id BIGINT UNSIGNED NULL DEFAULT NULL COMMENT 'Opsional: ditautkan admin ke katalog alat saat verifikasi' AFTER id;

-- C.3 Kolom formulir (urutan mengikuti schema.sql)
CALL _siperka_add_column('laporan_kerusakan', 'nama_pelapor', 'VARCHAR(100) NOT NULL AFTER alat_id');
CALL _siperka_add_column('laporan_kerusakan', 'identitas_nomor', "VARCHAR(30) NOT NULL COMMENT 'NPM mahasiswa atau NIP pegawai' AFTER nama_pelapor");
CALL _siperka_add_column('laporan_kerusakan', 'email_pelapor', 'VARCHAR(190) NOT NULL AFTER identitas_nomor');
CALL _siperka_add_column('laporan_kerusakan', 'kategori_fasilitas', "ENUM('kelistrikan', 'elektronik', 'furnitur', 'sanitasi', 'jaringan') NOT NULL AFTER email_pelapor");
ALTER TABLE laporan_kerusakan
    MODIFY COLUMN tingkat_urgensi ENUM('rendah', 'sedang', 'tinggi') NOT NULL AFTER kategori_fasilitas;
CALL _siperka_add_column('laporan_kerusakan', 'jumlah_fasilitas', "SMALLINT UNSIGNED NOT NULL DEFAULT 1 COMMENT 'Jumlah unit rusak, minimal 1' AFTER tingkat_urgensi");
CALL _siperka_add_column('laporan_kerusakan', 'lokasi_gedung', 'VARCHAR(150) NOT NULL AFTER jumlah_fasilitas');
ALTER TABLE laporan_kerusakan
    MODIFY COLUMN tanggal_ditemukan DATE NOT NULL AFTER lokasi_gedung;
CALL _siperka_add_column('laporan_kerusakan', 'bukti_kerusakan', "VARCHAR(255) NULL DEFAULT NULL COMMENT 'Path relatif file foto/video bukti' AFTER tanggal_ditemukan");
CALL _siperka_rename_column('laporan_kerusakan', 'deskripsi', 'deskripsi_laporan', 'TEXT NOT NULL AFTER bukti_kerusakan');
ALTER TABLE laporan_kerusakan
    MODIFY COLUMN deskripsi_laporan TEXT NOT NULL AFTER bukti_kerusakan;

-- C.4 Status baru (expand -> petakan nilai lama -> shrink)
ALTER TABLE laporan_kerusakan
    MODIFY COLUMN status ENUM('Diajukan', 'Diproses', 'Menunggu Verifikasi', 'Diverifikasi', 'Ditolak', 'Ditugaskan', 'Dalam Perbaikan', 'Selesai')
        NOT NULL DEFAULT 'Menunggu Verifikasi' AFTER deskripsi_laporan;
UPDATE laporan_kerusakan SET status = 'Menunggu Verifikasi' WHERE status = 'Diajukan';
UPDATE laporan_kerusakan SET status = 'Dalam Perbaikan'     WHERE status = 'Diproses';
ALTER TABLE laporan_kerusakan
    MODIFY COLUMN status ENUM('Menunggu Verifikasi', 'Diverifikasi', 'Ditolak', 'Ditugaskan', 'Dalam Perbaikan', 'Selesai')
        NOT NULL DEFAULT 'Menunggu Verifikasi' AFTER deskripsi_laporan;

-- C.5 Informasi verifikasi admin
CALL _siperka_add_column('laporan_kerusakan', 'diverifikasi_oleh', "BIGINT UNSIGNED NULL DEFAULT NULL COMMENT 'users.id ber-role admin' AFTER status");
CALL _siperka_add_column('laporan_kerusakan', 'diverifikasi_pada', 'DATETIME NULL DEFAULT NULL AFTER diverifikasi_oleh');
CALL _siperka_add_column('laporan_kerusakan', 'catatan_verifikasi', 'TEXT NULL AFTER diverifikasi_pada');

-- C.6 Timestamp
UPDATE laporan_kerusakan SET created_at = CURRENT_TIMESTAMP WHERE created_at IS NULL;
ALTER TABLE laporan_kerusakan
    MODIFY COLUMN created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT 'Tanggal laporan dikirim' AFTER catatan_verifikasi;
CALL _siperka_add_column('laporan_kerusakan', 'updated_at', 'TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP AFTER created_at');

-- C.7 Index dan relasi
CALL _siperka_add_index('laporan_kerusakan', 'idx_laporan_status', 'KEY idx_laporan_status (status)');
CALL _siperka_add_index('laporan_kerusakan', 'idx_laporan_kategori', 'KEY idx_laporan_kategori (kategori_fasilitas)');
CALL _siperka_add_index('laporan_kerusakan', 'idx_laporan_created', 'KEY idx_laporan_created (created_at)');
CALL _siperka_add_index('laporan_kerusakan', 'fk_laporan_alat', 'KEY fk_laporan_alat (alat_id)');
CALL _siperka_add_index('laporan_kerusakan', 'fk_laporan_verifikator', 'KEY fk_laporan_verifikator (diverifikasi_oleh)');
CALL _siperka_add_fk('laporan_kerusakan', 'fk_laporan_alat',
    'FOREIGN KEY (alat_id) REFERENCES alat (id) ON DELETE RESTRICT ON UPDATE RESTRICT');
CALL _siperka_add_fk('laporan_kerusakan', 'fk_laporan_verifikator',
    'FOREIGN KEY (diverifikasi_oleh) REFERENCES users (id) ON DELETE RESTRICT ON UPDATE RESTRICT');

-- =====================================================================
-- D. Tabel baru (definisi identik dengan schema.sql)
-- =====================================================================
CREATE TABLE IF NOT EXISTS keahlian (
    id         INT UNSIGNED NOT NULL AUTO_INCREMENT,
    nama       VARCHAR(50) NOT NULL,
    deskripsi  VARCHAR(255) NULL DEFAULT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_keahlian_nama (nama)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS teknisi_keahlian (
    teknisi_id  BIGINT UNSIGNED NOT NULL,
    keahlian_id INT UNSIGNED NOT NULL,
    created_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (teknisi_id, keahlian_id),
    KEY fk_tk_keahlian (keahlian_id),
    CONSTRAINT fk_tk_teknisi FOREIGN KEY (teknisi_id) REFERENCES users (id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_tk_keahlian FOREIGN KEY (keahlian_id) REFERENCES keahlian (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS penugasan_teknisi (
    id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    laporan_id        BIGINT UNSIGNED NOT NULL,
    teknisi_id        BIGINT UNSIGNED NOT NULL COMMENT 'users.id ber-role teknisi',
    ditugaskan_oleh   BIGINT UNSIGNED NOT NULL COMMENT 'users.id ber-role admin',
    ditugaskan_pada   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status_pekerjaan  ENUM('Ditugaskan', 'Dikerjakan', 'Selesai', 'Dibatalkan') NOT NULL DEFAULT 'Ditugaskan',
    catatan_penugasan TEXT NULL,
    aktif_flag        TINYINT(1) GENERATED ALWAYS AS (IF(status_pekerjaan IN ('Ditugaskan', 'Dikerjakan'), 1, NULL)) STORED,
    updated_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_penugasan_aktif (laporan_id, teknisi_id, aktif_flag),
    KEY idx_penugasan_teknisi_status (teknisi_id, status_pekerjaan),
    KEY fk_penugasan_admin (ditugaskan_oleh),
    CONSTRAINT fk_penugasan_laporan FOREIGN KEY (laporan_id) REFERENCES laporan_kerusakan (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_penugasan_teknisi FOREIGN KEY (teknisi_id) REFERENCES users (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_penugasan_admin FOREIGN KEY (ditugaskan_oleh) REFERENCES users (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS riwayat_status_laporan (
    id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    laporan_id   BIGINT UNSIGNED NOT NULL,
    penugasan_id BIGINT UNSIGNED NULL DEFAULT NULL COMMENT 'Diisi bila perubahan terkait penugasan teknisi',
    status_lama  ENUM('Menunggu Verifikasi', 'Diverifikasi', 'Ditolak', 'Ditugaskan', 'Dalam Perbaikan', 'Selesai') NULL DEFAULT NULL,
    status_baru  ENUM('Menunggu Verifikasi', 'Diverifikasi', 'Ditolak', 'Ditugaskan', 'Dalam Perbaikan', 'Selesai') NOT NULL,
    diubah_oleh  BIGINT UNSIGNED NULL DEFAULT NULL,
    catatan      TEXT NULL,
    created_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_riwayat_laporan_waktu (laporan_id, created_at),
    KEY fk_riwayat_penugasan (penugasan_id),
    KEY fk_riwayat_user (diubah_oleh),
    CONSTRAINT fk_riwayat_laporan FOREIGN KEY (laporan_id) REFERENCES laporan_kerusakan (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_riwayat_penugasan FOREIGN KEY (penugasan_id) REFERENCES penugasan_teknisi (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_riwayat_user FOREIGN KEY (diubah_oleh) REFERENCES users (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- E. Trigger integritas (identik dengan schema.sql)
-- =====================================================================
DROP TRIGGER IF EXISTS trg_laporan_bi;
DROP TRIGGER IF EXISTS trg_laporan_bu;
DROP TRIGGER IF EXISTS trg_teknisi_keahlian_bi;
DROP TRIGGER IF EXISTS trg_teknisi_keahlian_bu;
DROP TRIGGER IF EXISTS trg_penugasan_bi;
DROP TRIGGER IF EXISTS trg_penugasan_bu;

DELIMITER $$

CREATE TRIGGER trg_laporan_bi BEFORE INSERT ON laporan_kerusakan FOR EACH ROW
BEGIN
    IF NEW.jumlah_fasilitas < 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'jumlah_fasilitas minimal 1';
    END IF;
    IF NEW.diverifikasi_oleh IS NOT NULL
       AND NOT ((SELECT role FROM users WHERE id = NEW.diverifikasi_oleh) <=> 'admin') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'diverifikasi_oleh harus user ber-role admin';
    END IF;
END$$

CREATE TRIGGER trg_laporan_bu BEFORE UPDATE ON laporan_kerusakan FOR EACH ROW
BEGIN
    IF NEW.jumlah_fasilitas < 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'jumlah_fasilitas minimal 1';
    END IF;
    IF NEW.diverifikasi_oleh IS NOT NULL
       AND NOT (NEW.diverifikasi_oleh <=> OLD.diverifikasi_oleh)
       AND NOT ((SELECT role FROM users WHERE id = NEW.diverifikasi_oleh) <=> 'admin') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'diverifikasi_oleh harus user ber-role admin';
    END IF;
END$$

CREATE TRIGGER trg_teknisi_keahlian_bi BEFORE INSERT ON teknisi_keahlian FOR EACH ROW
BEGIN
    IF NOT ((SELECT role FROM users WHERE id = NEW.teknisi_id) <=> 'teknisi') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'teknisi_id harus user ber-role teknisi';
    END IF;
END$$

CREATE TRIGGER trg_teknisi_keahlian_bu BEFORE UPDATE ON teknisi_keahlian FOR EACH ROW
BEGIN
    IF NOT ((SELECT role FROM users WHERE id = NEW.teknisi_id) <=> 'teknisi') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'teknisi_id harus user ber-role teknisi';
    END IF;
END$$

CREATE TRIGGER trg_penugasan_bi BEFORE INSERT ON penugasan_teknisi FOR EACH ROW
BEGIN
    IF NOT ((SELECT CONCAT(role, ':', status_akun) FROM users WHERE id = NEW.teknisi_id) <=> 'teknisi:aktif') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'teknisi_id harus teknisi dengan status akun aktif';
    END IF;
    IF NOT ((SELECT role FROM users WHERE id = NEW.ditugaskan_oleh) <=> 'admin') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'ditugaskan_oleh harus user ber-role admin';
    END IF;
END$$

CREATE TRIGGER trg_penugasan_bu BEFORE UPDATE ON penugasan_teknisi FOR EACH ROW
BEGIN
    IF NOT (NEW.teknisi_id <=> OLD.teknisi_id)
       AND NOT ((SELECT CONCAT(role, ':', status_akun) FROM users WHERE id = NEW.teknisi_id) <=> 'teknisi:aktif') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'teknisi_id harus teknisi dengan status akun aktif';
    END IF;
    IF NOT (NEW.ditugaskan_oleh <=> OLD.ditugaskan_oleh)
       AND NOT ((SELECT role FROM users WHERE id = NEW.ditugaskan_oleh) <=> 'admin') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'ditugaskan_oleh harus user ber-role admin';
    END IF;
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
-- Bersihkan prosedur bantu
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS _siperka_exec;
DROP PROCEDURE IF EXISTS _siperka_add_column;
DROP PROCEDURE IF EXISTS _siperka_rename_column;
DROP PROCEDURE IF EXISTS _siperka_drop_column;
DROP PROCEDURE IF EXISTS _siperka_add_index;
DROP PROCEDURE IF EXISTS _siperka_rename_index;
DROP PROCEDURE IF EXISTS _siperka_add_fk;
DROP PROCEDURE IF EXISTS _siperka_drop_fk;
DROP PROCEDURE IF EXISTS _siperka_guard;
