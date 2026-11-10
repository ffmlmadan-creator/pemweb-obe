<?php
declare(strict_types=1);

require_once __DIR__ . '/middleware.php';

muatEnv(dirname(__DIR__));
siapkanHeaderJson();

// Method diizinkan sekarang mencakup PUT dan DELETE
$method = pastikanMethodDiizinkan(['GET', 'POST', 'PUT', 'DELETE']);

require_once dirname(__DIR__) . '/config/database.php';
$pdo = db();

if ($method === 'GET') {
    $id = filter_var($_GET['id'] ?? null, FILTER_VALIDATE_INT);
    $kategori = $_GET['kategori'] ?? null;

    try {
        if ($id) {
            $stmt = $pdo->prepare('SELECT * FROM alat WHERE id = :id');
            $stmt->execute(['id' => $id]);
            $data = $stmt->fetch();

            if (!$data) {
                http_response_code(404);
                echo json_encode(['error' => 'Data fasilitas tidak ditemukan'], JSON_UNESCAPED_UNICODE);
                exit;
            }
        } elseif ($kategori) {
            $stmt = $pdo->prepare('SELECT * FROM alat WHERE kategori = :kategori ORDER BY id DESC');
            $stmt->execute(['kategori' => $kategori]);
            $data = $stmt->fetchAll();
        } else {
            $stmt = $pdo->query('SELECT * FROM alat ORDER BY id DESC');
            $data = $stmt->fetchAll();
        }

        http_response_code(200);
        echo json_encode(['data' => $data], JSON_UNESCAPED_UNICODE);
        exit;
    } catch (PDOException $e) {
        error_log("Database error: " . $e->getMessage());
        http_response_code(500);
        echo json_encode(['error' => 'Terjadi kesalahan server internal'], JSON_UNESCAPED_UNICODE);
        exit;
    }
}

if ($method === 'POST') {
    pastikanRequestJson();
    $rawBody = file_get_contents('php://input');
    try {
        $payload = json_decode($rawBody !== false ? $rawBody : '', true, 512, JSON_THROW_ON_ERROR);
    } catch (JsonException $e) {
        http_response_code(400);
        echo json_encode(['error' => 'Format JSON tidak valid'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $nama = trim((string)($payload['nama'] ?? ''));
    $kategori = trim((string)($payload['kategori'] ?? ''));
    $lokasi = trim((string)($payload['lokasi'] ?? ''));
    $jumlah = filter_var($payload['jumlah'] ?? null, FILTER_VALIDATE_INT);
    $kondisi = trim((string)($payload['kondisi'] ?? 'Baik'));
    $kondisiValid = ['Baik', 'Perlu Cek', 'Rusak'];

    if ($nama === '' || $kategori === '' || $lokasi === '' || $jumlah === false || $jumlah < 0 || !in_array($kondisi, $kondisiValid)) {
        http_response_code(422);
        echo json_encode(['error' => 'Data tidak valid atau tidak lengkap'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    try {
        $stmt = $pdo->prepare('INSERT INTO alat (nama, kategori, jumlah, kondisi, lokasi) VALUES (:nama, :kategori, :jumlah, :kondisi, :lokasi)');
        $stmt->execute(compact('nama', 'kategori', 'jumlah', 'kondisi', 'lokasi'));
        
        http_response_code(201);
        echo json_encode([
            'message' => 'Data fasilitas berhasil ditambahkan',
            'data' => array_merge(['id' => (int)$pdo->lastInsertId()], compact('nama', 'kategori', 'jumlah', 'kondisi', 'lokasi'))
        ], JSON_UNESCAPED_UNICODE);
        exit;
    } catch (PDOException $e) {
        error_log("Insert error: " . $e->getMessage());
        http_response_code(500);
        echo json_encode(['error' => 'Terjadi kesalahan server saat menyimpan data'], JSON_UNESCAPED_UNICODE);
        exit;
    }
}

if ($method === 'PUT') {
    pastikanRequestJson();
    $id = filter_var($_GET['id'] ?? null, FILTER_VALIDATE_INT);
    if (!$id) {
        http_response_code(400);
        echo json_encode(['error' => 'ID fasilitas tidak valid'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $rawBody = file_get_contents('php://input');
    try {
        $payload = json_decode($rawBody !== false ? $rawBody : '', true, 512, JSON_THROW_ON_ERROR);
    } catch (JsonException $e) {
        http_response_code(400);
        echo json_encode(['error' => 'Format JSON tidak valid'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $nama = trim((string)($payload['nama'] ?? ''));
    $kategori = trim((string)($payload['kategori'] ?? ''));
    $lokasi = trim((string)($payload['lokasi'] ?? ''));
    $jumlah = filter_var($payload['jumlah'] ?? null, FILTER_VALIDATE_INT);
    $kondisi = trim((string)($payload['kondisi'] ?? 'Baik'));
    $kondisiValid = ['Baik', 'Perlu Cek', 'Rusak'];

    if ($nama === '' || $kategori === '' || $lokasi === '' || $jumlah === false || $jumlah < 0 || !in_array($kondisi, $kondisiValid)) {
        http_response_code(422);
        echo json_encode(['error' => 'Data tidak valid atau tidak lengkap'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    try {
        // Cek apakah data ada sebelum di-update (D.4 Pemeriksaan existence)
        $stmtCek = $pdo->prepare('SELECT id FROM alat WHERE id = :id');
        $stmtCek->execute(['id' => $id]);
        if (!$stmtCek->fetch()) {
            http_response_code(404);
            echo json_encode(['error' => 'Data tidak ditemukan'], JSON_UNESCAPED_UNICODE);
            exit;
        }

        $stmt = $pdo->prepare('UPDATE alat SET nama = :nama, kategori = :kategori, jumlah = :jumlah, kondisi = :kondisi, lokasi = :lokasi WHERE id = :id');
        $stmt->execute(compact('nama', 'kategori', 'jumlah', 'kondisi', 'lokasi', 'id'));
        
        http_response_code(200);
        echo json_encode(['message' => 'Data fasilitas berhasil diperbarui'], JSON_UNESCAPED_UNICODE);
        exit;
    } catch (PDOException $e) {
        error_log("Update error: " . $e->getMessage());
        http_response_code(500);
        echo json_encode(['error' => 'Terjadi kesalahan server'], JSON_UNESCAPED_UNICODE);
        exit;
    }
}

if ($method === 'DELETE') {
    $id = filter_var($_GET['id'] ?? null, FILTER_VALIDATE_INT);
    if (!$id) {
        http_response_code(400);
        echo json_encode(['error' => 'ID fasilitas tidak valid'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    try {
        // Cek existensi data sebelum dihapus (D.4)
        $stmtCek = $pdo->prepare('SELECT id FROM alat WHERE id = :id');
        $stmtCek->execute(['id' => $id]);
        if (!$stmtCek->fetch()) {
            http_response_code(404);
            echo json_encode(['error' => 'Data tidak ditemukan'], JSON_UNESCAPED_UNICODE);
            exit;
        }

        $stmt = $pdo->prepare('DELETE FROM alat WHERE id = :id');
        $stmt->execute(['id' => $id]);
        
        http_response_code(204); // 204 No Content untuk success delete
        exit;
    } catch (PDOException $e) {
        error_log("Delete error: " . $e->getMessage());
        http_response_code(500);
        echo json_encode(['error' => 'Terjadi kesalahan server'], JSON_UNESCAPED_UNICODE);
        exit;
    }
}