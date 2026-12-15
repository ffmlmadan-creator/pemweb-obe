#!/usr/bin/env bash
# =====================================================================
# SIPERKA - uji keamanan aplikasi (Tahap 9)
#   TEST_DB_NAME=siperka_api_test bash tests/uji_keamanan.sh
#
# Menulis data, karena itu HANYA terhadap DATABASE UJI (ditolak bila
# bukan, + cek baris penanda). Menjalankan server "php -S" sendiri:
#   :8084  database uji
#   :8083  database yang sengaja tidak ada (simulasi database mati)
# Akses file lewat Apache diuji terpisah oleh tests/uji_akses_file.sh.
# Seluruh data uji (termasuk file bukti) dibersihkan di akhir.
# =====================================================================
set -u
DB="${TEST_DB_NAME:-}"
case "$DB" in *test*) ;; *) echo "TOLAK: TEST_DB_NAME harus database uji"; exit 2 ;; esac
[ "$DB" = "pemweb_obe" ] && exit 2
MYSQL="${MYSQL:-/d/laragon/bin/mysql/mysql-5.7.33-winx64/bin/mysql.exe}"
PHP="${PHP:-/d/laragon/bin/php/php-8.4.25-Win32-vs17-x64/php.exe}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; TMPW="$(cygpath -m "$TMP" 2>/dev/null || echo "$TMP")"
sql() { "$MYSQL" -uroot -N "$DB" -e "$1" | tr -d '\015'; }

ADMIN="admin.keamanan@uji.invalid"; TEK="tek.keamanan@uji.invalid"; NON="nonaktif.keamanan@uji.invalid"
PIDS=()
mulai_server() { # port db
    env DB_NAME="$2" INTERNAL_EMAIL_ALLOWLIST="$ADMIN,$TEK,$NON" RATE_LIMIT_LOGIN_SUMBER=1000/900 RATE_LIMIT_LOGIN_AKUN=1000/900 \
        RATE_LIMIT_LAPORAN_SUMBER=1000/600 RATE_LIMIT_LAPORAN_PELAPOR=1000/600 \
        "$PHP" -d display_errors=0 -d log_errors=0 -d variables_order=EGPCS -S "127.0.0.1:$1" -t "$ROOT" >/dev/null 2>&1 &
    PIDS+=("$!")
}
selesai() {
    for p in "${PIDS[@]}"; do
        local w; w=$(cat "/proc/$p/winpid" 2>/dev/null)
        kill "$p" 2>/dev/null; [ -n "$w" ] && taskkill //F //PID "$w" >/dev/null 2>&1
    done
    rm -rf "$TMP"
}
trap selesai EXIT
mulai_server 8084 "$DB"
mulai_server 8083 "siperka_tidak_ada_test"
for port in 8084 8083; do for i in $(seq 1 30); do curl -s -o /dev/null "http://127.0.0.1:$port/api/health.php" && break; done; done

sql "INSERT IGNORE INTO alat (kode_inventaris,nama,kategori,jumlah,kondisi,lokasi) VALUES ('UJI-MARKER','MARKER-DB-UJI','Komputer',0,'Baik','-')"
curl -s "http://127.0.0.1:8084/api/alats.php" | grep -q '"MARKER-DB-UJI"' || { echo "TOLAK: server tidak memakai database uji"; exit 2; }
sql "DELETE FROM alat WHERE kode_inventaris='UJI-MARKER'; DELETE FROM batas_laju"
[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" = 0 ] || { echo "TOLAK: database uji belum bersih"; exit 2; }

LULUS=0; GAGAL=0
pastikan() { if eval "$2"; then LULUS=$((LULUS+1)); s=LULUS; else GAGAL=$((GAGAL+1)); s=GAGAL; fi; printf '%-5s %-74s %s\n' "$s" "$1" "${3:-}"; }
B="http://127.0.0.1:8084"
minta() { local url="$1"; shift; KODE=$(curl -s -o "$TMP/body" -D "$TMP/head" -w '%{http_code}' "$@" "$url"); }
J=(-H 'Content-Type: application/json')
jget() { "$PHP" -r '$d=json_decode(file_get_contents($argv[1]),true); foreach(explode(".",$argv[2]) as $k){ if(!is_array($d)||!array_key_exists($k,$d)){exit;} $d=$d[$k];} echo is_array($d)?json_encode($d):(string)$d;' "$TMPW/body" "$1"; }
PASS="Uji-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"
H=$("$PHP" -r 'echo password_hash($argv[1], PASSWORD_DEFAULT);' "$PASS")
sql "INSERT INTO users (nama,email,password_hash,role,status_akun) VALUES ('Admin Keamanan','$ADMIN','$H','admin','aktif'),('Teknisi Keamanan','$TEK','$H','teknisi','aktif'),('Nonaktif Keamanan','$NON','$H','admin','nonaktif')"
login() { minta "$B/api/login.php" "${J[@]}" -X POST --data "{\"email\":\"$1\",\"password\":\"$2\"}"; SID=$(grep -i '^Set-Cookie: SIPERKA_SESI=' "$TMP/head" | tail -1 | sed -E 's/^[^=]+=([^;]*).*/\1/' | tr -d '\r'); }
login "$ADMIN" "$PASS"; A=(-H "Cookie: SIPERKA_SESI=$SID")
login "$TEK" "$PASS"; T=(-H "Cookie: SIPERKA_SESI=$SID")
TGL=$("$PHP" -r 'date_default_timezone_set("Asia/Makassar"); echo date("Y-m-d");')
# Git Bash (MSYS) mengubah argumen yang mirip path (mis. "</script>" menjadi
# "<C:/Program Files/Git/script>"). Formulir dikirim tanpa konversi itu, sehingga
# semua path untuk curl di sini ditulis dalam format Windows ($TMPW).
lapor() { # lapor <curl -F args tambahan...> -> $KODE, body
    KODE=$(MSYS_NO_PATHCONV=1 curl -s -o "$TMPW/body" -D "$TMPW/head" -w '%{http_code}' -X POST --form-string "nama_pelapor=${NAMA:-Pelapor Keamanan}" -F identitas_nomor=2440302001 -F email_pelapor=keamanan@uji.invalid \
        -F kategori_fasilitas=jaringan -F tingkat_urgensi=tinggi -F jumlah_fasilitas=1 --form-string "lokasi_gedung=${LOKASI:-Lab Keamanan}" \
        -F "tanggal_ditemukan=$TGL" --form-string "deskripsi_laporan=${DESK:-Deskripsi uji keamanan cukup panjang}" "$@" "$B/api/laporan.php")
}
ALAT0=$(sql "SELECT COUNT(*) FROM alat"); USER0=$(sql "SELECT COUNT(*) FROM users")

echo "== 1. SQL Injection =="
login "' OR '1'='1' -- " "x"; a=$KODE; s1=$SID
login "$ADMIN' -- " "salah"; b=$KODE; s2=$SID
pastikan "Login dengan payload SQL (' OR '1'='1, komentar --) -> 401 tanpa session" '[ "$a$b" = 401401 ] && [ -z "$s1$s2" ]' "($a $b)"
minta "$B/api/alats.php?kategori=Jaringan'%20OR%20'1'='1"; a=$KODE
minta "$B/api/alats.php?id=1%20OR%201=1"; b=$KODE
minta "$B/api/alats.php?id=1;DROP%20TABLE%20alat"; c=$KODE
pastikan "Katalog: kategori/id berisi SQL -> 422/400 (bukan 200/500)" '[ "$a $b $c" = "422 400 400" ]' "($a $b $c)"
NAMA="Pelapor SQL" lapor; NAMA="Pelapor Lain" LOKASI="Gedung Rektorat" lapor
minta "$B/api/laporan.php?q=%27%20OR%201%3D1%20--%20" "${A[@]}"; a=$KODE$(jget meta.total)
minta "$B/api/laporan.php?q=%25%27%20UNION%20SELECT%20password_hash%20FROM%20users%20--%20" "${A[@]}"; b=$KODE$(jget meta.total); grep -q '\$2y\$' "$TMP/body" && b="BOCOR"
minta "$B/api/laporan.php?status=Selesai%27%20OR%20%271%27%3D%271" "${A[@]}"; c=$KODE
minta "$B/api/verifikasi.php?id=1%20OR%201%3D1" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Diverifikasi"}'; d=$KODE
minta "$B/api/tugas.php?q=%27%20OR%201%3D1%20--%20" "${T[@]}"; e=$KODE$(jget data)
pastikan "Admin/teknisi: payload SQL di q/status/id -> 0 hasil, 422, 400; tanpa kebocoran hash" '[ "$a|$b|$c|$d|$e" = "2000|2000|422|400|200[]" ]' "($a $b $c $d $e)"
pastikan "Setelah serangan: tabel alat & users utuh" '[ "$(sql "SELECT COUNT(*) FROM alat")" = "$ALAT0" ] && [ "$(sql "SELECT COUNT(*) FROM users")" = "$USER0" ]'

echo; echo "== 2. XSS (tersimpan sebagai teks, dikirim sebagai JSON) =="
NAMA='<script>alert("x")</script>' DESK='<img src=x onerror=alert(1)> kerusakan kabel' LOKASI='"><svg onload=alert(1)>' lapor; LX=$(jget data.id)
pastikan "Laporan berisi HTML/script diterima sebagai data biasa (201)" '[ "$KODE" = 201 ] && [ -n "$LX" ]'
pastikan "DB menyimpan teks apa adanya (tidak dieksekusi server, tidak diubah)" '[ "$(sql "SELECT nama_pelapor FROM laporan_kerusakan WHERE id=$LX")" = "<script>alert(\"x\")</script>" ]'
minta "$B/api/laporan.php?id=$LX" "${A[@]}"
pastikan "Detail dikirim sebagai application/json + nosniff (browser tidak merender HTML)" 'grep -qi "^Content-Type: application/json" "$TMP/head" && grep -qi "^X-Content-Type-Options: nosniff" "$TMP/head"'

echo; echo "== 3. Validasi upload bukti =="
"$PHP" -r '
$d=$argv[1];
file_put_contents("$d/shell.jpg", "<?php echo \"kode PHP berkedok gambar\"; ?>");
file_put_contents("$d/xss.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\"><script>alert(1)</script></svg>");
file_put_contents("$d/halaman.png", "<!DOCTYPE html><html><script>alert(1)</script></html>");
file_put_contents("$d/animasi.gif", base64_decode("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"));
$png = base64_decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==");
file_put_contents("$d/shell.php", $png);
file_put_contents("$d/polyglot.png", $png . "<?php echo 1; ?>");
file_put_contents("$d/besar.png", $png . str_repeat("\0", 10 * 1024 * 1024));
file_put_contents("$d/a.png", $png); file_put_contents("$d/b.png", $png);' "$TMPW"
F0=$(ls "$ROOT/storage/bukti" -R 2>/dev/null | grep -c '\.')
L0=$(sql "SELECT COUNT(*) FROM laporan_kerusakan")
for f in shell.jpg xss.svg halaman.png animasi.gif; do lapor -F "bukti_kerusakan=@$TMPW/$f"; K="${K:-}$KODE "; done
pastikan "PHP berkedok .jpg, SVG ber-script, HTML berkedok .png, GIF -> 422 semua" '[ "$K" = "422 422 422 422 " ]' "($K)"
lapor -F "bukti_kerusakan=@$TMPW/besar.png"; a=$KODE; grep -q "10 MB" "$TMP/body"; b=$?
pastikan "File > 10 MB -> 422 dengan pesan batas 10 MB" '[ "$a" = 422 ] && [ "$b" = 0 ]' "($a)"
lapor -F "bukti_kerusakan[]=@$TMPW/a.png" -F "bukti_kerusakan[]=@$TMPW/b.png"; a=$KODE
pastikan "Dua file sekaligus (array) -> 422" '[ "$a" = 422 ]' "($a)"
pastikan "Tidak ada laporan / file tersimpan dari upload yang ditolak" '[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" = "$L0" ] && [ "$(ls "$ROOT/storage/bukti" -R 2>/dev/null | grep -c "\.")" = "$F0" ]'
lapor -F "bukti_kerusakan=@$TMPW/shell.php"; LP=$(jget data.id)
pastikan "PNG asli bernama shell.php -> diterima, disimpan dengan nama acak .png (bukan .php)" '[ "$KODE" = 201 ] && sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE id=$LP" | grep -qE "^bukti/[0-9]{4}/[0-9]{2}/[a-f0-9]{32}\.png$"'
lapor -F "bukti_kerusakan=@$TMPW/polyglot.png"; LG=$(jget data.id)
minta "$B/api/bukti.php?laporan_id=$LG" "${A[@]}"
pastikan "Polyglot PNG+PHP: disimpan .png, disajikan image/png + nosniff + CSP sandbox (tidak dieksekusi)" '[ "$KODE" = 200 ] && grep -qi "^Content-Type: image/png" "$TMP/head" && grep -qi "sandbox" "$TMP/head" && grep -qi "nosniff" "$TMP/head" && sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE id=$LG" | grep -q "\.png$"'

echo; echo "== 4. Path traversal pada file bukti =="
minta "$B/api/bukti.php?laporan_id=../../.env" "${A[@]}"; a=$KODE
sql "UPDATE laporan_kerusakan SET bukti_kerusakan='../../.env' WHERE id=$LX"
minta "$B/api/bukti.php?laporan_id=$LX" "${A[@]}"; b=$KODE; grep -q "DB_" "$TMP/body" && b="BOCOR"
sql "UPDATE laporan_kerusakan SET bukti_kerusakan='bukti/2026/11/../../../.env' WHERE id=$LX"
minta "$B/api/bukti.php?laporan_id=$LX" "${A[@]}"; c=$KODE; grep -q "DB_" "$TMP/body" && c="BOCOR"
sql "UPDATE laporan_kerusakan SET bukti_kerusakan=NULL WHERE id=$LX"
pastikan "Traversal di parameter -> 400; path DB dimanipulasi (../.env) -> 404 tanpa isi file" '[ "$a $b $c" = "400 404 404" ]' "($a $b $c)"

echo; echo "== 5. Kebocoran informasi =="
minta "http://127.0.0.1:8083/api/alats.php"
pastikan "Database mati -> 500 JSON pesan umum + ref; tanpa SQLSTATE/PDO/path/kredensial" '[ "$KODE" = 500 ] && grep -q "\"ref\"" "$TMP/body" && ! grep -qiE "SQLSTATE|PDO|mysql|root|D:\\\\\\\\|laragon|\\.php" "$TMP/body"' "$(head -c 110 "$TMP/body")"
minta "$B/api/login.php" "${J[@]}" -X POST --data '{"email":'; a=$KODE
minta "$B/api/me.php" -X PUT; b=$KODE; grep -qi "^Allow: GET" "$TMP/head"; c=$?
pastikan "JSON rusak -> 400 umum; method tidak didukung (PUT me.php) -> 405 + Allow: GET" '[ "$a" = 400 ] && [ "$b" = 405 ] && [ "$c" = 0 ]' "($a $b)"
KB=""
for u in "api/me.php" "api/laporan.php?id=$LP" "api/laporan.php" "api/teknisi.php" "api/ringkasan.php"; do minta "$B/$u" "${A[@]}"; grep -qiE "password|\\\$2y\\\$|sidik" "$TMP/body" && KB="$KB $u"; done
login "$ADMIN" "$PASS"; grep -qiE "password|\\\$2y\\\$|sidik" "$TMP/body" && KB="$KB login"
pastikan "Respons login/me/laporan/teknisi/ringkasan tanpa password, hash, atau sidik" '[ -z "$KB" ]' "$KB"
X=""
for u in api/health.php api/alats.php api/me.php api/ "api/laporan.php?id=$LP"; do minta "$B/$u" "${A[@]}"; grep -qi "^X-Powered-By:" "$TMP/head" && X="$X $u"; done
pastikan "Header X-Powered-By (versi PHP) tidak dikirim API" '[ -z "$X" ]' "$X"

echo; echo "== 6. Session & akun =="
login "$ADMIN" "$PASS"; S2=$SID
minta "$B/api/me.php" -H "Cookie: SIPERKA_SESI=$S2"; a=$KODE
minta "$B/api/logout.php" -X POST -H "Cookie: SIPERKA_SESI=$S2"; b=$KODE
minta "$B/api/me.php" -H "Cookie: SIPERKA_SESI=$S2"; c=$KODE
minta "$B/api/laporan.php" -H "Cookie: SIPERKA_SESI=$S2"; d=$KODE
pastikan "Session setelah logout tidak dapat dipakai lagi (me & laporan -> 401)" '[ "$a $b $c $d" = "200 200 401 401" ]' "($a $b $c $d)"
login "$NON" "$PASS"
pastikan "Akun nonaktif (password benar, ada di allowlist) -> 401 tanpa session" '[ "$KODE" = 401 ] && [ -z "$SID" ]'
minta "$B/api/tugas.php" "${A[@]}"; a=$KODE
minta "$B/api/ringkasan.php" "${T[@]}"; b=$KODE
pastikan "Role silang: admin -> tugas.php 403; teknisi -> ringkasan.php 403" '[ "$a$b" = 403403 ]' "($a $b)"

# --- bersihkan -----------------------------------------------------------
for f in $(sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE bukti_kerusakan IS NOT NULL"); do rm -f "$ROOT/storage/$f"; done
find "$ROOT/storage/bukti" -type d -empty -delete 2>/dev/null
sql "DELETE FROM riwayat_status_laporan; DELETE FROM penugasan_teknisi; DELETE FROM idempotensi_laporan; DELETE FROM laporan_kerusakan;
     DELETE FROM batas_laju; DELETE FROM users WHERE email LIKE '%.keamanan@uji.invalid'"
echo; echo "Data uji dibersihkan. users=$(sql 'SELECT COUNT(*) FROM users') laporan=$(sql 'SELECT COUNT(*) FROM laporan_kerusakan')"
echo "RINGKASAN KEAMANAN: $LULUS LULUS / $GAGAL GAGAL / $((LULUS+GAGAL)) total (database: $DB)"
[ "$GAGAL" = 0 ]
