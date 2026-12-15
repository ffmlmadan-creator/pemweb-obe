#!/usr/bin/env bash
# =====================================================================
# SIPERKA - uji Tahap 5.1: idempotensi laporan & rate limiting
#   TEST_DB_NAME=siperka_api_test bash tests/uji_idempotensi.sh
#
# - Hanya terhadap DATABASE UJI (ditolak bila bukan, + cek baris penanda).
# - Menjalankan server "php -S" sendiri dengan konfigurasi env berbeda:
#     :8099 batas longgar   (idempotensi)
#     :8098 batas longgar   (server kedua -> race nyata lintas proses)
#     :8097 batas ketat, TANPA proxy tepercaya
#     :8096 batas ketat, 127.0.0.1 = proxy tepercaya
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
# mysql.exe di Windows mengeluarkan CRLF -> buang CR agar perbandingan string benar
sql() { "$MYSQL" -uroot -N "$DB" -e "$1" | tr -d '\015'; }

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

LONGGAR=(RATE_LIMIT_LAPORAN_SUMBER=1000/600 RATE_LIMIT_LAPORAN_PELAPOR=1000/600)
mulai_server 8099 "${LONGGAR[@]}"
mulai_server 8098 "${LONGGAR[@]}"
mulai_server 8097 RATE_LIMIT_LAPORAN_SUMBER=6/600 RATE_LIMIT_LAPORAN_PELAPOR=2/600
mulai_server 8096 RATE_LIMIT_LAPORAN_SUMBER=6/600 RATE_LIMIT_LAPORAN_PELAPOR=2/600 TRUSTED_PROXIES=127.0.0.1
for port in 8099 8098 8097 8096; do
    for i in $(seq 1 30); do curl -s -o /dev/null "http://127.0.0.1:$port/api/health.php" && break; done
done

# --- penanda database uji ---------------------------------------------
sql "INSERT IGNORE INTO alat (kode_inventaris,nama,kategori,jumlah,kondisi,lokasi) VALUES ('UJI-MARKER','MARKER-DB-UJI','Komputer',0,'Baik','-')"
for port in 8099 8098 8097 8096; do
    curl -s "http://127.0.0.1:$port/api/alats.php" | grep -q '"MARKER-DB-UJI"' || { echo "TOLAK: server :$port tidak memakai database uji"; exit 2; }
done
sql "DELETE FROM alat WHERE kode_inventaris='UJI-MARKER'; DELETE FROM batas_laju"

LULUS=0; GAGAL=0
pastikan() { if eval "$2"; then LULUS=$((LULUS+1)); s=LULUS; else GAGAL=$((GAGAL+1)); s=GAGAL; fi; printf '%-5s %-66s %s\n' "$s" "$1" "${3:-}"; }
# kirim <port> <kunci|-> <file-body-json|-F...>  -> status di $KODE, body di $TMP/body, header di $TMP/head
kirim() {
    local port="$1" kunci="$2"; shift 2
    local h=(); [ "$kunci" != "-" ] && h=(-H "Idempotency-Key: $kunci")
    KODE=$(curl -s -o "$TMP/body" -D "$TMP/head" -w '%{http_code}' "${h[@]}" "$@" "http://127.0.0.1:$port/api/laporan.php")
}
TGL=$("$PHP" -r 'date_default_timezone_set("Asia/Makassar"); echo date("Y-m-d");')
LAP() { printf '{"nama_pelapor":"%s","identitas_nomor":"2440302001","email_pelapor":"%s","kategori_fasilitas":"jaringan","tingkat_urgensi":"tinggi","jumlah_fasilitas":2,"lokasi_gedung":"Lab Uji","tanggal_ditemukan":"%s","deskripsi_laporan":"Switch lab mati total sejak pagi"}' "${1:-Pelapor Idem}" "${2:-idem@uji.invalid}" "$TGL"; }
J=(-H 'Content-Type: application/json' -X POST)
idlap() { grep -o '"id":[0-9]*' "$TMP/body" | head -1 | cut -d: -f2; }
AWAL=$(sql "SELECT COUNT(*) FROM laporan_kerusakan")

echo "== 1. Idempotensi lewat HTTP =="
K1="uji-$(date +%s%N)-satu"
kirim 8099 "$K1" "${J[@]}" --data "$(LAP)"; ID1=$(idlap)
pastikan "Kirim pertama -> 201, laporan baru #$ID1" '[ "$KODE" = 201 ] && ! grep -qi "^Idempotent-Replayed" "$TMP/head"'
kirim 8099 "$K1" "${J[@]}" --data "$(LAP)"
pastikan "Kirim ulang key & isi sama -> 201, nomor sama, header replay" '[ "$KODE" = 201 ] && [ "$(idlap)" = "$ID1" ] && grep -qi "^Idempotent-Replayed: true" "$TMP/head"'
kirim 8098 "$K1" "${J[@]}" --data "$(LAP '  Pelapor Idem  ')"
pastikan "Ulang via server lain + spasi ekstra (isi setara) -> nomor sama" '[ "$KODE" = 201 ] && [ "$(idlap)" = "$ID1" ]'
kirim 8099 "$K1" "${J[@]}" --data "$(LAP 'Pelapor Lain')"
pastikan "Key sama, isi berbeda -> 409" '[ "$KODE" = 409 ]' "$(head -c 120 "$TMP/body")"
pastikan "Hanya 1 laporan & 1 riwayat untuk key tersebut" '[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" = $((AWAL+1)) ] && [ "$(sql "SELECT COUNT(*) FROM riwayat_status_laporan WHERE laporan_id=$ID1")" = 1 ]'
kirim 8099 "terlalu-pendek" "${J[@]}" --data "$(LAP)"
pastikan "Format key tidak valid -> 400" '[ "$KODE" = 400 ]'
kirim 8099 - "${J[@]}" --data "$(LAP 'Tanpa Key' 'tanpakey@uji.invalid')"
pastikan "Tanpa key tetap didukung (kompatibel) -> 201" '[ "$KODE" = 201 ]'
pastikan "Key mentah tidak tersimpan (hanya SHA-256)" '[ "$(sql "SELECT COUNT(*) FROM idempotensi_laporan WHERE kunci_hash = \"$K1\"")" = 0 ] && [ "$(sql "SELECT COUNT(*) FROM idempotensi_laporan WHERE kunci_hash = SHA2(\"$K1\", 256)")" = 1 ]'

echo; echo "== 2. Idempotensi dengan file bukti =="
"$PHP" -r 'file_put_contents($argv[1], base64_decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="));' "$TMP/a.png"
"$PHP" -r 'file_put_contents($argv[1], base64_decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mP4z8AAAAMBAQD3A0FDAAAAAElFTkSuQmCC"));' "$TMP/b.png"
F=(-F nama_pelapor="Pelapor Foto" -F identitas_nomor=2440302002 -F email_pelapor=foto@uji.invalid -F kategori_fasilitas=sanitasi
   -F tingkat_urgensi=rendah -F jumlah_fasilitas=1 -F lokasi_gedung="Toilet Lt 2" -F tanggal_ditemukan="$TGL" -F deskripsi_laporan="Keran bocor terus menerus")
K2="uji-$(date +%s%N)-foto"
kirim 8099 "$K2" "${F[@]}" -F "bukti_kerusakan=@$TMP/a.png"; ID2=$(idlap)
kirim 8099 "$K2" "${F[@]}" -F "bukti_kerusakan=@$TMP/a.png"
pastikan "Ulang dengan file sama -> nomor sama (#$ID2)" '[ "$KODE" = 201 ] && [ "$(idlap)" = "$ID2" ]'
kirim 8099 "$K2" "${F[@]}" -F "bukti_kerusakan=@$TMP/b.png"
pastikan "Ulang dengan file berbeda -> 409" '[ "$KODE" = 409 ]'
JML_FILE=$(find "$ROOT/storage/bukti" -type f 2>/dev/null | wc -l | tr -d ' ')
pastikan "File dari pengiriman ulang tidak ikut tersimpan" '[ "$JML_FILE" = "$(sql "SELECT COUNT(*) FROM laporan_kerusakan WHERE bukti_kerusakan IS NOT NULL")" ]' "(file=$JML_FILE)"

echo; echo "== 3. Race nyata: dua server HTTP, key sama, bersamaan =="
K3="uji-$(date +%s%N)-race"
SEBELUM=$(sql "SELECT COUNT(*) FROM laporan_kerusakan")
# Kunci tabel riwayat 3 detik: request pertama tertahan SAMBIL memegang klaim key
"$MYSQL" -uroot "$DB" -e "LOCK TABLES riwayat_status_laporan WRITE; SELECT SLEEP(3); UNLOCK TABLES;" >/dev/null &
LOCKPID=$!
sleep 0.5
curl -s -o "$TMP/r1" -D "$TMP/h1" -w '%{http_code}' -H "Idempotency-Key: $K3" "${J[@]}" --data "$(LAP 'Pelapor Race' 'race@uji.invalid')" http://127.0.0.1:8099/api/laporan.php > "$TMP/c1" &
C1=$!
sleep 0.5
curl -s -o "$TMP/r2" -D "$TMP/h2" -w '%{http_code}' -H "Idempotency-Key: $K3" "${J[@]}" --data "$(LAP 'Pelapor Race' 'race@uji.invalid')" http://127.0.0.1:8098/api/laporan.php > "$TMP/c2" &
C2=$!
wait $C1 $C2 $LOCKPID
R1=$(grep -o '"id":[0-9]*' "$TMP/r1" | cut -d: -f2); R2=$(grep -o '"id":[0-9]*' "$TMP/r2" | cut -d: -f2)
pastikan "Kedua request 201 dengan nomor yang sama" '[ "$(cat $TMP/c1)" = 201 ] && [ "$(cat $TMP/c2)" = 201 ] && [ -n "$R1" ] && [ "$R1" = "$R2" ]' "(#$R1 / #$R2)"
pastikan "Tepat satu yang ditandai replay" '[ $(grep -ci "^Idempotent-Replayed: true" "$TMP/h1" "$TMP/h2" | awk -F: "{s+=\$2} END {print s}") = 1 ]'
pastikan "Hanya 1 laporan baru tercipta" '[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" = $((SEBELUM+1)) ]'

echo; echo "== 4. Race tingkat database: 8 proses, key sama =="
K4="uji-$(date +%s%N)-db"
SEBELUM=$(sql "SELECT COUNT(*) FROM laporan_kerusakan")
"$MYSQL" -uroot "$DB" -e "LOCK TABLES riwayat_status_laporan WRITE; SELECT SLEEP(2); UNLOCK TABLES;" >/dev/null &
LOCKPID=$!
sleep 0.3
MULAI=$(( $(date +%s%3N) + 700 ))
WPIDS=()
for w in $(seq 1 8); do TEST_DB_NAME="$DB" "$PHP" "$ROOT/tests/uji_idempotensi_worker.php" "$K4" "$MULAI" > "$TMP/w$w" 2>&1 & WPIDS+=("$!"); done
wait "${WPIDS[@]}" "$LOCKPID"   # jangan "wait" tanpa argumen: server php -S ikut ditunggu
cat "$TMP"/w* | tr -d '\015' > "$TMP/semua"
BARU=$(grep -c '^BARU' "$TMP/semua"); ULANG=$(grep -c '^ULANG' "$TMP/semua"); IDS=$(awk '{print $2}' "$TMP/semua" | sort -u | wc -l | tr -d ' ')
pastikan "Tepat 1 BARU, 7 ULANG, semuanya nomor yang sama" '[ "$BARU" = 1 ] && [ "$ULANG" = 7 ] && [ "$IDS" = 1 ]' "($(tr '\n' ' ' < $TMP/semua))"
pastikan "Database: 1 laporan baru, 1 baris idempotensi" '[ "$(sql "SELECT COUNT(*) FROM laporan_kerusakan")" = $((SEBELUM+1)) ] && [ "$(sql "SELECT COUNT(*) FROM idempotensi_laporan WHERE kunci_hash = SHA2(\"$K4\",256)")" = 1 ]'

echo; echo "== 5. Rate limiting (server :8097, sumber 6/600, pelapor 2/600, tanpa proxy tepercaya) =="
sql "DELETE FROM batas_laju"
kirim 8097 - "${J[@]}" --data "$(LAP 'Pelapor RL' 'rl@uji.invalid')"; A=$KODE
kirim 8097 - "${J[@]}" --data "$(LAP 'Pelapor RL' 'rl@uji.invalid')"; B=$KODE
kirim 8097 - "${J[@]}" --data "$(LAP 'Pelapor RL' 'rl@uji.invalid')"
pastikan "Pelapor sama: 201, 201, lalu 429" '[ "$A" = 201 ] && [ "$B" = 201 ] && [ "$KODE" = 429 ]' "($A $B $KODE)"
pastikan "429 memuat Retry-After & pesan ramah" 'grep -qiE "^Retry-After: [0-9]+" "$TMP/head" && grep -q "Silakan coba lagi dalam sekitar" "$TMP/body"' "$(head -c 110 "$TMP/body")"
kirim 8097 - "${J[@]}" --data "$(LAP 'Pelapor Lain' 'lain@uji.invalid')"
pastikan "Pelapor lain dari jaringan sama tetap bisa (jaringan kampus bersama)" '[ "$KODE" = 201 ]'
kirim 8097 - "${J[@]}" --data '{}'; kirim 8097 - "${J[@]}" --data '{}'
kirim 8097 - -H "X-Forwarded-For: 198.51.100.$RANDOM" "${J[@]}" --data "$(LAP 'Pelapor Spoof' 'spoof@uji.invalid')"
pastikan "Batas sumber (6) terlampaui -> 429 walau X-Forwarded-For dipalsukan" '[ "$KODE" = 429 ] && grep -q "jaringan Anda" "$TMP/body"'
pastikan "Tabel batas_laju tidak menyimpan IP mentah" '[ "$(sql "SELECT COUNT(*) FROM batas_laju WHERE kunci_hash LIKE \"%127.0.0.1%\" OR kunci_hash LIKE \"%198.51.100%\"")" = 0 ] && [ "$(sql "SELECT MIN(CHAR_LENGTH(kunci_hash)) FROM batas_laju")" = 64 ]'

echo; echo "== 6. Proxy tepercaya (server :8096, TRUSTED_PROXIES=127.0.0.1) =="
sql "DELETE FROM batas_laju"
OK=0; for i in 1 2 3 4 5 6 7 8; do kirim 8096 - -H "X-Forwarded-For: 203.0.113.$i" "${J[@]}" --data "$(LAP "Klien $i" "klien$i@uji.invalid")"; [ "$KODE" = 201 ] && OK=$((OK+1)); done
pastikan "8 klien berbeda di balik proxy tepercaya tidak saling membatasi" '[ "$OK" = 8 ]' "(201 x $OK)"
for i in 1 2 3; do kirim 8096 - -H "X-Forwarded-For: 203.0.113.50" "${J[@]}" --data "$(LAP 'Klien Sama' 'sama@uji.invalid')"; done
pastikan "Klien yang sama di balik proxy tetap dibatasi (429 pada kiriman ke-3)" '[ "$KODE" = 429 ]'

echo; echo "== 7. Replay tidak menghabiskan kuota pelapor =="
sql "DELETE FROM batas_laju"
K7="uji-$(date +%s%N)-kuota"
kirim 8097 "$K7" "${J[@]}" --data "$(LAP 'Pelapor Kuota' 'kuota@uji.invalid')"
for i in 1 2 3; do kirim 8097 "$K7" "${J[@]}" --data "$(LAP 'Pelapor Kuota' 'kuota@uji.invalid')"; done
pastikan "3 kali kirim ulang (replay) tetap 201 walau batas pelapor 2" '[ "$KODE" = 201 ] && grep -qi "^Idempotent-Replayed: true" "$TMP/head"'

# --- bersihkan ----------------------------------------------------------
for f in $(sql "SELECT bukti_kerusakan FROM laporan_kerusakan WHERE bukti_kerusakan IS NOT NULL"); do rm -f "$ROOT/storage/$f"; done
find "$ROOT/storage/bukti" -type d -empty -delete 2>/dev/null
sql "DELETE FROM idempotensi_laporan; DELETE FROM riwayat_status_laporan; DELETE FROM laporan_kerusakan; DELETE FROM batas_laju"
echo; echo "Data uji dibersihkan. laporan=$(sql 'SELECT COUNT(*) FROM laporan_kerusakan') idempotensi=$(sql 'SELECT COUNT(*) FROM idempotensi_laporan')"
echo "RINGKASAN TAHAP 5.1: $LULUS LULUS / $GAGAL GAGAL / $((LULUS+GAGAL)) total (database: $DB)"
[ "$GAGAL" = 0 ]
