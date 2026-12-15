-- =====================================================================
-- SIPERKA UBT - Struktur Database Final (Tahap 2)
-- Target  : MySQL 5.7+ / MariaDB 10.3+ (InnoDB, utf8mb4)
-- ---------------------------------------------------------------------
-- File ini untuk INSTALASI BARU dan aman dijalankan ulang:
--   * CREATE TABLE IF NOT EXISTS -> tabel yang sudah ada tidak disentuh
--   * Trigger dibuat ulang (DROP TRIGGER IF EXISTS + CREATE)
--   * Tidak ada DROP TABLE / TRUNCATE / DELETE
--
-- Database LAMA diperbarui dengan migration berurutan:
--   database/migrations/2026_11_04_001_struktur_final.sql   (Tahap 1 -> Tahap 2)
--   database/migrations/2026_11_14_002_urutan_kode_inventaris.sql (sequence kode)
--   database/migrations/2026_11_15_003_idempotensi_dan_batas_laju.sql (anti-duplikat & rate limit)
--   database/migrations/2026_11_14_004_dashboard_penugasan.sql (catatan pengerjaan & 1 penugasan aktif)
-- Urutan migration mengikuti NOMOR (001, 002, 003, 004), bukan tanggal di nama file.
-- Data awal (katalog inventaris + master keahlian):
--   database/seed.sql   (jalankan SETELAH schema/migration)
--
-- Cara pakai (instalasi baru):
--   mysql -uroot < database/schema.sql
--   mysql -uroot pemweb_obe < database/seed.sql
--
-- Dokumentasi: database/ERD.md dan database/DATA_DICTIONARY.md
-- =====================================================================

CREATE DATABASE IF NOT EXISTS pemweb_obe CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE pemweb_obe;

-- ---------------------------------------------------------------------
-- 1. users : akun INTERNAL (Admin/Sarpras dan Teknisi).
--    Pelapor (mahasiswa/dosen/staf) TIDAK memerlukan akun.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS users (
    id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    nama          VARCHAR(100) NOT NULL,
    nomor_induk   VARCHAR(30) NULL DEFAULT NULL COMMENT 'NIP/NIK pegawai (opsional)',
    email         VARCHAR(190) NOT NULL COMMENT 'Email login; pembatasan domain UBT di lapisan autentikasi',
    password_hash VARCHAR(255) NOT NULL COMMENT 'Hasil password_hash() PHP, bukan password asli',
    role          ENUM('admin', 'teknisi') NOT NULL DEFAULT 'teknisi',
    status_akun   ENUM('aktif', 'nonaktif') NOT NULL DEFAULT 'aktif',
    created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_users_email (email),
    UNIQUE KEY uq_users_nomor_induk (nomor_induk),
    KEY idx_users_role_status (role, status_akun)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 2. alat : katalog inventaris fasilitas kampus (halaman inventaris + CRUD)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS alat (
    id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    kode_inventaris VARCHAR(20) NULL DEFAULT NULL COMMENT 'Kode aset unik, contoh INV-001',
    nama            VARCHAR(120) NOT NULL,
    kategori        ENUM('Elektronik', 'Komputer', 'Jaringan', 'Furnitur', 'Kelistrikan', 'Sanitasi') NOT NULL,
    jumlah          INT UNSIGNED NOT NULL DEFAULT 0,
    kondisi         ENUM('Baik', 'Perlu Cek', 'Rusak') NOT NULL DEFAULT 'Baik',
    lokasi          VARCHAR(150) NOT NULL,
    created_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_alat_kode_inventaris (kode_inventaris),
    KEY idx_alat_kategori (kategori)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 2a. urutan_kode : sequence nomor kode yang SUDAH diterbitkan.
--     Kode alat = 'INV-' + LPAD(nilai_terakhir + 1, 3, '0'). Nomor hanya
--     naik (UPDATE ... LAST_INSERT_ID(nilai_terakhir + 1) dengan row lock),
--     tidak bergantung pada isi tabel alat, sehingga kode alat yang
--     dihapus tidak pernah diterbitkan ulang.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS urutan_kode (
    nama           VARCHAR(30) NOT NULL COMMENT 'Nama sequence, mis. alat_inventaris',
    nilai_terakhir INT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'Nomor terakhir yang sudah diterbitkan',
    updated_at     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (nama)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Baris sequence wajib ada; dijalankan ulang tidak menurunkan nilainya.
INSERT INTO urutan_kode (nama, nilai_terakhir)
SELECT 'alat_inventaris', 0 FROM DUAL
WHERE NOT EXISTS (SELECT 1 FROM urutan_kode WHERE nama = 'alat_inventaris');

-- ---------------------------------------------------------------------
-- 3. laporan_kerusakan : satu baris = satu laporan dari formulir publik.
--    Nama kolom mengikuti atribut name="" pada formulir index.html.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS laporan_kerusakan (
    id                 BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    alat_id            BIGINT UNSIGNED NULL DEFAULT NULL COMMENT 'Opsional: ditautkan admin ke katalog alat saat verifikasi',
    nama_pelapor       VARCHAR(100) NOT NULL,
    identitas_nomor    VARCHAR(30) NOT NULL COMMENT 'NPM mahasiswa atau NIP pegawai',
    email_pelapor      VARCHAR(190) NOT NULL,
    kategori_fasilitas ENUM('kelistrikan', 'elektronik', 'furnitur', 'sanitasi', 'jaringan') NOT NULL,
    tingkat_urgensi    ENUM('rendah', 'sedang', 'tinggi') NOT NULL,
    jumlah_fasilitas   SMALLINT UNSIGNED NOT NULL DEFAULT 1 COMMENT 'Jumlah unit rusak, minimal 1',
    lokasi_gedung      VARCHAR(150) NOT NULL,
    tanggal_ditemukan  DATE NOT NULL,
    bukti_kerusakan    VARCHAR(255) NULL DEFAULT NULL COMMENT 'Path relatif file foto/video bukti',
    deskripsi_laporan  TEXT NOT NULL,
    status             ENUM('Menunggu Verifikasi', 'Diverifikasi', 'Ditolak', 'Ditugaskan', 'Dalam Perbaikan', 'Selesai') NOT NULL DEFAULT 'Menunggu Verifikasi',
    diverifikasi_oleh  BIGINT UNSIGNED NULL DEFAULT NULL COMMENT 'users.id ber-role admin',
    diverifikasi_pada  DATETIME NULL DEFAULT NULL,
    catatan_verifikasi TEXT NULL,
    created_at         TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT 'Tanggal laporan dikirim',
    updated_at         TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY fk_laporan_alat (alat_id),
    KEY idx_laporan_status (status),
    KEY idx_laporan_kategori (kategori_fasilitas),
    KEY idx_laporan_created (created_at),
    KEY fk_laporan_verifikator (diverifikasi_oleh),
    CONSTRAINT fk_laporan_alat FOREIGN KEY (alat_id) REFERENCES alat (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_laporan_verifikator FOREIGN KEY (diverifikasi_oleh) REFERENCES users (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 3a. idempotensi_laporan : mencegah laporan ganda saat pengiriman diulang
--     (header Idempotency-Key). Key mentah tidak disimpan, hanya SHA-256-nya.
--     PRIMARY KEY membuat request bersamaan dengan key sama mengantre.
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
-- 3b. batas_laju : penghitung rate limiting formulir publik (fixed window).
--     kunci_hash = HMAC-SHA256(rahasia server, kebijakan|sumber): IP mentah
--     tidak disimpan. Baris kedaluwarsa dibersihkan otomatis oleh aplikasi.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS batas_laju (
    kunci_hash    CHAR(64) NOT NULL COMMENT 'HMAC-SHA256(kebijakan|sumber); bukan IP mentah',
    jendela_mulai INT UNSIGNED NOT NULL COMMENT 'Unix time awal jendela',
    jumlah        INT UNSIGNED NOT NULL DEFAULT 0,
    updated_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (kunci_hash, jendela_mulai),
    KEY idx_batas_laju_jendela (jendela_mulai)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 4. keahlian : master tag keahlian teknisi
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS keahlian (
    id         INT UNSIGNED NOT NULL AUTO_INCREMENT,
    nama       VARCHAR(50) NOT NULL,
    deskripsi  VARCHAR(255) NULL DEFAULT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_keahlian_nama (nama)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 5. teknisi_keahlian : tabel penghubung M:N teknisi <-> keahlian
-- ---------------------------------------------------------------------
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

-- ---------------------------------------------------------------------
-- 6. penugasan_teknisi : riwayat penugasan. Mengganti teknisi = baris lama
--    diubah menjadi 'Dibatalkan' lalu baris baru dibuat (riwayat tetap ada).
--    aktif_flag = 1 untuk penugasan aktif (Ditugaskan/Dikerjakan), NULL untuk
--    yang sudah tidak aktif. UNIQUE (laporan_id, aktif_flag) -> maksimal SATU
--    penugasan aktif per laporan; baris NULL (Selesai/Dibatalkan) tidak dibatasi.
--    catatan_penugasan = catatan ADMIN, catatan_pengerjaan = catatan TEKNISI.
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS penugasan_teknisi (
    id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    laporan_id        BIGINT UNSIGNED NOT NULL,
    teknisi_id        BIGINT UNSIGNED NOT NULL COMMENT 'users.id ber-role teknisi',
    ditugaskan_oleh   BIGINT UNSIGNED NOT NULL COMMENT 'users.id ber-role admin',
    ditugaskan_pada   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status_pekerjaan  ENUM('Ditugaskan', 'Dikerjakan', 'Selesai', 'Dibatalkan') NOT NULL DEFAULT 'Ditugaskan',
    catatan_penugasan TEXT NULL,
    catatan_pengerjaan TEXT NULL COMMENT 'Catatan pengerjaan oleh teknisi (bukan catatan admin)',
    aktif_flag        TINYINT(1) GENERATED ALWAYS AS (IF(status_pekerjaan IN ('Ditugaskan', 'Dikerjakan'), 1, NULL)) STORED,
    updated_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_penugasan_aktif (laporan_id, aktif_flag),
    KEY idx_penugasan_teknisi_status (teknisi_id, status_pekerjaan),
    KEY fk_penugasan_admin (ditugaskan_oleh),
    CONSTRAINT fk_penugasan_laporan FOREIGN KEY (laporan_id) REFERENCES laporan_kerusakan (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_penugasan_teknisi FOREIGN KEY (teknisi_id) REFERENCES users (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_penugasan_admin FOREIGN KEY (ditugaskan_oleh) REFERENCES users (id)
        ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 7. riwayat_status_laporan : log setiap perubahan status laporan
--    status_lama NULL = pengajuan awal; diubah_oleh NULL = dari formulir publik.
-- ---------------------------------------------------------------------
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

-- ---------------------------------------------------------------------
-- 8. Trigger integritas peran & nilai
--    FK hanya menjamin users.id ada; trigger menjamin perannya benar.
-- ---------------------------------------------------------------------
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
