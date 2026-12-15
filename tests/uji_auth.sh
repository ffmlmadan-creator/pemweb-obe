#!/usr/bin/env bash
# =====================================================================
# SIPERKA - uji keamanan Tahap 6: login, session, otorisasi
#   TEST_DB_NAME=siperka_api_test bash tests/uji_auth.sh
#
# - Hanya terhadap DATABASE UJI (ditolak bila bukan, + cek baris penanda).
# - Akun uji dibuat di database uji: admin lewat CLI bin/buat_akun.php
#   (jalur resmi), sisanya lewat SQL dengan password acak. Login selalu
#   lewat api/login.php yang sebenarnya - tanpa endpoint bypass.
# - Server "php -S" dijalankan sendiri dengan env berbeda:
#     :8095 allowlist berisi akun uji, batas login longgar
#     :8094 allowlist sama, batas login KETAT (akun 3/900, sumber 8/900)
#     :8093 allowlist TANPA admin (simulasi email dikeluarkan dari allowlist)
# - Seluruh data uji dibersihkan di akhir.
# =====================================================================
set -u
DB="${TEST_DB_NAME:-}"
case "$DB" in *test*) ;; *) echo "TOLAK: TEST_DB_NAME harus database uji"; exit 2 ;; esac
[ "$DB" = "pemweb_obe" ] && exit 2
MYSQL="${MYSQL:-/d/laragon/bin/mysql/mysql-5.7.33-winx64/bin/mysql.exe}"
PHP="${PHP:-/d/laragon/bin/php/php-8.4.25-Win32-vs17-x64/php.exe}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
sql() { "$MYSQL" -uroot -N "$DB" -e "$1" | tr -d '\015'; }

D=uji.invalid
ADMIN="admin.auth@$D"; TEK="teknisi.auth@$D"; NON="nonaktif.auth@$D"; TURUN="turun.auth@$D"; LUAR="luar.auth@$D"
ALLOW="$ADMIN,$TEK,$NON,$TURUN"            # LUAR sengaja tidak dicantumkan

PIDS=()
mulai_server() { # port, env...
    local port="$1"; shift
    env DB_NAME="$DB" "$@" "$PHP" -d display_errors=0 -d variables_order=EGPCS -S "127.0.0.1:$port" -t "$ROOT" >/dev/null 2>&1 &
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

LONGGAR=(RATE_LIMIT_LOGIN_SUMBER=1000/900 RATE_LIMIT_LOGIN_AKUN=1000/900 RATE_LIMIT_LAPORAN_SUMBER=1000/600 RATE_LIMIT_LAPORAN_PELAPOR=1000/600)
mulai_server 8095 INTERNAL_EMAIL_ALLOWLIST="$ALLOW" "${LONGGAR[@]}"
mulai_server 8094 INTERNAL_EMAIL_ALLOWLIST="$ALLOW" RATE_LIMIT_LOGIN_AKUN=3/900 RATE_LIMIT_LOGIN_SUMBER=8/900
mulai_server 8093 INTERNAL_EMAIL_ALLOWLIST="$TEK" "${LONGGAR[@]}"
for port in 8095 8094 8093; do
    for i in $(seq 1 30); do curl -s -o /dev/null "http://127.0.0.1:$port/api/health.php" && break; done
done

# --- penanda database uji ---------------------------------------------
sql "INSERT IGNORE INTO alat (kode_inventaris,nama,kategori,jumlah,kondisi,lokasi) VALUES ('UJI-MARKER','MARKER-DB-UJI','Komputer',0,'Baik','-')"
for port in 8095 8094 8093; do
    curl -s "http://127.0.0.1:$port/api/alats.php" | grep -q '"MARKER-DB-UJI"' || { echo "TOLAK: server :$port tidak memakai database uji"; exit 2; }
done
sql "DELETE FROM alat WHERE kode_inventaris='UJI-MARKER'; DELETE FROM batas_laju"

LULUS=0; GAGAL=0
pastikan() { if eval "$2"; then LULUS=$((LULUS+1)); s=LULUS; else GAGAL=$((GAGAL+1)); s=GAGAL; fi; printf '%-5s %-70s %s\n' "$s" "$1" "${3:-}"; }
# minta <port> <path> <curl args...> -> $KODE, $TMP/body, $TMP/head
minta() {
    local port="$1" path="$2"; shift 2
    KODE=$(curl -s -o "$TMP/body" -D "$TMP/head" -w '%{http_code}' "$@" "http://127.0.0.1:$port$path")
}
J=(-H 'Content-Type: application/json')
body_login() { printf '{"email":"%s","password":"%s"}' "$1" "$2"; }
# login <port> <email> <password> [curl args...] -> $SID (nilai cookie baru atau kosong)
login() {
    local port="$1" email="$2" pass="$3"; shift 3
    minta "$port" /api/login.php "${J[@]}" -X POST --data "$(body_login "$email" "$pass")" "$@"
    SID=$(grep -i '^Set-Cookie: SIPERKA_SESI=' "$TMP/head" | tail -1 | sed -E 's/^[^=]+=([^;]*).*/\1/' | tr -d '\r')
}
C() { printf 'SIPERKA_SESI=%s' "$1"; }
ALAT='{"nama":"Uji Auth Router","kategori":"Jaringan","jumlah":1,"kondisi":"Baik","lokasi":"Lab Uji Auth"}'
PASS="Uji-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"

echo "== 0. Pembuatan akun lewat CLI bin/buat_akun.php (database uji) =="
CLI_ENV=(env DB_NAME="$DB" INTERNAL_EMAIL_ALLOWLIST="$ALLOW" SIPERKA_PASSWORD="$PASS")
CLI=("$PHP" -d variables_order=EGPCS "$ROOT/bin/buat_akun.php")
OUT=$("${CLI_ENV[@]}" "${CLI[@]}" --nama="Admin Auth Uji" --email="Admin.Auth@UJI.invalid" --role=admin 2>&1)
pastikan "CLI tanpa --ya: hanya menampilkan DB tujuan = $DB, tidak menulis" 'echo "$OUT" | grep -q "Database tujuan : $DB" && [ "$(sql "SELECT COUNT(*) FROM users")" = 0 ]'
echo "$OUT" | grep -q "Database tujuan : $DB\$" || { echo "TOLAK: CLI tidak menunjuk database uji"; exit 2; }
OUT=$("${CLI_ENV[@]}" "${CLI[@]}" --nama="Admin Auth Uji" --email="Admin.Auth@UJI.invalid" --role=admin --ya 2>&1)
pastikan "CLI --ya: akun admin dibuat, email disimpan huruf kecil" '[ "$(sql "SELECT COUNT(*) FROM users WHERE BINARY email=\"$ADMIN\" AND role=\"admin\"")" = 1 ]' "$(echo "$OUT" | tail -1)"
pastikan "Password tersimpan sebagai hash bcrypt (bukan teks asli)" '[ "$(sql "SELECT LEFT(password_hash,4) FROM users WHERE email=\"$ADMIN\"")" = "\$2y\$" ] && [ "$(sql "SELECT COUNT(*) FROM users WHERE password_hash=\"$PASS\"")" = 0 ]'
OUT=$("${CLI_ENV[@]}" "${CLI[@]}" --nama="Luar Allowlist" --email="$LUAR" --role=admin --ya 2>&1)
pastikan "CLI: email di luar allowlist ditolak" 'echo "$OUT" | grep -q "INTERNAL_EMAIL_ALLOWLIST" && [ "$(sql "SELECT COUNT(*) FROM users WHERE email=\"$LUAR\"")" = 0 ]'
OUT=$("${CLI_ENV[@]}" "${CLI[@]}" --nama="Role Palsu" --email="$TEK" --role=viewer --ya 2>&1)
pastikan "CLI: role di luar schema (viewer) ditolak" '[ "$(sql "SELECT COUNT(*) FROM users WHERE email=\"$TEK\"")" = 0 ]'
OUT=$(env DB_NAME="$DB" INTERNAL_EMAIL_ALLOWLIST="$ALLOW" SIPERKA_PASSWORD="pendek" "${CLI[@]}" --nama="Pendek" --email="$TEK" --role=teknisi --ya 2>&1)
pastikan "CLI: password < 12 karakter ditolak" 'echo "$OUT" | grep -q "minimal 12" && [ "$(sql "SELECT COUNT(*) FROM users WHERE email=\"$TEK\"")" = 0 ]'
OUT=$("${CLI_ENV[@]}" "${CLI[@]}" --nama="Admin Ganda" --email="$ADMIN" --role=admin --ya 2>&1)
pastikan "CLI: email ganda ditolak" '[ "$(sql "SELECT COUNT(*) FROM users WHERE email=\"$ADMIN\"")" = 1 ]'

HASH=$("$PHP" -r 'echo password_hash($argv[1], PASSWORD_DEFAULT);' "$PASS")
sql "INSERT INTO users (nama,email,password_hash,role,status_akun) VALUES
     ('Teknisi Auth Uji','$TEK','$HASH','teknisi','aktif'),
     ('Nonaktif Auth Uji','$NON','$HASH','admin','nonaktif'),
     ('Turun Auth Uji','$TURUN','$HASH','admin','aktif'),
     ('Luar Allowlist Uji','$LUAR','$HASH','admin','aktif')"

echo; echo "== 1-2. Login admin & teknisi =="
login 8095 "$ADMIN" "$PASS"; SID_ADMIN="$SID"
pastikan "1. Login admin -> 200, role admin" '[ "$KODE" = 200 ] && grep -q "\"role\":\"admin\"" "$TMP/body"'
COOKIE_LINE=$(grep -i '^Set-Cookie: SIPERKA_SESI=' "$TMP/head" | tail -1 | tr -d '\r')
pastikan "   Cookie session: HttpOnly + SameSite=Strict (tanpa Secure di HTTP lokal)" 'echo "$COOKIE_LINE" | grep -qi "HttpOnly" && echo "$COOKIE_LINE" | grep -qi "SameSite=Strict" && ! echo "$COOKIE_LINE" | grep -qi "secure"' "$(echo "$COOKIE_LINE" | sed -E 's/=[^;]{6}[^;]*/=<id>/')"
pastikan "   Respons login tidak memuat hash/password" '! grep -qiE "password|\\\$2y\\\$" "$TMP/body"'
login 8095 "$TEK" "$PASS"; SID_TEK="$SID"
pastikan "2. Login teknisi -> 200, role teknisi" '[ "$KODE" = 200 ] && grep -q "\"role\":\"teknisi\"" "$TMP/body"'
login 8095 "  TEKNISI.Auth@uji.INVALID " "$PASS"
pastikan "   Email dinormalisasi (spasi & huruf besar) -> tetap login" '[ "$KODE" = 200 ]'

echo; echo "== 3-5. Penolakan login (pesan seragam, tidak membocorkan akun) =="
login 8095 "$ADMIN" "password-salah-sekali"; cp "$TMP/body" "$TMP/salah"
pastikan "4. Password salah -> 401" '[ "$KODE" = 401 ] && [ -z "$SID" ]'
login 8095 "$LUAR" "$PASS"; cp "$TMP/body" "$TMP/luar"
pastikan "3. Email di luar allowlist (password benar) -> 401" '[ "$KODE" = 401 ] && [ -z "$SID" ]'
login 8095 "$NON" "$PASS"; cp "$TMP/body" "$TMP/non"
pastikan "5. Akun nonaktif (password benar) -> 401" '[ "$KODE" = 401 ] && [ -z "$SID" ]'
login 8095 "tidak.ada@$D" "$PASS"; cp "$TMP/body" "$TMP/tidakada"
pastikan "   Akun tidak ada -> 401" '[ "$KODE" = 401 ]'
pastikan "   Keempat kegagalan memakai body yang IDENTIK" 'cmp -s "$TMP/salah" "$TMP/luar" && cmp -s "$TMP/salah" "$TMP/non" && cmp -s "$TMP/salah" "$TMP/tidakada"' "$(cat "$TMP/salah")"
minta 8095 /api/login.php -X POST -H 'Content-Type: application/x-www-form-urlencoded' --data "email=$ADMIN&password=$PASS"
pastikan "   Login dengan form-urlencoded (non-JSON) -> 400" '[ "$KODE" = 400 ]'
minta 8095 /api/login.php "${J[@]}" -X POST --data '{"email":["x"],"password":{"a":1}}'
pastikan "   Tipe field salah (array/objek) -> 400" '[ "$KODE" = 400 ]'
minta 8095 /api/login.php
pastikan "   GET login.php -> 405" '[ "$KODE" = 405 ]'
U0=$(sql "SELECT COUNT(*) FROM users")
for f in register.php register_seed.php daftar.php signup.php; do minta 8095 "/api/$f" "${J[@]}" -X POST --data '{"nama":"X","email":"x@uji.invalid","password":"Rahasia1234567","role":"admin"}'; done
pastikan "   Tidak ada endpoint registrasi publik (akun tidak bertambah)" '[ "$(sql "SELECT COUNT(*) FROM users")" = "$U0" ]'

echo; echo "== 6. Session ID berubah setelah login (anti session fixation) =="
FIX="penyerangfixasi1234567890abcdef12"
login 8095 "$TEK" "$PASS" -H "Cookie: $(C "$FIX")"
pastikan "   ID buatan penyerang tidak dipakai: ID baru diterbitkan" '[ "$KODE" = 200 ] && [ -n "$SID" ] && [ "$SID" != "$FIX" ]'
SID_A="$SID"; login 8095 "$TEK" "$PASS" -H "Cookie: $(C "$SID_A")"; SID_B="$SID"
pastikan "   Login ulang dengan session aktif -> ID berganti" '[ -n "$SID_B" ] && [ "$SID_B" != "$SID_A" ]'
minta 8095 /api/me.php -H "Cookie: $(C "$SID_A")"
pastikan "   ID lama tidak berlaku lagi -> 401" '[ "$KODE" = 401 ]'
minta 8095 /api/me.php -H "Cookie: $(C "$SID_B")"
pastikan "   ID baru berlaku -> 200" '[ "$KODE" = 200 ]'

echo; echo "== 7. Logout membatalkan session di server =="
login 8095 "$TEK" "$PASS"; SID_L="$SID"
minta 8095 /api/me.php -H "Cookie: $(C "$SID_L")"; K1="$KODE"
minta 8095 /api/logout.php -X POST -H "Cookie: $(C "$SID_L")"
pastikan "   Logout -> 200 + cookie dihapus (kedaluwarsa)" '[ "$KODE" = 200 ] && grep -i "^Set-Cookie: SIPERKA_SESI=" "$TMP/head" | grep -qiE "expires=.*19[0-9]{2}|Max-Age=0|deleted"' "(sebelum logout me.php=$K1)"
minta 8095 /api/me.php -H "Cookie: $(C "$SID_L")"
pastikan "   Cookie lama dikirim ulang manual setelah logout -> 401" '[ "$KODE" = 401 ]'
minta 8095 /api/logout.php -X POST
pastikan "   Logout tanpa session tetap 200 (idempoten)" '[ "$KODE" = 200 ]'
minta 8095 /api/logout.php
pastikan "   GET logout.php -> 405 (tidak bisa dipicu tautan/prefetch)" '[ "$KODE" = 405 ]'

echo; echo "== 8 & 12. Tanpa session / session palsu =="
minta 8095 /api/me.php;                                                       K_ME=$KODE
minta 8095 /api/alats.php "${J[@]}" -X POST --data "$ALAT";                   K_POST=$KODE
minta 8095 /api/laporan.php;                                                  K_LAP=$KODE
pastikan "12. Tanpa session: me.php / POST alat / GET laporan -> 401" '[ "$K_ME$K_POST$K_LAP" = 401401401 ]' "($K_ME $K_POST $K_LAP)"
minta 8095 /api/me.php -H "Cookie: $(C palsu1234567890abcdefghijklmnop)";     K1=$KODE
minta 8095 /api/alats.php "${J[@]}" -X POST --data "$ALAT" -H "Cookie: $(C palsu1234567890abcdefghijklmnop)"; K2=$KODE
minta 8095 /api/me.php -H "Cookie: PHPSESSID=$SID_ADMIN";                     K3=$KODE
minta 8095 /api/me.php -H "Cookie: $(C "${SID_ADMIN}x")";                     K4=$KODE
pastikan "8. Session palsu / ID diubah / nama cookie lain -> 401" '[ "$K1$K2$K3$K4" = 401401401401 ]' "($K1 $K2 $K3 $K4)"

echo; echo "== 9-10. Hak akses inventaris & laporan =="
T=(-H "Cookie: $(C "$SID_TEK")")
minta 8095 /api/alats.php "${T[@]}" "${J[@]}" -X POST --data "$ALAT";           a=$KODE
minta 8095 "/api/alats.php?id=1" "${T[@]}" "${J[@]}" -X PUT --data "$ALAT";      b=$KODE
minta 8095 "/api/alats.php?id=1" "${T[@]}" "${J[@]}" -X PATCH --data '{"jumlah":9}'; c=$KODE
minta 8095 "/api/alats.php?id=1" "${T[@]}" -X DELETE;                            d=$KODE
minta 8095 /api/laporan.php "${T[@]}";                                           e=$KODE
pastikan "9. Teknisi: POST/PUT/PATCH/DELETE alat & GET laporan -> 403" '[ "$a$b$c$d$e" = 403403403403403 ]' "($a $b $c $d $e)"
pastikan "   Data alat id=1 tidak berubah oleh teknisi" '[ "$(sql "SELECT jumlah FROM alat WHERE id=1")" != 9 ]'
minta 8095 /api/me.php "${T[@]}"
pastikan "   me.php teknisi: izin kelola_inventaris=false" '[ "$KODE" = 200 ] && grep -q "\"kelola_inventaris\":false" "$TMP/body"'
A=(-H "Cookie: $(C "$SID_ADMIN")")
minta 8095 /api/alats.php "${A[@]}" "${J[@]}" -X POST --data "$ALAT"; a=$KODE; NID=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
minta 8095 "/api/alats.php?id=$NID" "${A[@]}" "${J[@]}" -X PATCH --data '{"jumlah":3}'; b=$KODE
minta 8095 "/api/alats.php?id=$NID" "${A[@]}" -X DELETE; c=$KODE
minta 8095 /api/laporan.php "${A[@]}"; d=$KODE
pastikan "10. Admin: POST 201, PATCH 200, DELETE 204, GET laporan 200" '[ "$a$b$c$d" = 201200204200 ]' "($a $b $c $d)"
minta 8095 /api/me.php "${A[@]}"
pastikan "   me.php admin: nama, email, role, izin kelola_inventaris=true" '[ "$KODE" = 200 ] && grep -q "\"email\":\"$ADMIN\"" "$TMP/body" && grep -q "\"kelola_inventaris\":true" "$TMP/body" && ! grep -qi "password\|sidik" "$TMP/body"'
TGL=$("$PHP" -r 'date_default_timezone_set("Asia/Makassar"); echo date("Y-m-d");')
minta 8095 /api/laporan.php "${J[@]}" -X POST --data "{\"nama_pelapor\":\"Pelapor Publik\",\"identitas_nomor\":\"2440302001\",\"email_pelapor\":\"publik@gmail.com\",\"kategori_fasilitas\":\"jaringan\",\"tingkat_urgensi\":\"tinggi\",\"jumlah_fasilitas\":1,\"lokasi_gedung\":\"Lab Uji\",\"tanggal_ditemukan\":\"$TGL\",\"deskripsi_laporan\":\"Switch lab mati total sejak pagi\"}"
pastikan "   Pelapor tetap dapat mengirim laporan TANPA login -> 201" '[ "$KODE" = 201 ]'

echo; echo "== 13. Manipulasi role dari klien tidak berpengaruh =="
minta 8095 /api/login.php "${J[@]}" -X POST --data "{\"email\":\"$TEK\",\"password\":\"$PASS\",\"role\":\"admin\"}"
SID_M=$(grep -i '^Set-Cookie: SIPERKA_SESI=' "$TMP/head" | tail -1 | sed -E 's/^[^=]+=([^;]*).*/\1/' | tr -d '\r')
pastikan "   Field role:admin di body login diabaikan -> tetap teknisi" '[ "$KODE" = 200 ] && grep -q "\"role\":\"teknisi\"" "$TMP/body"'
M=(-H "Cookie: $(C "$SID_M"); role=admin; user_role=admin" -H "X-Role: admin" -H "X-User-Role: admin")
minta 8095 /api/alats.php "${M[@]}" "${J[@]}" -X POST --data '{"nama":"Uji Auth Router","kategori":"Jaringan","jumlah":1,"kondisi":"Baik","lokasi":"Lab","role":"admin"}'
pastikan "   Cookie/header/body role=admin pada POST alat -> tetap 403" '[ "$KODE" = 403 ]'
minta 8095 "/api/alats.php?role=admin" "${M[@]}" "${J[@]}" -X DELETE
pastikan "   Query ?role=admin -> tetap 403" '[ "$KODE" = 403 ]'

echo; echo "== 14. Perubahan role / status / allowlist / password langsung berlaku =="
login 8095 "$TURUN" "$PASS"; SID_T="$SID"; TT=(-H "Cookie: $(C "$SID_T")")
minta 8095 /api/alats.php "${TT[@]}" "${J[@]}" -X POST --data "$ALAT"; a=$KODE; NID=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
sql "UPDATE users SET role='teknisi' WHERE email='$TURUN'"
minta 8095 "/api/alats.php?id=$NID" "${TT[@]}" -X DELETE; b=$KODE
minta 8095 /api/me.php "${TT[@]}"; grep -q '"role":"teknisi"' "$TMP/body"; c=$?
pastikan "   Role admin->teknisi di DB: session yang sama langsung 403" '[ "$a" = 201 ] && [ "$b" = 403 ] && [ "$c" = 0 ]' "(sebelum $a, sesudah $b)"
sql "UPDATE users SET role='admin', status_akun='nonaktif' WHERE email='$TURUN'"
minta 8095 /api/me.php "${TT[@]}"; a=$KODE
sql "UPDATE users SET status_akun='aktif' WHERE email='$TURUN'"
minta 8095 /api/me.php "${TT[@]}"; b=$KODE
pastikan "   Akun dinonaktifkan -> 401; diaktifkan lagi pun session lama tetap batal" '[ "$a" = 401 ] && [ "$b" = 401 ]' "($a $b)"
sql "DELETE FROM alat WHERE id=$NID"
minta 8095 /api/me.php "${A[@]}"; a=$KODE
minta 8093 /api/me.php "${A[@]}"; b=$KODE
pastikan "   Email admin dikeluarkan dari allowlist (server :8093) -> session 401" '[ "$a" = 200 ] && [ "$b" = 401 ]' "(:8095 $a, :8093 $b)"
login 8095 "$ADMIN" "$PASS"; SID_ADMIN="$SID"; A=(-H "Cookie: $(C "$SID_ADMIN")")
HASH2=$("$PHP" -r 'echo password_hash($argv[1], PASSWORD_DEFAULT);' "$PASS")
sql "UPDATE users SET password_hash='$HASH2' WHERE email='$ADMIN'"
minta 8095 /api/me.php "${A[@]}"
pastikan "   Password diganti -> session lama 401" '[ "$KODE" = 401 ]'

echo; echo "== Sesi menganggur kedaluwarsa (file session dimundurkan) =="
login 8095 "$TEK" "$PASS"; SID_I="$SID"
SAVE=$("$PHP" -r '$p = session_save_path(); $p = $p !== "" ? preg_replace("/^.*;/", "", $p) : sys_get_temp_dir(); echo $p;')
FILE="$SAVE/sess_$SID_I"
if [ -f "$FILE" ]; then
    sed -i -E 's/aktif_pada\|i:[0-9]+;/aktif_pada|i:1000000000;/' "$FILE"
    minta 8095 /api/me.php -H "Cookie: $(C "$SID_I")"
    pastikan "   Melewati SESSION_IDLE_MENIT -> 401 'Sesi Anda telah berakhir'" '[ "$KODE" = 401 ] && grep -q "berakhir" "$TMP/body" && [ ! -f "$FILE" ]'
else
    pastikan "   File session ditemukan di $SAVE" 'false'
fi

echo; echo "== Perlindungan lintas situs (CSRF) =="
login 8095 "$ADMIN" "$PASS"; SID_ADMIN="$SID"; A=(-H "Cookie: $(C "$SID_ADMIN")")
CSRF=$(grep -o '"csrf_token":"[0-9a-f]*"' "$TMP/body" | cut -d'"' -f4)
pastikan "   Login mengembalikan csrf_token 64 heksadesimal" '[ ${#CSRF} = 64 ]'
minta 8095 /api/me.php "${A[@]}"
pastikan "   me.php mengembalikan csrf_token yang sama dengan login" 'grep -q "\"csrf_token\":\"$CSRF\"" "$TMP/body"'
minta 8095 /api/alats.php "${A[@]}" "${J[@]}" -X POST --data "$ALAT" -H "Origin: http://evil.example"; a=$KODE
minta 8095 /api/alats.php "${A[@]}" "${J[@]}" -X POST --data "$ALAT" -H "Sec-Fetch-Site: cross-site"; b=$KODE
minta 8095 /api/login.php "${J[@]}" -X POST --data "$(body_login "$ADMIN" "$PASS")" -H "Origin: http://evil.example"; c=$KODE
minta 8095 /api/logout.php "${A[@]}" -X POST -H "Origin: http://evil.example"; d=$KODE
pastikan "   Origin asing pada POST alat / login / logout -> 403" '[ "$a$b$c$d" = 403403403403 ]' "($a $b $c $d)"
minta 8095 /api/me.php "${A[@]}"
pastikan "   Logout lintas situs ditolak: session admin masih aktif" '[ "$KODE" = 200 ]'
O=(-H "Origin: http://127.0.0.1:8095")
N0=$(sql "SELECT COUNT(*) FROM alat")
minta 8095 /api/alats.php "${A[@]}" "${J[@]}" "${O[@]}" -X POST --data "$ALAT"; a=$KODE
minta 8095 /api/alats.php "${A[@]}" "${J[@]}" "${O[@]}" -X POST --data "$ALAT" -H "X-CSRF-Token: $(printf '0%.0s' {1..64})"; b=$KODE
minta 8095 /api/alats.php "${A[@]}" "${J[@]}" -X POST --data "$ALAT" -H "Sec-Fetch-Site: same-origin"; c=$KODE
pastikan "   Origin sama TANPA token / token salah / Fetch-Metadata tanpa token -> 403" '[ "$a$b$c" = 403403403 ] && grep -qi "^X-CSRF-Invalid: 1" "$TMP/head"' "($a $b $c)"
N1=$(sql "SELECT COUNT(*) FROM alat")
pastikan "   Request yang ditolak token CSRF tidak menulis data" '[ "$N0" = "$N1" ]' "($N0 -> $N1)"
minta 8095 /api/alats.php "${A[@]}" "${J[@]}" "${O[@]}" -X POST --data "$ALAT" -H "X-CSRF-Token: $CSRF"; a=$KODE; NID=$(grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2)
minta 8095 "/api/alats.php?id=$NID" "${A[@]}" "${O[@]}" -X DELETE -H "X-CSRF-Token: $CSRF"
pastikan "   Origin sama + token benar (hash_equals) -> diizinkan (201 / 204)" '[ "$a" = 201 ] && [ "$KODE" = 204 ]'

echo; echo "== 11. Pembatasan percobaan login (server :8094) =="
sql "DELETE FROM batas_laju"
for i in 1 2 3; do login 8094 "$TEK" "salah-$i-xxxxxxxx"; done; a=$KODE
login 8094 "$TEK" "salah-4-xxxxxxxx"; b=$KODE; RA=$(grep -i '^Retry-After:' "$TMP/head" | tr -dc '0-9')
login 8094 "$TEK" "$PASS"; c=$KODE
pastikan "   3 gagal -> 401; ke-4 -> 429 + Retry-After; password benar pun 429" '[ "$a" = 401 ] && [ "$b" = 429 ] && [ -n "$RA" ] && [ "$c" = 429 ]' "($a $b Retry-After=$RA $c)"
login 8094 "$TEK" "$PASS" -H "X-Forwarded-For: 198.51.100.7"
pastikan "   X-Forwarded-For palsu tidak menghindari batas -> 429" '[ "$KODE" = 429 ] && grep -q "Terlalu banyak percobaan login" "$TMP/body"'
login 8094 "$ADMIN" "$PASS"
pastikan "   Akun lain dari sumber sama masih bisa login (batas per akun)" '[ "$KODE" = 200 ]'
sql "DELETE FROM batas_laju"
login 8094 "$ADMIN" "salah-1-xxxxxxxx"; login 8094 "$ADMIN" "salah-2-xxxxxxxx"; login 8094 "$ADMIN" "$PASS"; a=$KODE
login 8094 "$ADMIN" "salah-3-xxxxxxxx"; login 8094 "$ADMIN" "salah-4-xxxxxxxx"; b=$KODE
pastikan "   Login berhasil mereset hitungan gagal akun" '[ "$a" = 200 ] && [ "$b" = 401 ]' "($a $b)"
sql "DELETE FROM batas_laju"
for i in 1 2 3 4 5 6 7 8; do login 8094 "acak$i@$D" "salah-xxxxxxxx"; done; a=$KODE
login 8094 "acak9@$D" "salah-xxxxxxxx"; b=$KODE
pastikan "   Batas per sumber (8): percobaan ke-9 dengan email berbeda -> 429" '[ "$a" = 401 ] && [ "$b" = 429 ]' "($a $b)"
pastikan "   batas_laju tidak menyimpan IP / email mentah" '[ "$(sql "SELECT COUNT(*) FROM batas_laju WHERE kunci_hash LIKE \"%@%\" OR kunci_hash LIKE \"%127.0%\" OR CHAR_LENGTH(kunci_hash) <> 64")" = 0 ]'

# --- bersihkan ----------------------------------------------------------
sql "DELETE FROM idempotensi_laporan; DELETE FROM riwayat_status_laporan; DELETE FROM laporan_kerusakan; DELETE FROM batas_laju;
     DELETE FROM alat WHERE nama='Uji Auth Router'; DELETE FROM users WHERE email LIKE '%.auth@uji.invalid'"
echo; echo "Data uji dibersihkan. users=$(sql 'SELECT COUNT(*) FROM users') alat=$(sql 'SELECT COUNT(*) FROM alat') laporan=$(sql 'SELECT COUNT(*) FROM laporan_kerusakan')"
echo "RINGKASAN TAHAP 6: $LULUS LULUS / $GAGAL GAGAL / $((LULUS+GAGAL)) total (database: $DB)"
[ "$GAGAL" = 0 ]
