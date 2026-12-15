#!/usr/bin/env bash
# =====================================================================
# SIPERKA - uji akses file & header keamanan lewat web server (Apache)
#   bash tests/uji_akses_file.sh [BASE_URL]
#   BASE_URL bawaan: http://localhost/pemweb-obe
#
# HANYA membaca: semua request berupa GET/HEAD tanpa session, sehingga aman
# dijalankan terhadap instalasi asli (tidak ada data yang ditulis).
# Harus memakai Apache (bukan php -S), karena aturan .htaccess yang diuji.
#
# Memeriksa:
#   - file/folder sensitif (.env, .git, vendor, config, database, src, tests,
#     bin, storage, composer.*) tidak dapat diunduh (403/404, bukan 200);
#   - kode sumber PHP tidak pernah terkirim apa adanya;
#   - directory listing mati;
#   - halaman & aset publik tetap 200;
#   - header keamanan (anti-clickjacking, nosniff, tanpa X-Powered-By).
# =====================================================================
set -u
BASE="${1:-${BASE:-http://localhost/pemweb-obe}}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
LULUS=0; GAGAL=0
hasil() { if [ "$2" = ok ]; then LULUS=$((LULUS+1)); s=LULUS; else GAGAL=$((GAGAL+1)); s=GAGAL; fi; printf '%-5s %-60s %s\n' "$s" "$1" "${3:-}"; }

# Respons sebuah path: kode HTTP; body disimpan di $TMP/body, header di $TMP/head
ambil() { curl -s -o "$TMP/body" -D "$TMP/head" -w '%{http_code}' "$BASE/$1"; }

echo "== Target: $BASE"
curl -s -o /dev/null "$BASE/index.html" || { echo "Server tidak dapat dihubungi"; exit 2; }

echo; echo "== 1. File & folder sensitif tidak boleh dapat diunduh =="
BACKUP=$(ls "$ROOT/database/backups" 2>/dev/null | head -1)
SENSITIF=(
  .env .env.example .gitignore .gitattributes .htaccess api/.htaccess storage/.htaccess
  .git/config .git/HEAD .git/index
  composer.json composer.lock
  vendor/autoload.php vendor/composer/installed.json
  config/database.php
  database/schema.sql database/seed.sql database/ERD.md
  database/migrations/2026_11_04_001_struktur_final.sql database/tests/test_database.sql
  database/backups/ ${BACKUP:+database/backups/$BACKUP}
  src/Auth/Otorisasi.php src/Layanan/AlurLaporan.php
  tests/run_tests.php tests/uji_auth.sh
  bin/buat_akun.php bin/atur_keahlian.php
  storage/ storage/.kunci_batas_laju storage/bukti/
  .postman/resources.yaml postman/ postman/globals/workspace.globals.yaml
)
for p in "${SENSITIF[@]}"; do
    kode=$(ambil "$p")
    case "$kode" in
        403|404) hasil "$p" ok "$kode" ;;
        *) hasil "$p" gagal "$kode (seharusnya 403/404)" ;;
    esac
done

echo; echo "== 2. Kode sumber PHP tidak pernah terkirim =="
for p in api/helpers.php api/middleware.php api/login.php api/laporan.php api/bukti.php api/not_found.php; do
    kode=$(ambil "$p")
    if grep -q "<?php" "$TMP/body"; then hasil "$p" gagal "$kode, body berisi kode PHP"; else hasil "$p (tanpa kode sumber)" ok "$kode"; fi
done
kode=$(ambil api/helpers.php)
[ "$kode" = 404 ] && grep -q '"error"' "$TMP/body" && hasil "api/helpers.php -> JSON 404 (bukan endpoint)" ok "$kode" || hasil "api/helpers.php -> JSON 404" gagal "$kode"

echo; echo "== 3. Directory listing mati =="
for p in js/ api/ database/ src/; do
    kode=$(ambil "$p")
    if grep -qi "Index of" "$TMP/body"; then hasil "$p" gagal "$kode (listing tampil)"; else hasil "$p (tanpa listing)" ok "$kode"; fi
done

echo; echo "== 4. Halaman & aset publik tetap tersedia =="
for p in index.html inventaris.html login.html admin.html teknisi.html styles.css favicon.png \
         LOGO-UNIVERSITAS-BORNEO-TARAKAN-UBT-PUTIH-scaled.webp Kampus-UBT-Pantai-Amal-17062026.webp \
         js/app.js js/admin.js js/teknisi.js api/health.php api/alats.php; do
    kode=$(ambil "$p")
    [ "$kode" = 200 ] && hasil "$p" ok "$kode" || hasil "$p" gagal "$kode (seharusnya 200)"
done
for p in api/me.php api/laporan.php api/ringkasan.php api/tugas.php "api/bukti.php?laporan_id=1"; do
    kode=$(ambil "$p")
    [ "$kode" = 401 ] && hasil "$p tanpa session -> 401" ok || hasil "$p tanpa session" gagal "$kode"
done

echo; echo "== 5. Header keamanan =="
ambil index.html >/dev/null
grep -qi "^X-Frame-Options: SAMEORIGIN" "$TMP/head" && hasil "HTML: X-Frame-Options SAMEORIGIN (anti-clickjacking)" ok || hasil "HTML: X-Frame-Options SAMEORIGIN" gagal "tidak ada"
grep -qi "^X-Content-Type-Options: nosniff" "$TMP/head" && hasil "HTML: X-Content-Type-Options nosniff" ok || hasil "HTML: X-Content-Type-Options nosniff" gagal "tidak ada"
grep -qi "^Referrer-Policy:" "$TMP/head" && hasil "HTML: Referrer-Policy" ok || hasil "HTML: Referrer-Policy" gagal "tidak ada"
for p in api/health.php api/alats.php api/me.php api/; do
    ambil "$p" >/dev/null
    if grep -qi "^X-Powered-By:" "$TMP/head"; then hasil "$p: tanpa X-Powered-By" gagal "$(grep -i '^X-Powered-By:' "$TMP/head" | tr -d '\r')"; else hasil "$p: tanpa X-Powered-By (versi PHP tidak bocor)" ok; fi
done
ambil api/ >/dev/null
grep -qiE "php_version|PHP/[0-9]|D:\\\\|/laragon/" "$TMP/body" && hasil "api/: body tanpa versi PHP / path server" gagal "$(head -c 120 "$TMP/body")" || hasil "api/: body tanpa versi PHP / path server" ok

echo
echo "RINGKASAN AKSES FILE: $LULUS LULUS / $GAGAL GAGAL / $((LULUS+GAGAL)) total ($BASE)"
[ "$GAGAL" = 0 ]
