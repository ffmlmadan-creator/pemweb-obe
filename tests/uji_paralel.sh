#!/usr/bin/env bash
# =====================================================================
# SIPERKA - uji request bersamaan untuk penerbitan kode inventaris
#   TEST_DB_NAME=siperka_api_test bash tests/uji_paralel.sh [jumlah_worker] [insert_per_worker]
#
# Menjalankan beberapa proses PHP bersamaan (koneksi DB terpisah), sebagian
# dengan kegagalan transaksi yang disengaja, lalu memeriksa:
#   - tidak ada kode duplikat,
#   - nomor berurutan tanpa celah (kegagalan tidak menghabiskan nomor),
#   - kenaikan sequence = jumlah INSERT yang berhasil,
#   - tidak ada error selain kegagalan yang disengaja.
# Baris uji dihapus di akhir; sequence TETAP naik (sesuai aturan: nomor
# yang sudah diterbitkan tidak dipakai ulang).
# =====================================================================
set -u
DB="${TEST_DB_NAME:-}"
case "$DB" in *test*) ;; *) echo "TOLAK: TEST_DB_NAME harus database uji"; exit 2 ;; esac
[ "$DB" = "pemweb_obe" ] && exit 2
MYSQL="${MYSQL:-/d/laragon/bin/mysql/mysql-5.7.33-winx64/bin/mysql.exe}"
PHP="${PHP:-/d/laragon/bin/php/php-8.4.25-Win32-vs17-x64/php.exe}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W="${1:-8}"; N="${2:-25}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
sql() { "$MYSQL" -uroot -N "$DB" -e "$1" | tr -d '\015'; }

SEQ0=$(sql "SELECT nilai_terakhir FROM urutan_kode WHERE nama='alat_inventaris'")
ALAT0=$(sql "SELECT COUNT(*) FROM alat")
echo "Sebelum: sequence=$SEQ0, alat=$ALAT0. Menjalankan $W worker normal + 2 worker campur (x$N insert) bersamaan..."

for w in $(seq 1 "$W"); do
    "$PHP" "$ROOT/tests/uji_paralel_worker.php" "$N" normal > "$TMP/out_$w.txt" 2> "$TMP/err_$w.txt" &
done
for w in c1 c2; do
    "$PHP" "$ROOT/tests/uji_paralel_worker.php" "$N" campur > "$TMP/out_$w.txt" 2> "$TMP/err_$w.txt" &
done
wait

cat "$TMP"/out_*.txt | tr -d '\015' | sort > "$TMP/semua.txt"
BERHASIL=$(wc -l < "$TMP/semua.txt" | tr -d ' ')
UNIK=$(sort -u "$TMP/semua.txt" | wc -l | tr -d ' ')
SENGAJA=$(cat "$TMP"/err_*.txt | grep -c GAGAL_SENGAJA)
ERROR_LAIN=$(cat "$TMP"/err_*.txt | grep -v GAGAL_SENGAJA | grep -c .)
SEQ1=$(sql "SELECT nilai_terakhir FROM urutan_kode WHERE nama='alat_inventaris'")
DI_DB=$(sql "SELECT COUNT(*) FROM alat WHERE nama='PARALEL-UJI'")
DUP_DB=$(sql "SELECT COUNT(*) FROM (SELECT kode_inventaris FROM alat GROUP BY kode_inventaris HAVING COUNT(*) > 1) d")
HARAP=$(for n in $(seq $((SEQ0 + 1)) "$SEQ1"); do printf 'INV-%03d\n' "$n"; done | sort)
RENTANG=$([ "$(sort "$TMP/semua.txt")" = "$HARAP" ] && echo ya || echo tidak)

LULUS=0; GAGAL=0
cek() { if eval "$2"; then LULUS=$((LULUS+1)); s=LULUS; else GAGAL=$((GAGAL+1)); s=GAGAL; fi; printf '%-5s %-60s %s\n' "$s" "$1" "$3"; }
echo
cek "INSERT berhasil = baris di DB"                      '[ "$BERHASIL" = "$DI_DB" ]'                  "(berhasil=$BERHASIL, db=$DI_DB)"
cek "Jumlah sesuai rencana (normal + separuh campur)"    '[ "$BERHASIL" = $((W*N + 2*(N - N/2))) ]'   "(harap $((W*N + 2*(N - N/2))))"
cek "Tidak ada kode duplikat dari worker"                '[ "$BERHASIL" = "$UNIK" ]'                   "(unik=$UNIK)"
cek "Tidak ada kode duplikat di tabel alat"              '[ "$DUP_DB" = 0 ]'                            "(duplikat=$DUP_DB)"
cek "Kenaikan sequence = jumlah INSERT berhasil"         '[ $((SEQ1 - SEQ0)) = "$BERHASIL" ]'           "(seq $SEQ0 -> $SEQ1)"
cek "Nomor berurutan tanpa celah (gagal tidak memakan nomor)" '[ "$RENTANG" = ya ]'                    "(INV-$(printf %03d $((SEQ0+1))) .. INV-$(printf %03d "$SEQ1"))"
cek "Kegagalan disengaja terjadi & di-rollback"          '[ "$SENGAJA" = $((2*(N/2))) ]'               "(gagal sengaja=$SENGAJA)"
cek "Tidak ada error lain (deadlock/lock timeout)"       '[ "$ERROR_LAIN" = 0 ]'                        "(error lain=$ERROR_LAIN)"

sql "DELETE FROM alat WHERE nama='PARALEL-UJI'"
SEQ2=$(sql "SELECT nilai_terakhir FROM urutan_kode WHERE nama='alat_inventaris'")
cek "Setelah baris uji dihapus, sequence tetap $SEQ1 (tidak turun)" '[ "$SEQ2" = "$SEQ1" ] && [ "$(sql "SELECT COUNT(*) FROM alat")" = "$ALAT0" ]' "(alat=$(sql "SELECT COUNT(*) FROM alat"))"
echo; echo "RINGKASAN PARALEL: $LULUS LULUS / $GAGAL GAGAL"
[ "$GAGAL" = 0 ]
