CREATE DATABASE IF NOT EXISTS pemweb_obe CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE pemweb_obe;

CREATE TABLE users (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    nama VARCHAR(100) NOT NULL,
    email VARCHAR(190) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    role ENUM('admin', 'pelapor', 'teknisi') NOT NULL DEFAULT 'pelapor',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE alat (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    nama VARCHAR(120) NOT NULL,
    kategori VARCHAR(80) NOT NULL,
    jumlah INT UNSIGNED NOT NULL DEFAULT 0,
    kondisi ENUM('Baik', 'Perlu Cek', 'Rusak') NOT NULL DEFAULT 'Baik',
    lokasi VARCHAR(150) NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

CREATE TABLE laporan_kerusakan (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id BIGINT UNSIGNED NOT NULL,
    alat_id BIGINT UNSIGNED NOT NULL,
    tingkat_urgensi ENUM('rendah', 'sedang', 'tinggi') NOT NULL,
    deskripsi TEXT NOT NULL,
    tanggal_ditemukan DATE NOT NULL,
    status ENUM('Diajukan', 'Diproses', 'Selesai', 'Ditolak') NOT NULL DEFAULT 'Diajukan',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_laporan_user FOREIGN KEY (user_id) REFERENCES users(id),
    CONSTRAINT fk_laporan_alat FOREIGN KEY (alat_id) REFERENCES alat(id)
);

ALTER TABLE alat ADD INDEX idx_kategori (kategori);

INSERT INTO alat (nama, kategori, jumlah, kondisi, lokasi) VALUES
('AC Split Daikin 2 PK', 'Elektronik', 6, 'Baik', 'Gedung Kuliah Bersama'),
('Router Wi-Fi MikroTik', 'Jaringan', 5, 'Baik', 'Gedung UPT TIK'),
('Proyektor LCD Epson', 'Elektronik', 4, 'Perlu Cek', 'Gedung SBSN');