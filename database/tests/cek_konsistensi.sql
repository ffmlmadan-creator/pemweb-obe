-- =====================================================================
-- SIPERKA UBT - Pemeriksaan konsistensi data (HANYA MEMBACA)
-- ---------------------------------------------------------------------
--   mysql -uroot -t pemweb_obe < database/tests/cek_konsistensi.sql
--
-- Aman untuk database asli: hanya SELECT, dijalankan di dalam
-- START TRANSACTION READ ONLY (MySQL menolak setiap upaya menulis),
-- tanpa tabel sementara maupun prosedur.
--
-- Setiap baris: kode, aturan, hasil (LULUS/GAGAL), jumlah pelanggaran.
-- Database tanpa laporan tetap LULUS (tidak ada pelanggaran).
-- =====================================================================

START TRANSACTION READ ONLY;

SELECT kode, aturan, IF(pelanggaran = 0, 'LULUS', 'GAGAL') AS hasil, pelanggaran FROM (

    SELECT 'K01' AS kode, 'Setiap laporan memiliki riwayat awal (NULL -> Menunggu Verifikasi)' AS aturan,
        (SELECT COUNT(*) FROM laporan_kerusakan l
          WHERE NOT EXISTS (SELECT 1 FROM riwayat_status_laporan r
                             WHERE r.laporan_id = l.id AND r.status_lama IS NULL AND r.status_baru = 'Menunggu Verifikasi')) AS pelanggaran

    UNION ALL SELECT 'K02', 'Status laporan = status_baru pada riwayat terakhir',
        (SELECT COUNT(*) FROM laporan_kerusakan l
           JOIN riwayat_status_laporan r ON r.id = (SELECT MAX(r2.id) FROM riwayat_status_laporan r2 WHERE r2.laporan_id = l.id)
          WHERE r.status_baru <> l.status)

    UNION ALL SELECT 'K03', 'Rantai riwayat tersambung (status_lama = status_baru entri sebelumnya)',
        (SELECT COUNT(*) FROM riwayat_status_laporan r
           LEFT JOIN riwayat_status_laporan p
                  ON p.id = (SELECT MAX(p2.id) FROM riwayat_status_laporan p2 WHERE p2.laporan_id = r.laporan_id AND p2.id < r.id)
          WHERE NOT (r.status_lama <=> p.status_baru))

    UNION ALL SELECT 'K04', 'Maksimal satu penugasan aktif per laporan',
        (SELECT COUNT(*) FROM (SELECT laporan_id FROM penugasan_teknisi WHERE aktif_flag = 1
                                GROUP BY laporan_id HAVING COUNT(*) > 1) x)

    UNION ALL SELECT 'K05', 'Status laporan cocok dengan penugasan aktif (Ditugaskan/Dikerjakan)',
        (SELECT COUNT(*) FROM laporan_kerusakan l
           LEFT JOIN penugasan_teknisi p ON p.laporan_id = l.id AND p.aktif_flag = 1
          WHERE NOT ((l.status = 'Ditugaskan' AND p.status_pekerjaan = 'Ditugaskan')
                  OR (l.status = 'Dalam Perbaikan' AND p.status_pekerjaan = 'Dikerjakan')
                  OR (l.status NOT IN ('Ditugaskan', 'Dalam Perbaikan') AND p.id IS NULL)))

    UNION ALL SELECT 'K06', 'Laporan Selesai memiliki penugasan berstatus Selesai',
        (SELECT COUNT(*) FROM laporan_kerusakan l
          WHERE l.status = 'Selesai'
            AND NOT EXISTS (SELECT 1 FROM penugasan_teknisi p WHERE p.laporan_id = l.id AND p.status_pekerjaan = 'Selesai'))

    UNION ALL SELECT 'K07', 'Data verifikasi terisi tepat (kosong hanya untuk Menunggu Verifikasi)',
        (SELECT COUNT(*) FROM laporan_kerusakan
          WHERE (status = 'Menunggu Verifikasi') <> (diverifikasi_oleh IS NULL AND diverifikasi_pada IS NULL))

    UNION ALL SELECT 'K08', 'Laporan Ditolak tidak pernah ditugaskan',
        (SELECT COUNT(*) FROM laporan_kerusakan l
          WHERE l.status = 'Ditolak' AND EXISTS (SELECT 1 FROM penugasan_teknisi p WHERE p.laporan_id = l.id))

    UNION ALL SELECT 'K09', 'Peran benar: teknisi_id = teknisi, ditugaskan_oleh & diverifikasi_oleh = admin',
        (SELECT COUNT(*) FROM penugasan_teknisi p
           JOIN users t ON t.id = p.teknisi_id JOIN users a ON a.id = p.ditugaskan_oleh
          WHERE t.role <> 'teknisi' OR a.role <> 'admin')
      + (SELECT COUNT(*) FROM laporan_kerusakan l JOIN users v ON v.id = l.diverifikasi_oleh WHERE v.role <> 'admin')

    UNION ALL SELECT 'K10', 'Riwayat yang menyebut penugasan merujuk penugasan laporan yang sama',
        (SELECT COUNT(*) FROM riwayat_status_laporan r JOIN penugasan_teknisi p ON p.id = r.penugasan_id
          WHERE p.laporan_id <> r.laporan_id)

    UNION ALL SELECT 'K11', 'Penugasan Dibatalkan hanya karena pergantian (ada penugasan sesudahnya)',
        (SELECT COUNT(*) FROM penugasan_teknisi p
          WHERE p.status_pekerjaan = 'Dibatalkan'
            AND NOT EXISTS (SELECT 1 FROM penugasan_teknisi q WHERE q.laporan_id = p.laporan_id AND q.id > p.id))

    UNION ALL SELECT 'K12', 'Penugasan Selesai memiliki catatan pengerjaan',
        (SELECT COUNT(*) FROM penugasan_teknisi
          WHERE status_pekerjaan = 'Selesai' AND (catatan_pengerjaan IS NULL OR TRIM(catatan_pengerjaan) = ''))

    UNION ALL SELECT 'K13', 'Kode inventaris unik & sequence >= kode tertinggi (tidak dipakai ulang)',
        (SELECT COUNT(*) FROM (SELECT kode_inventaris FROM alat WHERE kode_inventaris IS NOT NULL
                                GROUP BY kode_inventaris HAVING COUNT(*) > 1) d)
      + (SELECT COUNT(*) FROM urutan_kode u
          WHERE u.nama = 'alat_inventaris'
            AND u.nilai_terakhir < (SELECT COALESCE(MAX(CAST(SUBSTRING(kode_inventaris, 5) AS UNSIGNED)), 0)
                                      FROM alat WHERE kode_inventaris REGEXP '^INV-[0-9]+$'))
      + (1 - (SELECT COUNT(*) FROM urutan_kode WHERE nama = 'alat_inventaris'))

    UNION ALL SELECT 'K14', 'Tidak ada klaim idempotensi menggantung (laporan_id NULL)',
        (SELECT COUNT(*) FROM idempotensi_laporan WHERE laporan_id IS NULL)

    UNION ALL SELECT 'K15', 'Tag keahlian hanya dimiliki akun ber-role teknisi',
        (SELECT COUNT(*) FROM teknisi_keahlian tk JOIN users u ON u.id = tk.teknisi_id WHERE u.role <> 'teknisi')

    UNION ALL SELECT 'K16', 'Akun internal hanya ber-role admin/teknisi & email unik tanpa huruf besar',
        (SELECT COUNT(*) FROM users WHERE role NOT IN ('admin', 'teknisi') OR BINARY email <> BINARY LOWER(email))

) hasil
ORDER BY kode;

SELECT
    (SELECT COUNT(*) FROM laporan_kerusakan) AS laporan,
    (SELECT COUNT(*) FROM penugasan_teknisi) AS penugasan,
    (SELECT COUNT(*) FROM riwayat_status_laporan) AS riwayat,
    (SELECT COUNT(*) FROM alat) AS alat,
    (SELECT COUNT(*) FROM users) AS akun_internal;

COMMIT;
