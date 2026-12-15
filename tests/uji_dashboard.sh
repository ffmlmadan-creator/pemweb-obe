#!/usr/bin/env bash
# =====================================================================
# SIPERKA - uji Tahap 7: dashboard admin, verifikasi, penugasan, teknisi
#   TEST_DB_NAME=siperka_api_test bash tests/uji_dashboard.sh
#
# - Hanya terhadap DATABASE UJI (ditolak bila bukan, + cek baris penanda).
# - Akun uji: admin lewat SQL; teknisi lewat CLI bin/buat_akun.php dan
#   keahliannya lewat CLI bin/atur_keahlian.php (jalur resmi). Login selalu
#   lewat api/login.php - tanpa session palsu / bypass.
# - Laporan uji dikirim lewat formulir publik (POST api/laporan.php) lengkap
#   dengan file bukti foto & video.
# - Dua server php -S (:8089, :8088) memakai database yang sama untuk menguji
#   request penugasan bersamaan lintas proses.
# - Seluruh data uji (termasuk file bukti) dibersihkan di akhir.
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

D=uji.invalid
ADMIN="admin.dash@$D"; TEK1="tek1.dash@$D"; TEK2="tek2.dash@$D"; TEKL="teklain.dash@$D"
ALLOW="$ADMIN,$TEK1,$TEK2,$TEKL"

PIDS=()
mulai_server() {
    local port="$1"
    env DB_NAME="$DB" INTERNAL_EMAIL_ALLOWLIST="$ALLOW" RATE_LIMIT_LOGIN_SUMBER=1000/900 RATE_LIMIT_LOGIN_AKUN=1000/900 \
        RATE_LIMIT_LAPORAN_SUMBER=1000/600 RATE_LIMIT_LAPORAN_PELAPOR=1000/600 \
        "$PHP" -d display_errors=0 -d variables_order=EGPCS -S "127.0.0.1:$port" -t "$ROOT" >/dev/null 2>&1 &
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
mulai_server 8089; mulai_server 8088
for port in 8089 8088; do for i in $(seq 1 30); do curl -s -o /dev/null "http://127.0.0.1:$port/api/health.php" && break; done; done

sql "INSERT IGNORE INTO alat (kode_inventaris,nama,kategori,jumlah,kondisi,lokasi) VALUES ('UJI-MARKER','MARKER-DB-UJI','Komputer',0,'Baik','-')"
for port in 8089 8088; do
    curl -s "http://127.0.0.1:$port/api/alats.php" | grep -q '"MARKER-DB-UJI"' || { echo "TOLAK: server :$port tidak memakai database uji"; exit 2; }
done
sql "DELETE FROM alat WHERE kode_inventaris='UJI-MARKER'; DELETE FROM batas_laju"
[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" = 0 ] || { echo "TOLAK: database uji belum bersih (laporan tersisa)"; exit 2; }

LULUS=0; GAGAL=0
pastikan() { if eval "$2"; then LULUS=$((LULUS+1)); s=LULUS; else GAGAL=$((GAGAL+1)); s=GAGAL; fi; printf '%-5s %-74s %s\n' "$s" "$1" "${3:-}"; }
B="http://127.0.0.1:8089"
# minta <url> <curl args...> -> $KODE, $TMP/body, $TMP/head
minta() { local url="$1"; shift; KODE=$(curl -s -o "$TMP/body" -D "$TMP/head" -w '%{http_code}' "$@" "$url"); }
J=(-H 'Content-Type: application/json')
# jget <path.titik> [file] -> nilai dari JSON body
jget() { "$PHP" -r '$d=json_decode(file_get_contents($argv[1]),true); foreach(explode(".",$argv[2]) as $k){ if(!is_array($d)||!array_key_exists($k,$d)){exit;} $d=$d[$k];} echo is_bool($d)?($d?"true":"false"):(is_array($d)?json_encode($d,JSON_UNESCAPED_UNICODE):(string)$d);' "${2:-$TMPW/body}" "$1"; }
login() { # login <email> -> SID
    minta "$B/api/login.php" "${J[@]}" -X POST --data "{\"email\":\"$1\",\"password\":\"$PASS\"}"
    SID=$(grep -i '^Set-Cookie: SIPERKA_SESI=' "$TMP/head" | tail -1 | sed -E 's/^[^=]+=([^;]*).*/\1/' | tr -d '\r')
}
C() { printf 'Cookie: SIPERKA_SESI=%s' "$1"; }
PASS="Uji-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"

# --- file bukti uji (PNG 1x1 & MP4 minimal) -------------------------------
"$PHP" -r 'file_put_contents($argv[1]."/bukti.png", base64_decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="));
           file_put_contents($argv[1]."/bukti.mp4", "\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".str_repeat("\x00", 4000));' "$TMPW"

echo "== 0. Persiapan: akun & keahlian lewat CLI, laporan lewat formulir publik =="
H=$("$PHP" -r 'echo password_hash($argv[1], PASSWORD_DEFAULT);' "$PASS")
sql "INSERT INTO users (nama,email,password_hash,role) VALUES ('Admin Dashboard Uji','$ADMIN','$H','admin')"
CLI_ENV=(env DB_NAME="$DB" INTERNAL_EMAIL_ALLOWLIST="$ALLOW" SIPERKA_PASSWORD="$PASS")
for t in "Teknisi Jaringan Uji:$TEK1" "Teknisi Listrik Uji:$TEK2" "Teknisi Lain Uji:$TEKL"; do
    "${CLI_ENV[@]}" "$PHP" -d variables_order=EGPCS "$ROOT/bin/buat_akun.php" --nama="${t%%:*}" --email="${t##*:}" --role=teknisi --ya >/dev/null 2>&1
done
OUT=$("${CLI_ENV[@]}" "$PHP" -d variables_order=EGPCS "$ROOT/bin/atur_keahlian.php" --email="$TEK1" --keahlian="Jaringan" 2>&1)
pastikan "CLI atur_keahlian tanpa --ya: tidak menulis, DB tujuan = $DB" 'echo "$OUT" | grep -q "Database tujuan : $DB" && [ "$(sql "SELECT COUNT(*) FROM teknisi_keahlian")" = 0 ]'
"${CLI_ENV[@]}" "$PHP" -d variables_order=EGPCS "$ROOT/bin/atur_keahlian.php" --email="$TEK1" --keahlian="Jaringan,Komputer" --ya >/dev/null 2>&1
"${CLI_ENV[@]}" "$PHP" -d variables_order=EGPCS "$ROOT/bin/atur_keahlian.php" --email="$TEK2" --keahlian="Kelistrikan" --ya >/dev/null 2>&1
OUT=$("${CLI_ENV[@]}" "$PHP" -d variables_order=EGPCS "$ROOT/bin/atur_keahlian.php" --email="$TEK2" --keahlian="Sihir" --ya 2>&1)
pastikan "CLI: 3 teknisi dibuat; keahlian tersimpan; nama keahlian fiktif ditolak" '[ "$(sql "SELECT COUNT(*) FROM users WHERE role=\"teknisi\" AND email LIKE \"%.dash@uji.invalid\"")" = 3 ] && [ "$(sql "SELECT COUNT(*) FROM teknisi_keahlian")" = 3 ] && echo "$OUT" | grep -q "tidak ada di master"'
OUT=$("${CLI_ENV[@]}" "$PHP" -d variables_order=EGPCS "$ROOT/bin/atur_keahlian.php" --email="$ADMIN" --keahlian="Jaringan" --ya 2>&1)
pastikan "CLI: keahlian untuk akun admin ditolak" 'echo "$OUT" | grep -q "tidak ditemukan" && [ "$(sql "SELECT COUNT(*) FROM teknisi_keahlian")" = 3 ]'

TGL=$("$PHP" -r 'date_default_timezone_set("Asia/Makassar"); echo date("Y-m-d");')
kirim_laporan() { # kirim_laporan <kategori> <lokasi> <file-bukti|-> -> $LID
    local f=(); [ "$3" != "-" ] && f=(-F "bukti_kerusakan=@$TMP/$3")
    minta "$B/api/laporan.php" -X POST -F "nama_pelapor=Pelapor Dashboard" -F "identitas_nomor=2440302001" \
        -F "email_pelapor=pelapor.dash@$D" -F "kategori_fasilitas=$1" -F "tingkat_urgensi=tinggi" -F "jumlah_fasilitas=1" \
        -F "lokasi_gedung=$2" -F "tanggal_ditemukan=$TGL" -F "deskripsi_laporan=Kerusakan $1 di $2 perlu ditangani" "${f[@]}"
    LID=$(jget data.id)
}
kirim_laporan jaringan "Lab Jaringan Uji" bukti.png; L1=$LID
kirim_laporan kelistrikan "Koridor Rektorat Uji" bukti.mp4; L2=$LID
kirim_laporan furnitur "Ruang Kelas Uji" -; L3=$LID
LR=(); for i in 1 2 3 4 5; do kirim_laporan jaringan "Lab Race $i" -; LR+=("$LID"); done
pastikan "Laporan uji dikirim tanpa login (8 laporan, 2 dengan bukti)" '[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" = 8 ] && [ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan WHERE bukti_kerusakan IS NOT NULL")" = 2 ]'

login "$ADMIN"; A=(-H "$(C "$SID")")
login "$TEK1"; T1=(-H "$(C "$SID")")
login "$TEK2"; T2=(-H "$(C "$SID")")
login "$TEKL"; TL=(-H "$(C "$SID")")

echo; echo "== ADMIN =="
minta "$B/admin.html"; a=$KODE
minta "$B/api/ringkasan.php" "${A[@]}"
pastikan "1. Admin login; admin.html 200; ringkasan: total 8, menunggu 8, teknisi aktif 3" '[ "$a" = 200 ] && [ "$KODE" = 200 ] && [ "$(jget data.total)" = 8 ] && [ "$(jget "data.per_status.Menunggu Verifikasi")" = 8 ] && [ "$(jget data.teknisi_aktif)" = 3 ]'
minta "$B/api/laporan.php?limit=100" "${A[@]}"
pastikan "2. Admin melihat seluruh laporan (total 8, ada nama pelapor)" '[ "$KODE" = 200 ] && [ "$(jget meta.total)" = 8 ] && grep -q "Pelapor Dashboard" "$TMP/body"'
minta "$B/api/laporan.php?kategori=kelistrikan&urgensi=tinggi&status=Menunggu%20Verifikasi&dari=$TGL&sampai=$TGL" "${A[@]}"; a=$(jget meta.total)
minta "$B/api/laporan.php?q=Rektorat" "${A[@]}"; b=$(jget meta.total)
minta "$B/api/laporan.php?q=%23$L3" "${A[@]}"; c=$(jget data.0.id)
minta "$B/api/laporan.php?dari=$TGL&sampai=2000-01-01" "${A[@]}"; d=$KODE
minta "$B/api/laporan.php?status=Diproses" "${A[@]}"; e=$KODE
pastikan "   Filter status+kategori+urgensi+tanggal, cari teks, cari #nomor; filter salah 422" '[ "$a" = 1 ] && [ "$b" = 1 ] && [ "$c" = "$L3" ] && [ "$d" = 422 ] && [ "$e" = 422 ]' "($a $b $c $d $e)"
minta "$B/api/laporan.php?id=$L1" "${A[@]}"
pastikan "3. Detail: identitas pelapor ada, info bukti tanpa path storage" '[ "$KODE" = 200 ] && [ "$(jget data.identitas_nomor)" = 2440302001 ] && [ "$(jget data.bukti.jenis)" = foto ] && ! grep -q "bukti/20" "$TMP/body" && ! grep -q "bukti_kerusakan" "$TMP/body"'
minta "$B/api/bukti.php?laporan_id=$L1" "${A[@]}"
pastikan "   Bukti foto via endpoint terlindungi: 200 image/png, nosniff, isi identik" '[ "$KODE" = 200 ] && grep -qi "^Content-Type: image/png" "$TMP/head" && grep -qi "^X-Content-Type-Options: nosniff" "$TMP/head" && cmp -s "$TMP/body" "$TMP/bukti.png"'
minta "$B/api/bukti.php?laporan_id=$L2" "${A[@]}" -H "Range: bytes=0-99"
pastikan "   Bukti video: Range -> 206 video/mp4, 100 byte" '[ "$KODE" = 206 ] && grep -qi "^Content-Type: video/mp4" "$TMP/head" && [ "$(wc -c < "$TMP/body")" = 100 ] && grep -qi "^Content-Range: bytes 0-99/" "$TMP/head"'
minta "$B/api/bukti.php?laporan_id=$L3" "${A[@]}"
pastikan "   Laporan tanpa bukti -> 404 JSON" '[ "$KODE" = 404 ] && grep -q "\"error\"" "$TMP/body"'

minta "$B/api/verifikasi.php?id=$L1" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Diverifikasi","catatan_verifikasi":"Valid, switch lab mati"}'
pastikan "4. Verifikasi L1 -> 200; DB: status, verifikator, waktu, catatan, riwayat" '[ "$KODE" = 200 ] && [ "$(sql "SELECT CONCAT(l.status,\"|\",u.email,\"|\",l.diverifikasi_pada IS NOT NULL,\"|\",l.catatan_verifikasi) FROM laporan_kerusakan l JOIN users u ON u.id=l.diverifikasi_oleh WHERE l.id=$L1")" = "Diverifikasi|$ADMIN|1|Valid, switch lab mati" ] && [ "$(sql "SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id=$L1 AND status_baru=\"Diverifikasi\"")" = 1 ]'
minta "$B/api/verifikasi.php?id=$L1" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Ditolak","catatan_verifikasi":"Coba tolak ulang"}'
pastikan "   Verifikasi ulang laporan yang sudah diproses -> 409" '[ "$KODE" = 409 ]'
minta "$B/api/verifikasi.php?id=$L2" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Ditolak","catatan_verifikasi":"Pendek"}'; a=$KODE
minta "$B/api/verifikasi.php?id=$L2" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Ditolak","catatan_verifikasi":"Duplikat laporan lain, sudah ditangani"}'; b=$KODE
pastikan "5. Tolak L2: catatan < 10 karakter 422; dengan catatan 200 -> Ditolak" '[ "$a" = 422 ] && [ "$b" = 200 ] && [ "$(sql "SELECT CONCAT(status,\"|\",catatan_verifikasi) FROM laporan_kerusakan WHERE id=$L2")" = "Ditolak|Duplikat laporan lain, sudah ditangani" ]' "($a $b)"

minta "$B/api/teknisi.php?kategori=jaringan" "${A[@]}"
pastikan "6. Daftar teknisi aktif + tag keahlian; yang sesuai kategori di urutan pertama" '[ "$KODE" = 200 ] && [ "$(jget data.0.nama)" = "Teknisi Jaringan Uji" ] && [ "$(jget data.0.sesuai)" = true ] && [ "$(jget data.0.keahlian)" = "[\"Jaringan\",\"Komputer\"]" ] && [ "$(jget data.1.sesuai)" = false ] && ! grep -q "@uji.invalid" "$TMP/body"'
TEK1_ID=$(sql "SELECT id FROM users WHERE email='$TEK1'"); TEK2_ID=$(sql "SELECT id FROM users WHERE email='$TEK2'"); TEKL_ID=$(sql "SELECT id FROM users WHERE email='$TEKL'"); ADMIN_ID=$(sql "SELECT id FROM users WHERE email='$ADMIN'")
minta "$B/api/penugasan.php?laporan_id=$L1" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK1_ID,\"catatan_penugasan\":\"Cek switch rak 2\"}"
P1=$(jget data.penugasan_id)
pastikan "   Tugaskan L1 ke teknisi jaringan -> 201; DB: admin pemberi, waktu, catatan, status Ditugaskan" '[ "$KODE" = 201 ] && [ "$(sql "SELECT CONCAT(teknisi_id,\"|\",ditugaskan_oleh,\"|\",ditugaskan_pada IS NOT NULL,\"|\",catatan_penugasan,\"|\",status_pekerjaan) FROM penugasan_teknisi WHERE id=$P1")" = "$TEK1_ID|$ADMIN_ID|1|Cek switch rak 2|Ditugaskan" ] && [ "$(sql "SELECT status FROM laporan_kerusakan WHERE id=$L1")" = Ditugaskan ]'

minta "$B/api/penugasan.php?laporan_id=$L1" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK2_ID}"; a=$KODE
minta "$B/api/penugasan.php?laporan_id=$L1" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK2_ID,\"ganti_penugasan_id\":$P1,\"catatan_penugasan\":\"Teknisi jaringan sedang cuti\"}"; b=$KODE
P2=$(jget data.penugasan_id)
pastikan "7. Ganti teknisi: tanpa ganti_penugasan_id 409; dengan id aktif 201" '[ "$a" = 409 ] && [ "$b" = 201 ]' "($a $b)"
pastikan "   DB: penugasan lama Dibatalkan, baru aktif, 2 baris tersimpan, 1 aktif" '[ "$(sql "SELECT GROUP_CONCAT(CONCAT(id,\":\",status_pekerjaan) ORDER BY id) FROM penugasan_teknisi WHERE laporan_id=$L1")" = "$P1:Dibatalkan,$P2:Ditugaskan" ] && [ "$(sql "SELECT COUNT(*) FROM penugasan_teknisi WHERE laporan_id=$L1 AND aktif_flag=1")" = 1 ]'

echo; echo "== TEKNISI =="
minta "$B/teknisi.html"; a=$KODE
minta "$B/api/tugas.php" "${T2[@]}"
pastikan "9. Teknisi login; teknisi.html 200; GET tugas 200" '[ "$a" = 200 ] && [ "$KODE" = 200 ]'
pastikan "10. Teknisi 2 hanya melihat tugas miliknya (1 tugas: L1)" '[ "$(jget data | "$PHP" -r "echo count(json_decode(stream_get_contents(STDIN)));")" = 1 ] && [ "$(jget data.0.laporan_id)" = "$L1" ] && [ "$(jget data.0.id)" = "$P2" ]'
pastikan "11. Notifikasi tugas baru: nomor, ringkasan, lokasi, waktu penugasan" '[ "$(jget meta.notifikasi.0.laporan_id)" = "$L1" ] && [ -n "$(jget meta.notifikasi.0.ringkasan_kerusakan)" ] && [ "$(jget meta.notifikasi.0.lokasi_gedung)" = "Lab Jaringan Uji" ] && [ -n "$(jget meta.notifikasi.0.ditugaskan_pada)" ] && [ "$(jget meta.ringkasan.Ditugaskan)" = 1 ]'
minta "$B/api/tugas.php?id=$P2" "${T2[@]}"
pastikan "12. Detail tugas: lokasi, deskripsi, urgensi, catatan admin; TANPA data pribadi pelapor" '[ "$KODE" = 200 ] && [ "$(jget data.catatan_penugasan)" = "Teknisi jaringan sedang cuti" ] && [ "$(jget data.tingkat_urgensi)" = tinggi ] && [ -n "$(jget data.deskripsi_laporan)" ] && ! grep -qE "identitas_nomor|email_pelapor|nama_pelapor|2440302001|pelapor.dash" "$TMP/body"'
minta "$B/api/bukti.php?laporan_id=$L1" "${T2[@]}"
pastikan "    Bukti tugas sendiri dapat dibuka teknisi -> 200" '[ "$KODE" = 200 ] && cmp -s "$TMP/body" "$TMP/bukti.png"'
minta "$B/api/tugas.php?id=$P2" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"selesai","catatan_pengerjaan":"Belum mulai"}'; a=$KODE
minta "$B/api/tugas.php?id=$P2" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"mulai"}'; b=$KODE
pastikan "13. Selesai sebelum mulai 409; Mulai Kerjakan 200 -> laporan Dalam Perbaikan" '[ "$a" = 409 ] && [ "$b" = 200 ] && [ "$(sql "SELECT CONCAT(l.status,\"|\",p.status_pekerjaan) FROM laporan_kerusakan l JOIN penugasan_teknisi p ON p.laporan_id=l.id WHERE p.id=$P2")" = "Dalam Perbaikan|Dikerjakan" ]' "($a $b)"
minta "$B/api/tugas.php" "${T2[@]}"
pastikan "    Notifikasi hilang setelah Mulai Kerjakan" '[ "$(jget meta.notifikasi)" = "[]" ] && [ "$(jget meta.ringkasan.Dikerjakan)" = 1 ]'
minta "$B/api/tugas.php?id=$P2" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"catatan","catatan_pengerjaan":"Port 3 mati, cek kabel"}'; a=$KODE
minta "$B/api/tugas.php?id=$P2" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"catatan","catatan_pengerjaan":"Port 3 rusak, switch perlu diganti"}'; b=$KODE
minta "$B/api/tugas.php?id=$P2" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"catatan"}'; c=$KODE
pastikan "14. Isi & perbarui catatan pengerjaan (200, 200); catatan kosong 422; catatan admin utuh" '[ "$a$b$c" = 200200422 ] && [ "$(sql "SELECT CONCAT(catatan_pengerjaan,\"|\",catatan_penugasan) FROM penugasan_teknisi WHERE id=$P2")" = "Port 3 rusak, switch perlu diganti|Teknisi jaringan sedang cuti" ]' "($a $b $c)"
minta "$B/api/laporan.php?id=$L1" "${A[@]}"
pastikan "8. Admin melihat progres: penugasan aktif Dikerjakan + catatan teknisi + waktu mulai" '[ "$(jget data.penugasan_aktif.status_pekerjaan)" = Dikerjakan ] && [ "$(jget data.penugasan_aktif.catatan_pengerjaan)" = "Port 3 rusak, switch perlu diganti" ] && [ -n "$(jget data.penugasan_aktif.mulai_pada)" ] && [ "$(jget data.status)" = "Dalam Perbaikan" ]'
minta "$B/api/tugas.php?id=$P2" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"selesai","catatan_pengerjaan":"Switch diganti unit cadangan, jaringan normal"}'
pastikan "15. Tandai selesai -> 200; DB laporan & penugasan Selesai" '[ "$KODE" = 200 ] && [ "$(sql "SELECT CONCAT(l.status,\"|\",p.status_pekerjaan,\"|\",p.catatan_pengerjaan) FROM laporan_kerusakan l JOIN penugasan_teknisi p ON p.laporan_id=l.id WHERE p.id=$P2")" = "Selesai|Selesai|Switch diganti unit cadangan, jaringan normal" ]'
minta "$B/api/tugas.php?id=$P2" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"catatan","catatan_pengerjaan":"ubah setelah selesai"}'; a=$KODE
minta "$B/api/tugas.php?status=Selesai" "${T2[@]}"; b=$(jget data.0.id)
minta "$B/api/tugas.php?id=$P2" "${T2[@]}"
pastikan "16. Riwayat tugas: filter Selesai, riwayat Ditugaskan>Dalam Perbaikan>Selesai; ubah setelah selesai 409" '[ "$a" = 409 ] && [ "$b" = "$P2" ] && [ "$(jget data.riwayat.1.status_baru)" = "Dalam Perbaikan" ] && [ "$(jget data.riwayat.2.status_baru)" = Selesai ]'
pastikan "    Jejak riwayat lengkap L1 di DB (6 entri berurutan)" '[ "$(sql "SELECT GROUP_CONCAT(CONCAT(IFNULL(status_lama,\"-\"),\">\",status_baru) ORDER BY id) FROM riwayat_status_laporan WHERE laporan_id=$L1")" = "->Menunggu Verifikasi,Menunggu Verifikasi>Diverifikasi,Diverifikasi>Ditugaskan,Ditugaskan>Ditugaskan,Ditugaskan>Dalam Perbaikan,Dalam Perbaikan>Selesai" ]'

echo; echo "== KEAMANAN & KONSISTENSI =="
K=""
for req in "GET api/laporan.php" "GET api/laporan.php?id=$L1" "GET api/ringkasan.php" "GET api/teknisi.php" "POST api/verifikasi.php?id=$L3" "POST api/penugasan.php?laporan_id=$L3" "POST api/alats.php"; do
    minta "$B/${req#* }" "${T1[@]}" "${J[@]}" -X "${req%% *}" --data '{"keputusan":"Diverifikasi","teknisi_id":1,"nama":"X","kategori":"Komputer","jumlah":1,"kondisi":"Baik","lokasi":"Y"}'
    [ "${req%% *}" = GET ] && minta "$B/${req#* }" "${T1[@]}"
    K="$K$KODE "
done
pastikan "17. Teknisi -> endpoint admin (laporan, ringkasan, teknisi, verifikasi, penugasan, alat) 403" '[ "$K" = "403 403 403 403 403 403 403 " ]' "($K)"
pastikan "    ... dan L3 tetap Menunggu Verifikasi tanpa penugasan" '[ "$(sql "SELECT status FROM laporan_kerusakan WHERE id=$L3")" = "Menunggu Verifikasi" ] && [ "$(sql "SELECT COUNT(*) FROM penugasan_teknisi WHERE laporan_id=$L3")" = 0 ]'
minta "$B/api/tugas.php" "${A[@]}"; a=$KODE
pastikan "    Admin -> api/tugas.php (khusus teknisi) 403" '[ "$a" = 403 ]'

minta "$B/api/tugas.php?id=$P2" "${TL[@]}"; a=$KODE
minta "$B/api/tugas.php?id=$P2" "${TL[@]}" "${J[@]}" -X PATCH --data '{"aksi":"catatan","catatan_pengerjaan":"Menyusup"}'; b=$KODE
minta "$B/api/bukti.php?laporan_id=$L1" "${TL[@]}"; c=$KODE
minta "$B/api/tugas.php" "${TL[@]}"; d=$(jget meta.ringkasan.Selesai)$(jget data)
pastikan "18. Teknisi lain: detail/ubah/bukti tugas orang lain 404; daftarnya kosong" '[ "$a$b$c" = 404404404 ] && [ "$d" = "0[]" ] && [ "$(sql "SELECT catatan_pengerjaan FROM penugasan_teknisi WHERE id=$P2")" != Menyusup ]' "($a $b $c)"
minta "$B/api/tugas.php?id=$P1" "${T1[@]}"; a=$KODE
minta "$B/api/bukti.php?laporan_id=$L1" "${T1[@]}"; b=$KODE
minta "$B/api/tugas.php" "${T1[@]}"; c=$(jget data.0.status_pekerjaan)
pastikan "    Teknisi lama (diganti): status Dibatalkan, detail & bukti 404" '[ "$a$b" = 404404 ] && [ "$c" = Dibatalkan ]' "($a $b $c)"
minta "$B/api/tugas.php?id=999999999" "${T2[@]}" "${J[@]}" -X PATCH --data '{"aksi":"mulai"}'; a=$KODE
minta "$B/api/tugas.php?id=abc" "${T2[@]}"; b=$KODE
minta "$B/api/verifikasi.php?id=999999999" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Diverifikasi"}'; c=$KODE
minta "$B/api/verifikasi.php?id=${LR[4]}" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Diverifikasi"}'
minta "$B/api/penugasan.php?laporan_id=${LR[4]}" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$ADMIN_ID}"; d=$KODE
minta "$B/api/penugasan.php?laporan_id=1%20OR%201=1" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK1_ID}"; e=$KODE
minta "$B/api/tugas.php?id=$P2&teknisi_id=$TEKL_ID" "${TL[@]}"; f=$KODE
pastikan "19. Manipulasi ID: tugas fiktif 404, id non-angka 400, laporan fiktif 404, admin sbg teknisi 422, injeksi 400, teknisi_id di URL diabaikan 404" '[ "$a $b $c $d $e $f" = "404 400 404 422 400 404" ]' "($a $b $c $d $e $f)"
minta "$B/api/penugasan.php?laporan_id=$L2" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK2_ID}"
pastikan "20. Laporan ditolak tidak dapat ditugaskan -> 409; tanpa penugasan" '[ "$KODE" = 409 ] && grep -q "ditolak" "$TMP/body" && [ "$(sql "SELECT COUNT(*) FROM penugasan_teknisi WHERE laporan_id=$L2")" = 0 ]'
minta "$B/api/penugasan.php?laporan_id=$L3" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK2_ID}"
pastikan "    Laporan belum diverifikasi tidak dapat ditugaskan -> 409" '[ "$KODE" = 409 ]'

# --- 21. Penugasan bersamaan (dua server, dua session admin) ------------
login "$ADMIN"; A2=(-H "$(C "$SID")")
OK=0; KONFLIK=0; DOBEL=0
for L in "${LR[@]}"; do
    minta "$B/api/verifikasi.php?id=$L" "${A[@]}" "${J[@]}" -X POST --data '{"keputusan":"Diverifikasi"}'
    curl -s -o "$TMP/r1" -w '%{http_code}' "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK1_ID}" "http://127.0.0.1:8089/api/penugasan.php?laporan_id=$L" > "$TMP/k1" & W1=$!
    curl -s -o "$TMP/r2" -w '%{http_code}' "${A2[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEK2_ID}" "http://127.0.0.1:8088/api/penugasan.php?laporan_id=$L" > "$TMP/k2" & W2=$!
    wait "$W1" "$W2"
    pasangan="$(cat "$TMP/k1") $(cat "$TMP/k2")"
    case "$pasangan" in "201 409"|"409 201") OK=$((OK+1)) ;; *) KONFLIK=$((KONFLIK+1)) ;; esac
    [ "$(sql "SELECT COUNT(*) FROM penugasan_teknisi WHERE laporan_id=$L AND aktif_flag=1")" = 1 ] || DOBEL=$((DOBEL+1))
done
pastikan "21. 5x dua admin menugaskan teknisi berbeda BERSAMAAN: tepat 1x201 + 1x409, 1 aktif" '[ "$OK" = 5 ] && [ "$KONFLIK" = 0 ] && [ "$DOBEL" = 0 ]' "(ok=$OK lain=$KONFLIK dobel=$DOBEL)"
LX=${LR[0]}; PA=$(sql "SELECT id FROM penugasan_teknisi WHERE laporan_id=$LX AND aktif_flag=1")
curl -s -o /dev/null -w '%{http_code}' "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEKL_ID,\"ganti_penugasan_id\":$PA}" "http://127.0.0.1:8089/api/penugasan.php?laporan_id=$LX" > "$TMP/k1" & W1=$!
curl -s -o /dev/null -w '%{http_code}' "${A2[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEKL_ID,\"ganti_penugasan_id\":$PA}" "http://127.0.0.1:8088/api/penugasan.php?laporan_id=$LX" > "$TMP/k2" & W2=$!
wait "$W1" "$W2"
pasangan="$(cat "$TMP/k1") $(cat "$TMP/k2")"
pastikan "    Dua admin MENGGANTI teknisi bersamaan: 1x201 + 1x409; 1 aktif, 1 dibatalkan" '{ [ "$pasangan" = "201 409" ] || [ "$pasangan" = "409 201" ]; } && [ "$(sql "SELECT CONCAT(SUM(aktif_flag=1),\"|\",SUM(status_pekerjaan=\"Dibatalkan\")) FROM penugasan_teknisi WHERE laporan_id=$LX")" = "1|1" ]' "($pasangan)"
# sql langsung pun ditolak database (migration 004)
ERR=$("$MYSQL" -uroot "$DB" -e "INSERT INTO penugasan_teknisi (laporan_id, teknisi_id, ditugaskan_oleh) VALUES ($LX, $TEK2_ID, $ADMIN_ID)" 2>&1 | tr -d '\015')
pastikan "    INSERT penugasan aktif kedua langsung via SQL -> ERROR 1062" 'echo "$ERR" | grep -q "1062"'

# --- 22/23. Riwayat & transaksi -----------------------------------------
pastikan "22. Pergantian teknisi menyimpan seluruh riwayat (penugasan & status, tanpa penghapusan)" '[ "$(sql "SELECT COUNT(*) FROM penugasan_teknisi WHERE laporan_id=$L1")" = 2 ] && [ "$(sql "SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id=$L1 AND penugasan_id IS NOT NULL")" = 4 ]'
L4=${LR[1]}; P4=$(sql "SELECT id FROM penugasan_teknisi WHERE laporan_id=$L4 AND aktif_flag=1"); PEMILIK=$(sql "SELECT IF(teknisi_id=$TEK1_ID,'T1','T2') FROM penugasan_teknisi WHERE id=$P4")
[ "$PEMILIK" = T1 ] && TP=("${T1[@]}") || TP=("${T2[@]}")
R0=$(sql "SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id=$L4")
curl -s -o /dev/null -w '%{http_code}' "${TP[@]}" "${J[@]}" -X PATCH --data '{"aksi":"mulai"}' "http://127.0.0.1:8089/api/tugas.php?id=$P4" > "$TMP/k1" & W1=$!
curl -s -o /dev/null -w '%{http_code}' "${TP[@]}" "${J[@]}" -X PATCH --data '{"aksi":"mulai"}' "http://127.0.0.1:8088/api/tugas.php?id=$P4" > "$TMP/k2" & W2=$!
wait "$W1" "$W2"
pasangan="$(cat "$TMP/k1") $(cat "$TMP/k2")"
pastikan "23. Mulai Kerjakan diklik ganda bersamaan: 1x200 + 1x409, tepat 1 riwayat baru, status konsisten" '{ [ "$pasangan" = "200 409" ] || [ "$pasangan" = "409 200" ]; } && [ "$(sql "SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id=$L4")" = $((R0+1)) ] && [ "$(sql "SELECT CONCAT(l.status,\"|\",p.status_pekerjaan) FROM laporan_kerusakan l JOIN penugasan_teknisi p ON p.laporan_id=l.id WHERE p.id=$P4")" = "Dalam Perbaikan|Dikerjakan" ]' "($pasangan)"
pastikan "    Status laporan selalu cocok dengan penugasan aktif (seluruh data uji)" '[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan l JOIN penugasan_teknisi p ON p.laporan_id=l.id AND p.aktif_flag=1 WHERE NOT ((l.status=\"Ditugaskan\" AND p.status_pekerjaan=\"Ditugaskan\") OR (l.status=\"Dalam Perbaikan\" AND p.status_pekerjaan=\"Dikerjakan\"))")" = 0 ]'

# --- 24. Bukti hanya untuk yang berwenang ---------------------------------
minta "$B/api/bukti.php?laporan_id=$L1"; a=$KODE
minta "$B/api/bukti.php?laporan_id=$L2" "${T2[@]}"; b=$KODE
minta "$B/api/bukti.php?laporan_id=$L1" -H "Cookie: SIPERKA_SESI=palsu1234567890abcdefghij"; c=$KODE
F=$(sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE id=$L1")
minta "$B/api/bukti.php?laporan_id=../../.env" "${A[@]}"; d=$KODE
pastikan "24. Bukti: tanpa session 401, teknisi tanpa tugas 404, session palsu 401, path traversal 400" '[ "$a $b $c $d" = "401 404 401 400" ]' "($a $b $c $d)"

# --- 25. Tanpa session 401, role salah 403 --------------------------------
K=""
for req in "GET api/ringkasan.php" "GET api/laporan.php" "GET api/teknisi.php" "POST api/verifikasi.php?id=$L3" "POST api/penugasan.php?laporan_id=$L3" "GET api/tugas.php" "PATCH api/tugas.php?id=$P2" "GET api/bukti.php?laporan_id=$L1"; do
    if [ "${req%% *}" = GET ]; then minta "$B/${req#* }"; else minta "$B/${req#* }" "${J[@]}" -X "${req%% *}" --data '{"aksi":"mulai","keputusan":"Diverifikasi","teknisi_id":1}'; fi
    K="$K$KODE "
done
pastikan "25. Tanpa session: 8 endpoint dashboard -> 401" '[ "$K" = "401 401 401 401 401 401 401 401 " ]' "($K)"
minta "$B/api/penugasan.php?laporan_id=${LR[2]}" "${A[@]}" "${J[@]}" -X POST --data "{\"teknisi_id\":$TEKL_ID}" -H "Origin: http://evil.example"; a=$KODE
minta "$B/api/tugas.php?id=$P4" "${TP[@]}" "${J[@]}" -X PATCH --data '{"aksi":"selesai","catatan_pengerjaan":"csrf"}' -H "Origin: http://evil.example"; b=$KODE
pastikan "    Request lintas situs (Origin asing) ke penugasan & tugas -> 403" '[ "$a$b" = 403403 ]' "($a $b)"
sql "UPDATE users SET status_akun='nonaktif' WHERE email='$TEK2'"
minta "$B/api/tugas.php" "${T2[@]}"; a=$KODE
minta "$B/api/teknisi.php" "${A[@]}"; b=$(jget data | "$PHP" -r 'echo count(json_decode(stream_get_contents(STDIN)));')
sql "UPDATE users SET status_akun='aktif' WHERE email='$TEK2'"
pastikan "    Teknisi dinonaktifkan: session 401 & hilang dari daftar teknisi aktif" '[ "$a" = 401 ] && [ "$b" = 2 ]' "($a, aktif=$b)"

# --- Bukti penyimpanan di database uji ------------------------------------
echo; echo "== Isi database uji sebelum dibersihkan =="
"$MYSQL" -uroot -t "$DB" -e "SELECT l.id, l.status, l.diverifikasi_oleh AS verifikator, p.id AS penugasan, t.nama AS teknisi, p.status_pekerjaan, LEFT(p.catatan_pengerjaan,40) AS catatan_teknisi FROM laporan_kerusakan l LEFT JOIN penugasan_teknisi p ON p.laporan_id=l.id LEFT JOIN users t ON t.id=p.teknisi_id ORDER BY l.id, p.id" | tr -d '\015'

# --- bersihkan -----------------------------------------------------------
for f in $(sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE bukti_kerusakan IS NOT NULL"); do rm -f "$ROOT/storage/$f"; done
find "$ROOT/storage/bukti" -type d -empty -delete 2>/dev/null
sql "DELETE FROM riwayat_status_laporan; DELETE FROM penugasan_teknisi; DELETE FROM idempotensi_laporan; DELETE FROM laporan_kerusakan;
     DELETE FROM batas_laju; DELETE FROM teknisi_keahlian; DELETE FROM users WHERE email LIKE '%.dash@uji.invalid'"
echo; echo "Data uji dibersihkan. users=$(sql 'SELECT COUNT(*) FROM users') laporan=$(sql 'SELECT COUNT(*) FROM laporan_kerusakan') penugasan=$(sql 'SELECT COUNT(*) FROM penugasan_teknisi')"
echo "RINGKASAN TAHAP 7: $LULUS LULUS / $GAGAL GAGAL / $((LULUS+GAGAL)) total (database: $DB)"
[ "$GAGAL" = 0 ]
