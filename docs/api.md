# Dokumentasi API SIPERKA UBT

- **GET** | `/api/alats.php` | Mengambil daftar seluruh fasilitas | Parameter: `kategori` (opsional) | Sukses: 200 JSON | Gagal: 500
- **GET** | `/api/alats.php?id={id}` | Mengambil data fasilitas spesifik | Parameter: `id` | Sukses: 200 JSON | Gagal: 404 (Tidak ditemukan), 500
- **POST** | `/api/alats.php` | Menambah data fasilitas baru | Body: JSON (nama, kategori, lokasi, jumlah, kondisi) | Sukses: 201 JSON | Gagal: 400 (Format salah), 422 (Validasi gagal), 500
- **PUT** | `/api/alats.php?id={id}` | Memperbarui data fasilitas | Parameter: `id`, Body: JSON data lengkap | Sukses: 200 JSON | Gagal: 400, 404, 422, 500
- **DELETE** | `/api/alats.php?id={id}` | Menghapus data fasilitas | Parameter: `id` | Sukses: 204 No Content | Gagal: 400, 404, 500