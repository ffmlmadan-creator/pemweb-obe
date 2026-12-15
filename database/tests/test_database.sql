-- =====================================================================
-- SIPERKA UBT - Uji struktur & relasi database
-- ---------------------------------------------------------------------
--   mysql -uroot -t pemweb_obe < database/tests/test_database.sql
--
-- Mode (opsional, set sebelum menjalankan file ini dalam sesi yang sama):
--   SET @siperka_test_mode = 'struktur';  -- hanya cek struktur, tanpa tulis data
--   (default: 'full' = struktur + uji data)
--
-- KESELAMATAN DATA
--   * Seluruh uji data berjalan dalam SATU transaksi lalu di-ROLLBACK.
--   * Hasil uji disimpan di tabel TEMPORARY ENGINE=MEMORY (non-transaksional)
--     sehingga tetap terbaca setelah ROLLBACK.
--   * Bila skrip terhenti di tengah, koneksi tertutup dan MySQL otomatis
--     me-rollback transaksi yang belum di-commit.
--   * Catatan: InnoDB tidak mengembalikan nomor AUTO_INCREMENT yang sudah
--     terpakai walau di-rollback (id berikutnya bisa melompat).
--   * Email uji memakai TLD .invalid (RFC 2606), bukan domain nyata.
-- =====================================================================

SET @siperka_test_mode = IFNULL(@siperka_test_mode, 'full');

DROP TEMPORARY TABLE IF EXISTS _hasil_uji;
CREATE TEMPORARY TABLE _hasil_uji (
    no     INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    uji    VARCHAR(120) NOT NULL,
    hasil  VARCHAR(5)   NOT NULL,
    detail VARCHAR(400) NULL
) ENGINE=MEMORY;

DROP PROCEDURE IF EXISTS _t_check;
DROP PROCEDURE IF EXISTS _t_ok;
DROP PROCEDURE IF EXISTS _t_expect;
DROP PROCEDURE IF EXISTS _t_run;

DELIMITER $$

-- Lulus bila query p_sql menghasilkan @_v = 1
CREATE PROCEDURE _t_check(IN p_nama VARCHAR(120), IN p_sql TEXT)
BEGIN
    SET @_v = NULL;
    SET @_q = CONCAT('SELECT (', p_sql, ') INTO @_v');
    PREPARE s FROM @_q; EXECUTE s; DEALLOCATE PREPARE s;
    INSERT INTO _hasil_uji (uji, hasil, detail)
    VALUES (p_nama, IF(@_v = 1, 'LULUS', 'GAGAL'), NULL);
END$$

-- Lulus bila statement berhasil tanpa error.
-- @_id = LAST_INSERT_ID() milik statement uji (diambil sebelum INSERT ke
-- _hasil_uji, yang juga AUTO_INCREMENT dan akan menimpa LAST_INSERT_ID()).
CREATE PROCEDURE _t_ok(IN p_nama VARCHAR(120), IN p_sql TEXT)
BEGIN
    DECLARE v_err INT DEFAULT 0;
    DECLARE v_msg VARCHAR(200) DEFAULT NULL;
    SET @_id = NULL;
    BEGIN
        DECLARE EXIT HANDLER FOR SQLEXCEPTION, SQLWARNING
            GET DIAGNOSTICS CONDITION 1 v_err = MYSQL_ERRNO, v_msg = MESSAGE_TEXT;
        SET @_q = p_sql;
        PREPARE s FROM @_q; EXECUTE s; DEALLOCATE PREPARE s;
        SET @_id = LAST_INSERT_ID();
    END;
    INSERT INTO _hasil_uji (uji, hasil, detail)
    VALUES (p_nama, IF(v_err = 0, 'LULUS', 'GAGAL'), IF(v_err = 0, NULL, CONCAT(v_err, ': ', LEFT(v_msg, 150))));
END$$

-- Lulus bila statement DITOLAK dengan kode error p_errno
CREATE PROCEDURE _t_expect(IN p_nama VARCHAR(120), IN p_sql TEXT, IN p_errno INT)
BEGIN
    DECLARE v_err INT DEFAULT 0;
    DECLARE v_msg VARCHAR(200) DEFAULT NULL;
    BEGIN
        DECLARE EXIT HANDLER FOR SQLEXCEPTION, SQLWARNING
            GET DIAGNOSTICS CONDITION 1 v_err = MYSQL_ERRNO, v_msg = MESSAGE_TEXT;
        SET @_q = p_sql;
        PREPARE s FROM @_q; EXECUTE s; DEALLOCATE PREPARE s;
    END;
    INSERT INTO _hasil_uji (uji, hasil, detail)
    VALUES (p_nama, IF(v_err = p_errno, 'LULUS', 'GAGAL'),
            CONCAT('ditolak ', v_err, IF(v_msg IS NULL, '', CONCAT(': ', LEFT(v_msg, 120)))));
END$$

CREATE PROCEDURE _t_run()
BEGIN
    -- ================= A. STRUKTUR =================
    CALL _t_check('A01 Tujuh tabel tersedia',
        "SELECT COUNT(*) = 7 FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name IN ('users','alat','laporan_kerusakan','keahlian','teknisi_keahlian','penugasan_teknisi','riwayat_status_laporan')");
    CALL _t_check('A02 Semua tabel InnoDB utf8mb4_unicode_ci',
        "SELECT COUNT(*) = 0 FROM information_schema.tables WHERE table_schema = DATABASE() AND table_type = 'BASE TABLE' AND (engine <> 'InnoDB' OR table_collation <> 'utf8mb4_unicode_ci')");
    CALL _t_check('A03 Sebelas foreign key terpasang',
        "SELECT COUNT(*) = 11 FROM information_schema.referential_constraints WHERE constraint_schema = DATABASE()");
    CALL _t_check('A04 FK sesuai target (tabel.kolom -> tabel.kolom)',
        "SELECT COUNT(*) = 11 FROM information_schema.key_column_usage WHERE table_schema = DATABASE() AND referenced_table_name IS NOT NULL AND CONCAT(table_name,'.',column_name,'>',referenced_table_name,'.',referenced_column_name) IN ('laporan_kerusakan.alat_id>alat.id','laporan_kerusakan.diverifikasi_oleh>users.id','teknisi_keahlian.teknisi_id>users.id','teknisi_keahlian.keahlian_id>keahlian.id','penugasan_teknisi.laporan_id>laporan_kerusakan.id','penugasan_teknisi.teknisi_id>users.id','penugasan_teknisi.ditugaskan_oleh>users.id','riwayat_status_laporan.laporan_id>laporan_kerusakan.id','riwayat_status_laporan.penugasan_id>penugasan_teknisi.id','riwayat_status_laporan.diubah_oleh>users.id','idempotensi_laporan.laporan_id>laporan_kerusakan.id')");
    CALL _t_check('A05 Tidak ada CASCADE selain fk_tk_teknisi',
        "SELECT COUNT(*) = 0 FROM information_schema.referential_constraints WHERE constraint_schema = DATABASE() AND (delete_rule <> 'RESTRICT' OR update_rule <> 'RESTRICT') AND NOT (constraint_name = 'fk_tk_teknisi' AND delete_rule = 'CASCADE' AND update_rule = 'RESTRICT')");
    CALL _t_check('A06 Enam trigger integritas terpasang',
        "SELECT COUNT(*) = 6 FROM information_schema.triggers WHERE trigger_schema = DATABASE()");
    CALL _t_check('A07 Kolom formulir lengkap di laporan_kerusakan (10 field)',
        "SELECT COUNT(*) = 10 FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'laporan_kerusakan' AND column_name IN ('nama_pelapor','identitas_nomor','email_pelapor','kategori_fasilitas','tingkat_urgensi','jumlah_fasilitas','lokasi_gedung','tanggal_ditemukan','bukti_kerusakan','deskripsi_laporan')");
    CALL _t_check('A08 Pelapor tanpa akun (tidak ada user_id di laporan)',
        "SELECT COUNT(*) = 0 FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'laporan_kerusakan' AND column_name = 'user_id'");
    CALL _t_check('A09 Enum kategori laporan = opsi formulir',
        "SELECT column_type = 'enum(''kelistrikan'',''elektronik'',''furnitur'',''sanitasi'',''jaringan'')' FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'laporan_kerusakan' AND column_name = 'kategori_fasilitas'");
    CALL _t_check('A10 Enum urgensi = opsi formulir',
        "SELECT column_type = 'enum(''rendah'',''sedang'',''tinggi'')' FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'laporan_kerusakan' AND column_name = 'tingkat_urgensi'");
    CALL _t_check('A11 Status riwayat = status laporan',
        "SELECT COUNT(DISTINCT column_type) = 1 FROM information_schema.columns WHERE table_schema = DATABASE() AND ((table_name = 'laporan_kerusakan' AND column_name = 'status') OR (table_name = 'riwayat_status_laporan' AND column_name IN ('status_lama','status_baru')))");
    CALL _t_check('A12 Prosedur bantu migration sudah dibersihkan',
        "SELECT COUNT(*) = 0 FROM information_schema.routines WHERE routine_schema = DATABASE() AND routine_name LIKE '\\_siperka\\_%'");
    CALL _t_check('A13 Sequence urutan_kode.alat_inventaris tersedia (migration 002)',
        "SELECT COUNT(*) = 1 FROM urutan_kode WHERE nama = 'alat_inventaris'");
    CALL _t_check('A14 Sequence >= kode INV tertinggi (kode tidak akan diterbitkan ulang)',
        "SELECT u.nilai_terakhir >= (SELECT COALESCE(MAX(CAST(SUBSTRING(kode_inventaris, 5) AS UNSIGNED)), 0) FROM alat WHERE kode_inventaris REGEXP '^INV-[0-9]+$') FROM urutan_kode u WHERE u.nama = 'alat_inventaris'");
    CALL _t_check('A15 Tabel idempotensi_laporan: PK kunci_hash & UNIQUE laporan_id (migration 003)',
        "SELECT COUNT(*) = 2 FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = 'idempotensi_laporan' AND non_unique = 0 AND ((index_name = 'PRIMARY' AND column_name = 'kunci_hash') OR (index_name = 'uq_idempotensi_laporan' AND column_name = 'laporan_id'))");
    CALL _t_check('A16 Tabel batas_laju: PK (kunci_hash, jendela_mulai), tanpa kolom IP mentah',
        "SELECT (SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = 'batas_laju' AND index_name = 'PRIMARY') = 2 AND (SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'batas_laju' AND column_name LIKE '%ip%') = 0");
    CALL _t_check('A17 penugasan_teknisi.catatan_pengerjaan TEXT NULL, terpisah dari catatan_penugasan (migration 004)',
        "SELECT COUNT(*) = 2 FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi' AND column_name IN ('catatan_penugasan','catatan_pengerjaan') AND data_type = 'text' AND is_nullable = 'YES'");
    CALL _t_check('A18 UNIQUE uq_penugasan_aktif = (laporan_id, aktif_flag); aktif_flag nullable (1 / NULL)',
        "SELECT (SELECT GROUP_CONCAT(column_name ORDER BY seq_in_index) FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi' AND index_name = 'uq_penugasan_aktif' AND non_unique = 0) = 'laporan_id,aktif_flag' AND (SELECT is_nullable = 'YES' AND generation_expression LIKE '%,1,NULL)%' FROM information_schema.columns WHERE table_schema = DATABASE() AND table_name = 'penugasan_teknisi' AND column_name = 'aktif_flag')");

    -- ================= B. SEED =================
    -- Item seed yang sudah dihapus pengguna dianggap sah selama nomornya
    -- sudah tercatat terbit di sequence (tidak akan dimunculkan ulang).
    CALL _t_check('B01 Item seed INV-001..INV-010 ada atau sudah pernah terbit, tanpa duplikat',
        "SELECT COUNT(*) = COUNT(DISTINCT kode_inventaris) AND (SELECT nilai_terakhir FROM urutan_kode WHERE nama = 'alat_inventaris') >= 10 FROM alat WHERE kode_inventaris IN ('INV-001','INV-002','INV-003','INV-004','INV-005','INV-006','INV-007','INV-008','INV-009','INV-010')");
    CALL _t_check('B02 Tidak ada duplikat nama+lokasi di alat',
        "SELECT COUNT(*) = 0 FROM (SELECT nama, lokasi FROM alat GROUP BY nama, lokasi HAVING COUNT(*) > 1) d");
    CALL _t_check('B03 Lima master keahlian ada',
        "SELECT COUNT(*) = 5 FROM keahlian WHERE nama IN ('Kelistrikan','Jaringan','AC','Komputer','Plumbing')");

    IF @siperka_test_mode = 'full' THEN
        SET @c_users = (SELECT COUNT(*) FROM users);
        SET @c_alat  = (SELECT COUNT(*) FROM alat);
        SET @c_lap   = (SELECT COUNT(*) FROM laporan_kerusakan);
        SET @c_tk    = (SELECT COUNT(*) FROM teknisi_keahlian);
        SET @c_pen   = (SELECT COUNT(*) FROM penugasan_teknisi);
        SET @c_riw   = (SELECT COUNT(*) FROM riwayat_status_laporan);
        SET @sum_alat = (SELECT SUM(CRC32(CONCAT_WS('|', id, kode_inventaris, nama, kategori, jumlah, kondisi, lokasi, created_at, updated_at))) FROM alat);

        START TRANSACTION;

        -- ================= C. USERS =================
        CALL _t_ok('C01 Insert admin',
            "INSERT INTO users (nama, email, password_hash, role) VALUES ('Uji Admin', 'uji.admin@siperka-test.invalid', 'hash-uji', 'admin')");
        SET @admin = @_id;
        CALL _t_ok('C02 Insert teknisi A',
            "INSERT INTO users (nama, email, password_hash, role) VALUES ('Uji Teknisi A', 'uji.tek.a@siperka-test.invalid', 'hash-uji', 'teknisi')");
        SET @tekA = @_id;
        CALL _t_ok('C03 Insert teknisi B',
            "INSERT INTO users (nama, email, password_hash, role) VALUES ('Uji Teknisi B', 'uji.tek.b@siperka-test.invalid', 'hash-uji', 'teknisi')");
        SET @tekB = @_id;
        CALL _t_ok('C04 Insert teknisi C (nonaktif)',
            "INSERT INTO users (nama, email, password_hash, role, status_akun) VALUES ('Uji Teknisi C', 'uji.tek.c@siperka-test.invalid', 'hash-uji', 'teknisi', 'nonaktif')");
        SET @tekC = @_id;
        CALL _t_expect('C05 Email duplikat ditolak (UNIQUE)',
            "INSERT INTO users (nama, email, password_hash, role) VALUES ('Dup', 'uji.admin@siperka-test.invalid', 'x', 'teknisi')", 1062);
        CALL _t_expect('C06 Role pelapor tidak lagi valid',
            "INSERT INTO users (nama, email, password_hash, role) VALUES ('P', 'uji.p@siperka-test.invalid', 'x', 'pelapor')", 1265);
        CALL _t_check('C07 Default role = teknisi, status = aktif',
            "SELECT role = 'teknisi' AND status_akun = 'aktif' FROM users WHERE id = @tekA");

        -- ================= D. TEKNISI x KEAHLIAN =================
        SET @k_listrik  = (SELECT id FROM keahlian WHERE nama = 'Kelistrikan');
        SET @k_jaringan = (SELECT id FROM keahlian WHERE nama = 'Jaringan');
        SET @k_ac       = (SELECT id FROM keahlian WHERE nama = 'AC');
        CALL _t_ok('D01 Teknisi A <- Kelistrikan',
            "INSERT INTO teknisi_keahlian (teknisi_id, keahlian_id) VALUES (@tekA, @k_listrik)");
        CALL _t_ok('D02 Teknisi A <- Jaringan',
            "INSERT INTO teknisi_keahlian (teknisi_id, keahlian_id) VALUES (@tekA, @k_jaringan)");
        CALL _t_ok('D03 Teknisi B <- AC',
            "INSERT INTO teknisi_keahlian (teknisi_id, keahlian_id) VALUES (@tekB, @k_ac)");
        CALL _t_check('D04 Teknisi A punya 2 keahlian',
            "SELECT COUNT(*) = 2 FROM teknisi_keahlian tk JOIN keahlian k ON k.id = tk.keahlian_id WHERE tk.teknisi_id = @tekA AND k.nama IN ('Kelistrikan','Jaringan')");
        CALL _t_check('D05 Cari teknisi ber-keahlian Jaringan -> Teknisi A',
            "SELECT GROUP_CONCAT(u.nama) = 'Uji Teknisi A' FROM users u JOIN teknisi_keahlian tk ON tk.teknisi_id = u.id JOIN keahlian k ON k.id = tk.keahlian_id WHERE k.nama = 'Jaringan' AND u.email LIKE '%@siperka-test.invalid'");
        CALL _t_expect('D06 Keahlian ganda untuk teknisi sama ditolak (PK)',
            "INSERT INTO teknisi_keahlian (teknisi_id, keahlian_id) VALUES (@tekA, @k_listrik)", 1062);
        CALL _t_expect('D07 Keahlian untuk admin ditolak (trigger)',
            "INSERT INTO teknisi_keahlian (teknisi_id, keahlian_id) VALUES (@admin, @k_ac)", 1644);
        CALL _t_expect('D08 Keahlian yang dipakai tidak bisa dihapus (RESTRICT)',
            "DELETE FROM keahlian WHERE id = @k_ac", 1451);

        -- ================= E. LAPORAN (field formulir) =================
        CALL _t_ok('E01 Insert laporan dari formulir (tanpa akun & tanpa alat)',
            "INSERT INTO laporan_kerusakan (nama_pelapor, identitas_nomor, email_pelapor, kategori_fasilitas, tingkat_urgensi, jumlah_fasilitas, lokasi_gedung, tanggal_ditemukan, bukti_kerusakan, deskripsi_laporan) VALUES ('Pelapor Uji', '2440302001', 'pelapor@siperka-test.invalid', 'jaringan', 'tinggi', 2, 'Gedung SBSN, Lab Komputer 1', CURDATE(), NULL, 'Switch lab mati total sejak pagi')");
        SET @lap = @_id;
        CALL _t_check('E02 Status awal = Menunggu Verifikasi',
            "SELECT status = 'Menunggu Verifikasi' AND alat_id IS NULL FROM laporan_kerusakan WHERE id = @lap");
        CALL _t_ok('E03 Riwayat pengajuan awal (status_lama NULL, oleh publik)',
            "INSERT INTO riwayat_status_laporan (laporan_id, status_lama, status_baru, diubah_oleh, catatan) VALUES (@lap, NULL, 'Menunggu Verifikasi', NULL, 'Laporan dikirim melalui formulir')");
        CALL _t_expect('E04 Kategori di luar formulir ditolak',
            "INSERT INTO laporan_kerusakan (nama_pelapor, identitas_nomor, email_pelapor, kategori_fasilitas, tingkat_urgensi, jumlah_fasilitas, lokasi_gedung, tanggal_ditemukan, deskripsi_laporan) VALUES ('X', '1', 'x@siperka-test.invalid', 'kebersihan', 'rendah', 1, 'X', CURDATE(), 'xxxxxxxxxx')", 1265);
        CALL _t_expect('E05 Urgensi di luar formulir ditolak',
            "INSERT INTO laporan_kerusakan (nama_pelapor, identitas_nomor, email_pelapor, kategori_fasilitas, tingkat_urgensi, jumlah_fasilitas, lokasi_gedung, tanggal_ditemukan, deskripsi_laporan) VALUES ('X', '1', 'x@siperka-test.invalid', 'jaringan', 'darurat', 1, 'X', CURDATE(), 'xxxxxxxxxx')", 1265);
        CALL _t_expect('E06 Jumlah unit 0 ditolak (trigger)',
            "INSERT INTO laporan_kerusakan (nama_pelapor, identitas_nomor, email_pelapor, kategori_fasilitas, tingkat_urgensi, jumlah_fasilitas, lokasi_gedung, tanggal_ditemukan, deskripsi_laporan) VALUES ('X', '1', 'x@siperka-test.invalid', 'jaringan', 'rendah', 0, 'X', CURDATE(), 'xxxxxxxxxx')", 1644);
        CALL _t_expect('E07 Nama pelapor wajib (NOT NULL)',
            "INSERT INTO laporan_kerusakan (nama_pelapor, identitas_nomor, email_pelapor, kategori_fasilitas, tingkat_urgensi, jumlah_fasilitas, lokasi_gedung, tanggal_ditemukan, deskripsi_laporan) VALUES (NULL, '1', 'x@siperka-test.invalid', 'jaringan', 'rendah', 1, 'X', CURDATE(), 'xxxxxxxxxx')", 1048);
        CALL _t_expect('E08 alat_id yang tidak ada ditolak (FK)',
            "UPDATE laporan_kerusakan SET alat_id = 999999999 WHERE id = @lap", 1452);
        SET @alat1 = (SELECT id FROM alat WHERE kode_inventaris = 'INV-007');
        CALL _t_ok('E09 Admin menautkan laporan ke alat katalog',
            "UPDATE laporan_kerusakan SET alat_id = @alat1 WHERE id = @lap");

        -- ================= F. VERIFIKASI ADMIN =================
        CALL _t_expect('F01 Verifikasi oleh teknisi ditolak (trigger)',
            "UPDATE laporan_kerusakan SET status = 'Diverifikasi', diverifikasi_oleh = @tekA, diverifikasi_pada = NOW() WHERE id = @lap", 1644);
        CALL _t_ok('F02 Verifikasi oleh admin + catatan',
            "UPDATE laporan_kerusakan SET status = 'Diverifikasi', diverifikasi_oleh = @admin, diverifikasi_pada = NOW(), catatan_verifikasi = 'Valid, perlu teknisi jaringan' WHERE id = @lap");
        CALL _t_ok('F03 Riwayat verifikasi tercatat',
            "INSERT INTO riwayat_status_laporan (laporan_id, status_lama, status_baru, diubah_oleh, catatan) VALUES (@lap, 'Menunggu Verifikasi', 'Diverifikasi', @admin, 'Valid, perlu teknisi jaringan')");

        -- ================= G. PENUGASAN TEKNISI =================
        CALL _t_ok('G01 Admin menugaskan Teknisi A',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh, catatan_penugasan) VALUES (@lap, @tekA, @admin, 'Cek switch lantai 1')");
        SET @penA = @_id;
        CALL _t_ok('G02 Status laporan -> Ditugaskan + riwayat terkait penugasan',
            "INSERT INTO riwayat_status_laporan (laporan_id, penugasan_id, status_lama, status_baru, diubah_oleh, catatan) VALUES (@lap, @penA, 'Diverifikasi', 'Ditugaskan', @admin, 'Ditugaskan ke Teknisi A')");
        CALL _t_expect('G03 Penugasan aktif ganda teknisi sama ditolak',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh) VALUES (@lap, @tekA, @admin)", 1062);
        CALL _t_expect('G04 Penugasan oleh non-admin ditolak (trigger)',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh) VALUES (@lap, @tekB, @tekA)", 1644);
        CALL _t_expect('G05 Admin tidak bisa ditugaskan sebagai teknisi',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh) VALUES (@lap, @admin, @admin)", 1644);
        CALL _t_expect('G06 Teknisi nonaktif tidak bisa ditugaskan',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh) VALUES (@lap, @tekC, @admin)", 1644);
        CALL _t_expect('G07 Laporan yang tidak ada ditolak (FK)',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh) VALUES (999999999, @tekB, @admin)", 1452);
        -- Ganti teknisi: penugasan lama dibatalkan, penugasan baru dibuat
        CALL _t_ok('G08 Ganti teknisi: penugasan A -> Dibatalkan',
            "UPDATE penugasan_teknisi SET status_pekerjaan = 'Dibatalkan', catatan_penugasan = CONCAT(IFNULL(catatan_penugasan, ''), ' | Diganti: teknisi A cuti') WHERE id = @penA");
        CALL _t_ok('G09 Ganti teknisi: penugasan baru ke Teknisi B',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh, catatan_penugasan) VALUES (@lap, @tekB, @admin, 'Pengganti teknisi A')");
        SET @penB = @_id;
        CALL _t_check('G10 Riwayat penugasan tetap 2 baris (1 batal, 1 aktif)',
            "SELECT COUNT(*) = 2 AND SUM(status_pekerjaan = 'Dibatalkan') = 1 AND SUM(aktif_flag = 1) = 1 FROM penugasan_teknisi WHERE laporan_id = @lap");
        CALL _t_expect('G11 Teknisi kedua aktif pada laporan yang sama ditolak (migration 004)',
            "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh, catatan_penugasan) VALUES (@lap, @tekA, @admin, 'Bantu teknisi B')", 1062);
        CALL _t_ok('G12 Teknisi B mulai mengerjakan',
            "UPDATE penugasan_teknisi SET status_pekerjaan = 'Dikerjakan' WHERE id = @penB");
        CALL _t_ok('G12b Teknisi B menulis catatan pengerjaan',
            "UPDATE penugasan_teknisi SET catatan_pengerjaan = 'Port 3 switch rusak, diganti' WHERE id = @penB");
        CALL _t_check('G12c Catatan admin & teknisi tersimpan terpisah',
            "SELECT catatan_penugasan = 'Pengganti teknisi A' AND catatan_pengerjaan = 'Port 3 switch rusak, diganti' FROM penugasan_teknisi WHERE id = @penB");
        CALL _t_ok('G13 Laporan -> Dalam Perbaikan (laporan + riwayat)',
            "UPDATE laporan_kerusakan SET status = 'Dalam Perbaikan' WHERE id = @lap");
        CALL _t_ok('G14 Riwayat Dalam Perbaikan oleh teknisi B',
            "INSERT INTO riwayat_status_laporan (laporan_id, penugasan_id, status_lama, status_baru, diubah_oleh, catatan) VALUES (@lap, @penB, 'Ditugaskan', 'Dalam Perbaikan', @tekB, 'Mulai pengecekan')");
        CALL _t_ok('G15 Pekerjaan teknisi B selesai, laporan -> Selesai',
            "UPDATE penugasan_teknisi p JOIN laporan_kerusakan l ON l.id = p.laporan_id SET p.status_pekerjaan = 'Selesai', l.status = 'Selesai' WHERE p.id = @penB");
        CALL _t_check('G15b Status laporan & penugasan = Selesai',
            "SELECT l.status = 'Selesai' AND p.status_pekerjaan = 'Selesai' FROM laporan_kerusakan l JOIN penugasan_teknisi p ON p.laporan_id = l.id WHERE p.id = @penB");
        CALL _t_ok('G16 Riwayat Selesai',
            "INSERT INTO riwayat_status_laporan (laporan_id, penugasan_id, status_lama, status_baru, diubah_oleh, catatan) VALUES (@lap, @penB, 'Dalam Perbaikan', 'Selesai', @tekB, 'Switch diganti')");
        CALL _t_check('G17 Banyak penugasan tidak aktif (NULL) tersimpan berdampingan',
            "SELECT COUNT(*) = 2 AND SUM(aktif_flag IS NULL) = 2 FROM penugasan_teknisi WHERE laporan_id = @lap");

        -- ================= H. RIWAYAT & JEJAK =================
        CALL _t_check('H01 Jejak riwayat lengkap & berurutan (5 entri)',
            "SELECT GROUP_CONCAT(CONCAT(IFNULL(status_lama, '-'), '>', status_baru) ORDER BY id SEPARATOR ',') = '->Menunggu Verifikasi,Menunggu Verifikasi>Diverifikasi,Diverifikasi>Ditugaskan,Ditugaskan>Dalam Perbaikan,Dalam Perbaikan>Selesai' FROM riwayat_status_laporan WHERE laporan_id = @lap");
        CALL _t_check('H02 Riwayat dapat ditelusuri ke pengguna & penugasan',
            "SELECT COUNT(*) = 3 FROM riwayat_status_laporan r JOIN users u ON u.id = r.diubah_oleh JOIN penugasan_teknisi p ON p.id = r.penugasan_id WHERE r.laporan_id = @lap");
        CALL _t_check('H03 Verifikator laporan tertelusur ke admin',
            "SELECT u.role = 'admin' FROM laporan_kerusakan l JOIN users u ON u.id = l.diverifikasi_oleh WHERE l.id = @lap");
        CALL _t_expect('H04 Riwayat dengan laporan fiktif ditolak (FK)',
            "INSERT INTO riwayat_status_laporan (laporan_id, status_baru) VALUES (999999999, 'Selesai')", 1452);
        CALL _t_expect('H05 Status di luar daftar ditolak',
            "INSERT INTO riwayat_status_laporan (laporan_id, status_baru) VALUES (@lap, 'Diproses')", 1265);

        -- ================= I. PERLINDUNGAN RIWAYAT (no cascade) =================
        CALL _t_expect('I01 Hapus laporan ber-riwayat ditolak',
            "DELETE FROM laporan_kerusakan WHERE id = @lap", 1451);
        CALL _t_expect('I02 Hapus alat yang dirujuk laporan ditolak',
            "DELETE FROM alat WHERE id = @alat1", 1451);
        CALL _t_expect('I03 Hapus teknisi yang punya penugasan ditolak',
            "DELETE FROM users WHERE id = @tekB", 1451);
        CALL _t_expect('I04 Hapus admin verifikator ditolak',
            "DELETE FROM users WHERE id = @admin", 1451);
        CALL _t_expect('I05 Hapus penugasan yang dirujuk riwayat ditolak',
            "DELETE FROM penugasan_teknisi WHERE id = @penB", 1451);
        CALL _t_ok('I06 Teknisi dinonaktifkan (bukan dihapus) tetap bisa',
            "UPDATE users SET status_akun = 'nonaktif' WHERE id = @tekB");
        CALL _t_check('I07 Penonaktifan tidak menghapus riwayat',
            "SELECT COUNT(*) = 5 FROM riwayat_status_laporan WHERE laporan_id = @lap");

        ROLLBACK;

        -- ================= J. DATA LAMA AMAN =================
        CALL _t_check('J01 Setelah ROLLBACK jumlah baris semua tabel kembali sama',
            "SELECT (SELECT COUNT(*) FROM users) = @c_users AND (SELECT COUNT(*) FROM alat) = @c_alat AND (SELECT COUNT(*) FROM laporan_kerusakan) = @c_lap AND (SELECT COUNT(*) FROM teknisi_keahlian) = @c_tk AND (SELECT COUNT(*) FROM penugasan_teknisi) = @c_pen AND (SELECT COUNT(*) FROM riwayat_status_laporan) = @c_riw");
        CALL _t_check('J02 Isi tabel alat tidak berubah (checksum)',
            "SELECT SUM(CRC32(CONCAT_WS('|', id, kode_inventaris, nama, kategori, jumlah, kondisi, lokasi, created_at, updated_at))) = @sum_alat FROM alat");
        CALL _t_check('J03 Tidak ada sisa data uji',
            "SELECT (SELECT COUNT(*) FROM users WHERE email LIKE '%@siperka-test.invalid') + (SELECT COUNT(*) FROM laporan_kerusakan WHERE email_pelapor LIKE '%@siperka-test.invalid') = 0");
    END IF;
END$$

DELIMITER ;

CALL _t_run();

SELECT no, uji, hasil, detail FROM _hasil_uji ORDER BY no;
SELECT CONCAT(SUM(hasil = 'LULUS'), ' LULUS / ', SUM(hasil = 'GAGAL'), ' GAGAL / ', COUNT(*), ' total') AS ringkasan,
       @siperka_test_mode AS mode
FROM _hasil_uji;

DROP PROCEDURE IF EXISTS _t_check;
DROP PROCEDURE IF EXISTS _t_ok;
DROP PROCEDURE IF EXISTS _t_expect;
DROP PROCEDURE IF EXISTS _t_run;
DROP TEMPORARY TABLE IF EXISTS _hasil_uji;
