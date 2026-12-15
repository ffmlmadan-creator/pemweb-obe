#!/usr/bin/env bash
# =====================================================================
# SIPERKA - uji end-to-end HTTP untuk api/alats.php dan api/laporan.php
# ---------------------------------------------------------------------
# HANYA untuk server uji yang terhubung ke DATABASE UJI:
#
#   DB_NAME=siperka_api_test INTERNAL_EMAIL_ALLOWLIST=admin.http@uji.invalid,teknisi.http@uji.invalid \
#     php -d variables_order=EGPCS -S 127.0.0.1:8099 -t .
#   TEST_DB_NAME=siperka_api_test bash tests/http_test.sh
#
# Pengaman:
#   * Berhenti bila TEST_DB_NAME bukan database uji.
#   * Berhenti bila server tidak menampilkan baris penanda yang hanya
#     ada di database uji (memastikan server tidak memakai DB asli).
#   * Akun admin/teknisi uji dibuat di database uji saja (password acak),
#     login memakai api/login.php yang sebenarnya - tanpa endpoint bypass.
#   * Seluruh data uji (termasuk file unggahan) dibersihkan di akhir.
# =====================================================================
set -u

BASE="${BASE:-http://127.0.0.1:8099}"
DB="${TEST_DB_NAME:-}"
MYSQL="${MYSQL:-/d/laragon/bin/mysql/mysql-5.7.33-winx64/bin/mysql.exe}"
PHP="${PHP:-/d/laragon/bin/php/php-8.4.25-Win32-vs17-x64/php.exe}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

case "$DB" in *test*) ;; *) echo "TOLAK: TEST_DB_NAME harus database uji"; exit 2 ;; esac
[ "$DB" = "pemweb_obe" ] && { echo "TOLAK: pemweb_obe"; exit 2; }

# mysql.exe di Windows mengeluarkan CRLF -> buang CR agar perbandingan string benar.
# Catatan Git Bash: jangan pakai akhiran ";type=..." pada -F file (MSYS mengubahnya
# sebagai daftar path); curl menebak tipe dari ekstensi, server memeriksa isi via finfo.
sql() { "$MYSQL" -uroot -N "$DB" -e "$1" | tr -d '\015'; }

# --- penanda database uji -------------------------------------------
sql "INSERT IGNORE INTO alat (kode_inventaris,nama,kategori,jumlah,kondisi,lokasi) VALUES ('UJI-MARKER','MARKER-DB-UJI','Komputer',0,'Baik','-')"
if ! curl -s "$BASE/api/alats.php" | grep -q '"MARKER-DB-UJI"'; then
    echo "TOLAK: server di $BASE tidak memakai database uji $DB"; exit 2
fi

LULUS=0; GAGAL=0
# cek <nama> <status-diharapkan> <curl args...>   -> body di $TMP/body, status di $KODE
cek() {
    local nama="$1" harap="$2"; shift 2
    KODE=$(curl -s -o "$TMP/body" -D "$TMP/head" -w '%{http_code}' "$@")
    if [ "$KODE" = "$harap" ]; then LULUS=$((LULUS+1)); s="LULUS"; else GAGAL=$((GAGAL+1)); s="GAGAL"; fi
    printf '%-5s %-62s %s  %s\n' "$s" "$nama" "$KODE" "$(head -c 110 "$TMP/body" | tr '\n' ' ')"
}
# pastikan <nama> <kondisi-bash>
pastikan() {
    if eval "$2"; then LULUS=$((LULUS+1)); s="LULUS"; else GAGAL=$((GAGAL+1)); s="GAGAL"; fi
    printf '%-5s %-62s %s\n' "$s" "$1" "${3:-}"
}
json() { printf '%s' "$1"; }
J=(-H 'Content-Type: application/json')
A="$BASE/api/alats.php"; L="$BASE/api/laporan.php"

# --- akun uji (database uji saja) -----------------------------------
PASS="Uji-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"
HASH=$("$PHP" -r 'echo password_hash($argv[1], PASSWORD_DEFAULT);' "$PASS")
sql "INSERT INTO users (nama,email,password_hash,role) VALUES
     ('Admin Uji','admin.http@uji.invalid','$HASH','admin'),
     ('Teknisi Uji','teknisi.http@uji.invalid','$HASH','teknisi')"
login() { curl -s -c "$TMP/$1.jar" -o /dev/null -w '%{http_code}' "${J[@]}" -X POST "$BASE/api/login.php" \
          --data "{\"email\":\"$2\",\"password\":\"$PASS\"}"; }
echo "login admin: $(login admin admin.http@uji.invalid)  login teknisi: $(login teknisi teknisi.http@uji.invalid)"
ADM=(-b "$TMP/admin.jar"); TEK=(-b "$TMP/teknisi.jar")
ALAT_AWAL=$(sql "SELECT COUNT(*) FROM alat")
# Kode diharapkan dihitung dari sequence urutan_kode (bukan dari isi tabel alat)
SEQ0=$(sql "SELECT nilai_terakhir FROM urutan_kode WHERE nama='alat_inventaris'")
kode() { printf 'INV-%03d' "$1"; }
K1=$(kode $((SEQ0+1))); K2=$(kode $((SEQ0+2))); K3=$(kode $((SEQ0+3))); K4=$(kode $((SEQ0+4))); K5=$(kode $((SEQ0+5)))

echo; echo "== 0. Registrasi publik sudah dihapus =="
USERS_AWAL=$(sql "SELECT COUNT(*) FROM users")
# Di Apache hasilnya JSON 404 (api/.htaccess). Server bawaan "php -S" tidak membaca
# .htaccess dan mengalihkan file yang tidak ada ke api/index.php (405 untuk POST).
# Yang diuji di sini: request TIDAK berhasil dan TIDAK ada akun yang terbuat.
KODE_REG=$(curl -s -o "$TMP/body" -w '%{http_code}' "${J[@]}" -X POST "$BASE/api/register_seed.php" --data '{"nama":"Penyerang","email":"penyerang@uji.invalid","password":"Rahasia123456","role":"admin"}')
pastikan "POST api/register_seed.php role=admin ditolak (bukan 2xx)" '[ "${KODE_REG:0:1}" != 2 ] && [ ! -f "$ROOT/api/register_seed.php" ]' "(HTTP $KODE_REG, file tidak ada)"
pastikan "  tidak ada akun baru" '[ "$(sql "SELECT COUNT(*) FROM users")" = "$USERS_AWAL" ]' "(users=$USERS_AWAL)"

echo; echo "== 1. Inventaris - baca publik =="
cek "GET semua alat"                         200 "$A"
pastikan "  jumlah item = isi tabel ($ALAT_AWAL)" '[ "$(grep -o "\"id\":" "$TMP/body" | wc -l)" = "$ALAT_AWAL" ]'
cek "GET detail ?id=1"                       200 "$A?id=1"
cek "GET filter ?kategori=Jaringan"          200 "$A?kategori=Jaringan"
pastikan "  hanya kategori Jaringan (2 item)" '[ "$(grep -o "\"kategori\":\"Jaringan\"" "$TMP/body" | wc -l)" = 2 ] && ! grep -q "\"kategori\":\"[^J]" "$TMP/body"'
cek "GET ?id=999999 (tidak ada)"             404 "$A?id=999999"
cek "GET ?id=abc"                            400 "$A?id=abc"
cek "SQLi GET ?id=1 OR 1=1"                  400 "$A?id=1%20OR%201%3D1"
cek "SQLi GET ?id=1;DROP TABLE alat"         400 "$A?id=1%3BDROP%20TABLE%20alat"
cek "SQLi GET ?kategori=' OR '1'='1"         422 "$A?kategori=%27%20OR%20%271%27%3D%271"
cek "GET ?kategori=Mebel (di luar schema)"   422 "$A?kategori=Mebel"
cek "Method OPTIONS -> 405"                  405 -X OPTIONS "$A"
pastikan "  header Allow tersedia" 'grep -qi "^Allow: GET, POST, PUT, PATCH, DELETE" "$TMP/head"'

echo; echo "== 2. Inventaris - tanpa login / role salah =="
BODY='{"nama":"Alat Uji","kategori":"Komputer","jumlah":3,"lokasi":"Lab Uji"}'
cek "POST tanpa login"                       401 "${J[@]}" -X POST "$A" --data "$BODY"
cek "PUT tanpa login"                        401 "${J[@]}" -X PUT "$A?id=1" --data "$BODY"
cek "PATCH tanpa login"                      401 "${J[@]}" -X PATCH "$A?id=1" --data '{"jumlah":1}'
cek "DELETE tanpa login"                     401 -X DELETE "$A?id=1"
cek "POST dengan cookie session palsu"       401 -b "PHPSESSID=palsu1234567890abcdef" "${J[@]}" -X POST "$A" --data "$BODY"
cek "POST oleh teknisi"                      403 "${TEK[@]}" "${J[@]}" -X POST "$A" --data "$BODY"
cek "DELETE oleh teknisi"                    403 "${TEK[@]}" -X DELETE "$A?id=1"
pastikan "  tabel alat tidak berubah" '[ "$(sql "SELECT COUNT(*) FROM alat")" = "$ALAT_AWAL" ]'

echo; echo "== 3. Inventaris - CRUD admin =="
cek "POST valid"                             201 "${ADM[@]}" "${J[@]}" -X POST "$A" --data "$BODY"
ID1=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
KODE1=$(grep -o '"kode_inventaris":"[^"]*"' "$TMP/body" | cut -d'"' -f4)
pastikan "  baris benar-benar ada di DB (id=$ID1, $KODE1)" '[ "$(sql "SELECT CONCAT(nama,\"|\",kode_inventaris) FROM alat WHERE id=$ID1")" = "Alat Uji|$KODE1" ]'
pastikan "  kode = sequence+1 ($K1)" '[ "$KODE1" = "$K1" ]'
cek "POST kedua (kode berikutnya)"           201 "${ADM[@]}" "${J[@]}" -X POST "$A" --data "$BODY"
ID2=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
pastikan "  kode = $K2, tidak duplikat" '[ "$(sql "SELECT kode_inventaris FROM alat WHERE id=$ID2")" = "$K2" ] && [ "$(sql "SELECT COUNT(*) FROM alat WHERE kode_inventaris IN (\"$K1\",\"$K2\")")" = 2 ]'
cek "POST kode_inventaris dari klien diabaikan" 201 "${ADM[@]}" "${J[@]}" -X POST "$A" --data '{"nama":"Alat Uji 3","kategori":"Komputer","jumlah":1,"lokasi":"Lab","kode_inventaris":"INV-001"}'
ID3=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
pastikan "  kode tetap otomatis $K3" '[ "$(sql "SELECT kode_inventaris FROM alat WHERE id=$ID3")" = "$K3" ]'
cek "POST body kosong {}"                    422 "${ADM[@]}" "${J[@]}" -X POST "$A" --data '{}'
cek "POST kategori tidak valid"              422 "${ADM[@]}" "${J[@]}" -X POST "$A" --data '{"nama":"X","kategori":"Mebel","jumlah":1,"lokasi":"Y"}'
cek "POST jumlah negatif"                    422 "${ADM[@]}" "${J[@]}" -X POST "$A" --data '{"nama":"X","kategori":"Komputer","jumlah":-5,"lokasi":"Y"}'
cek "POST kondisi tidak valid"               422 "${ADM[@]}" "${J[@]}" -X POST "$A" --data '{"nama":"X","kategori":"Komputer","jumlah":1,"lokasi":"Y","kondisi":"Hilang"}'
cek "POST Content-Type text/plain"           400 "${ADM[@]}" -H 'Content-Type: text/plain' -X POST "$A" --data "$BODY"
cek "POST JSON rusak"                        400 "${ADM[@]}" "${J[@]}" -X POST "$A" --data '{"nama":'
cek "POST JSON array (bukan objek)"          400 "${ADM[@]}" "${J[@]}" -X POST "$A" --data '[1,2]'
cek "SQLi POST nama berisi SQL disimpan literal" 201 "${ADM[@]}" "${J[@]}" -X POST "$A" --data "{\"nama\":\"x'); DROP TABLE alat;--\",\"kategori\":\"Komputer\",\"jumlah\":1,\"lokasi\":\"Lab\"}"
ID4=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
pastikan "  tabel alat utuh & nama tersimpan apa adanya" '[ "$(sql "SELECT nama FROM alat WHERE id=$ID4")" = "x'"'"'); DROP TABLE alat;--" ]'

cek "PUT valid"                              200 "${ADM[@]}" "${J[@]}" -X PUT "$A?id=$ID1" --data '{"nama":"Alat Uji Diubah","kategori":"Jaringan","jumlah":9,"kondisi":"Rusak","lokasi":"Gudang"}'
pastikan "  DB terbarui, kode tidak berubah" '[ "$(sql "SELECT CONCAT_WS(\"|\",nama,kategori,jumlah,kondisi,lokasi,kode_inventaris) FROM alat WHERE id=$ID1")" = "Alat Uji Diubah|Jaringan|9|Rusak|Gudang|$K1" ]'
cek "PUT field tidak lengkap"                422 "${ADM[@]}" "${J[@]}" -X PUT "$A?id=$ID1" --data '{"nama":"Hanya Nama"}'
cek "PUT jumlah bukan angka"                 422 "${ADM[@]}" "${J[@]}" -X PUT "$A?id=$ID1" --data '{"nama":"A","kategori":"Jaringan","jumlah":"banyak","kondisi":"Baik","lokasi":"B"}'
cek "PUT id tidak ada"                       404 "${ADM[@]}" "${J[@]}" -X PUT "$A?id=999999" --data '{"nama":"A","kategori":"Jaringan","jumlah":1,"kondisi":"Baik","lokasi":"B"}'
cek "PUT tanpa ?id"                          400 "${ADM[@]}" "${J[@]}" -X PUT "$A" --data '{"nama":"A"}'
cek "PATCH sebagian (jumlah)"                200 "${ADM[@]}" "${J[@]}" -X PATCH "$A?id=$ID1" --data '{"jumlah":4}'
pastikan "  hanya jumlah yang berubah" '[ "$(sql "SELECT CONCAT_WS(\"|\",nama,jumlah,kondisi) FROM alat WHERE id=$ID1")" = "Alat Uji Diubah|4|Rusak" ]'
cek "PATCH tanpa field"                      422 "${ADM[@]}" "${J[@]}" -X PATCH "$A?id=$ID1" --data '{}'
cek "PATCH kondisi tidak valid"              422 "${ADM[@]}" "${J[@]}" -X PATCH "$A?id=$ID1" --data '{"kondisi":"Hilang"}'

cek "DELETE alat tanpa relasi"               204 "${ADM[@]}" -X DELETE "$A?id=$ID2"
pastikan "  baris hilang dari DB" '[ "$(sql "SELECT COUNT(*) FROM alat WHERE id=$ID2")" = 0 ]'
pastikan "  body 204 kosong" '[ ! -s "$TMP/body" ]'
cek "DELETE ulang (sudah tidak ada)"         404 "${ADM[@]}" -X DELETE "$A?id=$ID2"
cek "DELETE tanpa ?id"                       400 "${ADM[@]}" -X DELETE "$A"

# Kode tertinggi ($K4) dihapus -> generator MAX+1 akan menerbitkannya ulang; sequence tidak.
cek "DELETE alat dengan kode tertinggi ($K4)" 204 "${ADM[@]}" -X DELETE "$A?id=$ID4"
cek "POST setelah penghapusan"               201 "${ADM[@]}" "${J[@]}" -X POST "$A" --data "$BODY"
KODE5=$(grep -o '"kode_inventaris":"[^"]*"' "$TMP/body" | cut -d'"' -f4)
pastikan "  nomor lebih tinggi: $K5 (bukan $K4/$K2 yang dihapus)" '[ "$KODE5" = "$K5" ]' "(dapat $KODE5)"
pastikan "  kode terhapus tidak muncul lagi di tabel" '[ "$(sql "SELECT COUNT(*) FROM alat WHERE kode_inventaris IN (\"$K2\",\"$K4\")")" = 0 ]'
pastikan "  sequence = $((SEQ0+5))" '[ "$(sql "SELECT nilai_terakhir FROM urutan_kode WHERE nama=\"alat_inventaris\"")" = $((SEQ0+5)) ]'

echo; echo "== 4. Laporan - kirim formulir (publik) =="
TGL=$("$PHP" -r 'date_default_timezone_set("Asia/Makassar"); echo date("Y-m-d");')
LAP="{\"nama_pelapor\":\"Pelapor Uji\",\"identitas_nomor\":\"2440302001\",\"email_pelapor\":\"pelapor@uji.invalid\",\"kategori_fasilitas\":\"jaringan\",\"tingkat_urgensi\":\"tinggi\",\"jumlah_fasilitas\":2,\"lokasi_gedung\":\"Gedung SBSN, Lab 1\",\"tanggal_ditemukan\":\"$TGL\",\"deskripsi_laporan\":\"Switch lab mati total sejak pagi\",\"alat_id\":$ID1}"
cek "POST laporan JSON valid (tanpa login)"  201 "${J[@]}" -X POST "$L" --data "$LAP"
LID=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
pastikan "  respons tanpa data pribadi (email/NPM/nama)" '! grep -qE "pelapor@|2440302001|Pelapor Uji" "$TMP/body"'
pastikan "  laporan ada di DB, status Menunggu Verifikasi" '[ "$(sql "SELECT CONCAT_WS(\"|\",nama_pelapor,email_pelapor,status,alat_id) FROM laporan_kerusakan WHERE id=$LID")" = "Pelapor Uji|pelapor@uji.invalid|Menunggu Verifikasi|$ID1" ]'
pastikan "  riwayat awal tersimpan (NULL -> Menunggu Verifikasi)" '[ "$(sql "SELECT CONCAT_WS(\"|\",COUNT(*),IFNULL(MAX(status_lama),\"NULL\"),MAX(status_baru),IFNULL(MAX(diubah_oleh),\"NULL\")) FROM riwayat_status_laporan WHERE laporan_id=$LID")" = "1|NULL|Menunggu Verifikasi|NULL" ]'

# file uji: PNG 1x1 asli dan teks yang menyamar sebagai JPG
"$PHP" -r 'file_put_contents($argv[1], base64_decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="));' "$TMP/bukti.png"
printf '<?php echo "bukan gambar"; ?>' > "$TMP/palsu.jpg"
F=(-F nama_pelapor="Pelapor Form" -F identitas_nomor=2440302002 -F email_pelapor=form@uji.invalid -F kategori_fasilitas=sanitasi
   -F tingkat_urgensi=rendah -F jumlah_fasilitas=1 -F lokasi_gedung="Toilet Lt 2" -F tanggal_ditemukan="$TGL" -F deskripsi_laporan="Keran bocor terus menerus")
cek "POST laporan multipart + foto PNG"      201 "${F[@]}" -F "bukti_kerusakan=@$TMP/bukti.png" "$L"
LID2=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
BUKTI=$(sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE id=$LID2")
pastikan "  path bukti tersimpan & file ada di storage/" '[ -f "$ROOT/storage/$BUKTI" ]' "($BUKTI)"
cek "POST laporan multipart tanpa foto"      201 "${F[@]}" "$L"
cek "POST file palsu (.jpg berisi PHP)"      422 "${F[@]}" -F "bukti_kerusakan=@$TMP/palsu.jpg" "$L"
cek "POST field wajib kosong"                422 "${J[@]}" -X POST "$L" --data '{}'
pastikan "  9 field dilaporkan" '[ "$(grep -o "\"[a-z_]*\":\"[^\"]*wajib" "$TMP/body" | wc -l)" = 9 ]'
cek "POST kategori tidak valid"              422 "${J[@]}" -X POST "$L" --data "${LAP/\"jaringan\"/\"kebersihan\"}"
cek "POST urgensi tidak valid"               422 "${J[@]}" -X POST "$L" --data "${LAP/\"tinggi\"/\"darurat\"}"
cek "POST email tidak valid"                 422 "${J[@]}" -X POST "$L" --data "${LAP/pelapor@uji.invalid/bukan-email}"
cek "POST tanggal masa depan"                422 "${J[@]}" -X POST "$L" --data "${LAP/$TGL/2099-01-01}"
cek "POST alat_id tidak ada"                 422 "${J[@]}" -X POST "$L" --data "${LAP/\"alat_id\":$ID1/\"alat_id\":999999}"
cek "POST Content-Type text/plain"           400 -H 'Content-Type: text/plain' -X POST "$L" --data "$LAP"
cek "SQLi POST nama_pelapor disimpan literal" 201 "${J[@]}" -X POST "$L" --data "${LAP/Pelapor Uji/Robert\'); DROP TABLE laporan_kerusakan;--}"
pastikan "  tabel laporan utuh" '[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" -ge 3 ]'
JML_FILE=$(find "$ROOT/storage/bukti" -type f 2>/dev/null | wc -l | tr -d ' ')
JML_DB=$(sql "SELECT COUNT(*) FROM laporan_kerusakan WHERE bukti_kerusakan IS NOT NULL")
pastikan "  file palsu tidak tersimpan (jumlah file = baris ber-bukti)" '[ "$JML_FILE" = "$JML_DB" ]' "(file=$JML_FILE, db=$JML_DB)"

echo; echo "== 5. Laporan - pembacaan dibatasi =="
cek "GET daftar laporan tanpa login"         401 "$L"
cek "GET detail laporan tanpa login"         401 "$L?id=$LID"
cek "GET laporan oleh teknisi"               403 "${TEK[@]}" "$L"
cek "GET daftar laporan oleh admin"          200 "${ADM[@]}" "$L"
pastikan "  daftar tanpa email/NPM/deskripsi" '! grep -qE "email_pelapor|identitas_nomor|deskripsi_laporan" "$TMP/body"'
cek "GET detail laporan + riwayat (admin)"   200 "${ADM[@]}" "$L?id=$LID"
pastikan "  detail memuat riwayat" 'grep -q "\"riwayat\":\[{" "$TMP/body"'
cek "GET laporan ?status=tidak-ada (admin)"  422 "${ADM[@]}" "$L?status=Hilang"
cek "GET laporan id tidak ada (admin)"       404 "${ADM[@]}" "$L?id=999999"
cek "PUT laporan -> 405"                     405 "${ADM[@]}" -X PUT "$L?id=$LID"

echo; echo "== 6. Konflik relasi =="
cek "DELETE alat yang dirujuk laporan -> 409" 409 "${ADM[@]}" -X DELETE "$A?id=$ID1"
pastikan "  alat tetap ada" '[ "$(sql "SELECT COUNT(*) FROM alat WHERE id=$ID1")" = 1 ]'

echo; echo "== 7. Sesi akun yang dinonaktifkan =="
sql "UPDATE users SET status_akun='nonaktif' WHERE email='admin.http@uji.invalid'"
cek "Admin dinonaktifkan -> sesi lama ditolak" 401 "${ADM[@]}" -X DELETE "$A?id=$ID3"

# --- bersihkan data uji ----------------------------------------------
for f in $(sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE bukti_kerusakan IS NOT NULL"); do rm -f "$ROOT/storage/$f"; done
find "$ROOT/storage/bukti" -type d -empty -delete 2>/dev/null
sql "DELETE FROM riwayat_status_laporan; DELETE FROM laporan_kerusakan; DELETE FROM alat WHERE id > 10 OR kode_inventaris='UJI-MARKER'; DELETE FROM users WHERE email LIKE '%@uji.invalid'"
echo; echo "Data uji dibersihkan. alat=$(sql 'SELECT COUNT(*) FROM alat') laporan=$(sql 'SELECT COUNT(*) FROM laporan_kerusakan') users=$(sql 'SELECT COUNT(*) FROM users')"
echo "RINGKASAN HTTP: $LULUS LULUS / $GAGAL GAGAL / $((LULUS+GAGAL)) total (database: $DB)"
[ "$GAGAL" = 0 ]
