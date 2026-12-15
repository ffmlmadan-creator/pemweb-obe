/**
 * SIPERKA - Dashboard Teknisi (teknisi.html).
 * Hanya tugas milik akun yang login (server menyaring berdasarkan session).
 * Notifikasi tugas baru = penugasan berstatus "Ditugaskan"; hilang setelah
 * teknisi menekan Mulai Kerjakan (status laporan -> Dalam Perbaikan).
 */
import { initThemeToggle } from './utils.js';
import { daftarTugas, ambilTugas, aksiTugas, ApiError } from './dashboard-api.js';
import {
    el, badgeStatus, badgeUrgensi, formatWaktu, isiDaftar, isiRiwayat, tampilkanBukti, aturStatus,
    tampilkanErrorField, siapkanSesi, tanganiSesiBerakhir, LABEL_KATEGORI,
} from './dashboard-umum.js';

initThemeToggle();

const KOLOM = 7;
const LABEL_PEKERJAAN = { Ditugaskan: 'Baru', Dikerjakan: 'Dikerjakan', Selesai: 'Selesai', Dibatalkan: 'Dialihkan' };
const $ = s => document.querySelector(s);
const ui = {
    bagian: $('#bagian-tugas'),
    filter: $('#form-filter'),
    status: $('#tugas-status'),
    tbody: $('#daftar-tugas'),
    tabel: $('#tugas-tabel'),
    notif: $('#daftar-notifikasi'),
    dialog: $('#dialog-tugas'),
    dialogJudul: $('#judul-dialog-tugas'),
    dialogStatus: $('#dialog-status'),
    dialogIsi: $('#dialog-isi'),
    form: $('#form-pengerjaan'),
    catatan: $('#catatan-pengerjaan'),
    simpan: $('#btn-simpan-catatan'),
    mulai: $('#btn-mulai'),
    selesai: $('#btn-selesai'),
};
const state = { filter: {}, tugas: null, sibuk: false, nomorMuat: 0 };

// ---------------------------------------------------------------------
// Daftar, ringkasan, notifikasi
// ---------------------------------------------------------------------
async function muatTugas() {
    const nomor = ++state.nomorMuat;
    ui.tabel.setAttribute('aria-busy', 'true');
    aturStatus(ui.status, 'Memuat tugas...');
    try {
        const { data, meta } = await daftarTugas(state.filter);
        if (nomor !== state.nomorMuat) return;
        $('#stat-baru').textContent = String(meta.ringkasan.Ditugaskan);
        $('#stat-dikerjakan').textContent = String(meta.ringkasan.Dikerjakan);
        $('#stat-selesai').textContent = String(meta.ringkasan.Selesai);
        renderNotifikasi(meta.notifikasi);
        renderTabel(data);
    } catch (error) {
        if (nomor !== state.nomorMuat) return;
        aturStatus(ui.status, `Tugas belum dapat dimuat. ${error.message}`, 'is-error');
        ui.tbody.replaceChildren(el('tr', {}, el('td', { kelas: 'td-empty', teks: 'Data tugas belum dapat ditampilkan.', attr: { colspan: KOLOM } })));
        tanganiSesiBerakhir(error);
    } finally {
        if (nomor === state.nomorMuat) ui.tabel.setAttribute('aria-busy', 'false');
    }
}

function renderNotifikasi(daftar) {
    if (!daftar.length) {
        ui.notif.replaceChildren(el('li', { kelas: 'form-help', teks: 'Tidak ada tugas baru.' }));
        return;
    }
    ui.notif.replaceChildren(...daftar.map(n => el('li', { kelas: 'notif-item' },
        el('h4', { teks: `Laporan #${n.laporan_id} ` }, badgeUrgensi(n.tingkat_urgensi)),
        el('p', { teks: n.ringkasan_kerusakan }),
        el('p', { teks: `Lokasi: ${n.lokasi_gedung}` }),
        el('p', { teks: `Ditugaskan: ${formatWaktu(n.ditugaskan_pada)}` }),
        el('button', { kelas: 'btn btn-primary btn-compact', teks: 'Lihat Detail', attr: { type: 'button', 'data-id': n.penugasan_id } }),
    )));
}

function renderTabel(data) {
    if (!data.length) {
        ui.tbody.replaceChildren(el('tr', {}, el('td', {
            kelas: 'td-empty', attr: { colspan: KOLOM },
            teks: Object.keys(state.filter).length ? 'Tidak ada tugas yang cocok dengan pencarian atau filter.' : 'Belum ada tugas yang ditugaskan kepada Anda.',
        })));
        aturStatus(ui.status, 'Tidak ada tugas untuk ditampilkan.');
        return;
    }
    ui.tbody.replaceChildren(...data.map(t => {
        const dialihkan = t.status_pekerjaan === 'Dibatalkan';
        const aksi = dialihkan
            ? el('span', { kelas: 'form-help', teks: 'Dialihkan ke teknisi lain' })
            : el('button', { kelas: 'btn btn-primary btn-compact', teks: 'Detail', attr: { type: 'button', 'data-id': t.id, 'aria-label': `Detail tugas laporan nomor ${t.laporan_id}` } });
        return el('tr', {},
            el('td', { kelas: 'td-kode', teks: `#${t.laporan_id}` }),
            el('td', { teks: LABEL_KATEGORI[t.kategori_fasilitas] ?? t.kategori_fasilitas }),
            el('td', {}, badgeUrgensi(t.tingkat_urgensi)),
            el('td', { teks: t.lokasi_gedung }),
            el('td', { teks: formatWaktu(t.ditugaskan_pada) }),
            el('td', {}, el('span', { kelas: badgeStatus(t.status_pekerjaan).className, teks: LABEL_PEKERJAAN[t.status_pekerjaan] ?? t.status_pekerjaan })),
            el('td', { kelas: 'td-aksi' }, aksi),
        );
    }));
    aturStatus(ui.status, `Menampilkan ${data.length} tugas.`, 'is-success');
}

ui.filter.addEventListener('submit', event => {
    event.preventDefault();
    const data = Object.fromEntries(new FormData(ui.filter).entries());
    state.filter = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v).trim()]).filter(([, v]) => v !== ''));
    muatTugas();
});
ui.filter.addEventListener('reset', () => { window.setTimeout(() => { state.filter = {}; muatTugas(); }, 0); });
[ui.tbody, ui.notif].forEach(wadah => wadah.addEventListener('click', event => {
    const tombol = event.target.closest('button[data-id]');
    if (tombol) bukaTugas(Number(tombol.dataset.id));
}));

// ---------------------------------------------------------------------
// Detail & aksi
// ---------------------------------------------------------------------
async function bukaTugas(id, pesan = '') {
    if (!ui.dialog.open) {
        ui.dialogIsi.hidden = true;
        ui.dialogJudul.textContent = 'Detail Tugas';
        aturStatus(ui.dialogStatus, 'Memuat detail tugas...');
        ui.dialog.showModal();
    }
    try {
        state.tugas = await ambilTugas(id);
        renderDetail(state.tugas);
        ui.dialogIsi.hidden = false;
        aturStatus(ui.dialogStatus, pesan, pesan ? 'is-success' : '');
    } catch (error) {
        aturStatus(ui.dialogStatus, error.message, 'is-error');
        tanganiSesiBerakhir(error);
    }
}

function renderDetail(t) {
    ui.dialogJudul.textContent = `Tugas Laporan #${t.laporan_id}`;
    isiDaftar($('#dl-tugas'), [
        ['Pekerjaan', badgeStatus(t.status_pekerjaan)],
        ['Status laporan', badgeStatus(t.status_laporan)],
        ['Kategori', LABEL_KATEGORI[t.kategori_fasilitas] ?? t.kategori_fasilitas],
        ['Urgensi', badgeUrgensi(t.tingkat_urgensi)],
        ['Jumlah unit', `${t.jumlah_fasilitas} unit`],
        ['Lokasi', t.lokasi_gedung],
        ['Ditemukan', formatWaktu(t.tanggal_ditemukan)],
        ['Deskripsi', t.deskripsi_laporan, 'teks-panjang'],
    ]);
    tampilkanBukti($('#wadah-bukti'), t.bukti);
    isiDaftar($('#dl-admin'), [
        ['Ditugaskan', `${formatWaktu(t.ditugaskan_pada)} oleh ${t.ditugaskan_oleh_nama}`],
        ['Catatan', t.catatan_penugasan ?? 'Tidak ada catatan.', 'teks-panjang'],
    ]);
    const aktif = t.status_pekerjaan === 'Ditugaskan' || t.status_pekerjaan === 'Dikerjakan';
    ui.catatan.value = t.catatan_pengerjaan ?? '';
    ui.catatan.readOnly = !aktif;
    ui.simpan.hidden = !aktif;
    ui.mulai.hidden = t.status_pekerjaan !== 'Ditugaskan';
    ui.selesai.hidden = t.status_pekerjaan !== 'Dikerjakan';
    tampilkanErrorField('tugas');
    aturStatus($('#pengerjaan-status'), aktif ? '' : 'Pekerjaan sudah selesai; catatan tidak dapat diubah lagi.');
    isiRiwayat($('#riwayat-tugas'), t.riwayat);
}

async function jalankanAksi(tombol, teksSibuk, body) {
    if (state.sibuk || !state.tugas) return;
    state.sibuk = true;
    const teksAwal = tombol.textContent;
    [ui.simpan, ui.mulai, ui.selesai].forEach(b => { b.disabled = true; });
    tombol.textContent = teksSibuk;
    tampilkanErrorField('tugas');
    aturStatus($('#pengerjaan-status'), '');
    try {
        const hasil = await aksiTugas(state.tugas.id, body);
        state.tugas = hasil.data;
        renderDetail(state.tugas);
        aturStatus($('#pengerjaan-status'), hasil.message, 'is-success');
        muatTugas();
    } catch (error) {
        tampilkanErrorField('tugas', error?.details ?? {});
        aturStatus($('#pengerjaan-status'), error instanceof ApiError ? error.message : 'Terjadi kesalahan tak terduga.', 'is-error');
        if (!tanganiSesiBerakhir(error) && (error?.status === 409 || error?.status === 404)) {
            muatTugas(); // status sudah berubah / tugas dialihkan
        }
    } finally {
        state.sibuk = false;
        tombol.textContent = teksAwal;
        [ui.simpan, ui.mulai, ui.selesai].forEach(b => { b.disabled = false; });
    }
}

ui.form.addEventListener('submit', event => {
    event.preventDefault();
    const catatan = ui.catatan.value.trim();
    if (!catatan) {
        tampilkanErrorField('tugas', { catatan_pengerjaan: 'Catatan pengerjaan wajib diisi.' });
        return;
    }
    jalankanAksi(ui.simpan, 'Menyimpan...', { aksi: 'catatan', catatan_pengerjaan: catatan });
});
ui.mulai.addEventListener('click', () => jalankanAksi(ui.mulai, 'Memproses...', { aksi: 'mulai' }));
ui.selesai.addEventListener('click', () => {
    const catatan = ui.catatan.value.trim();
    if (!catatan) {
        tampilkanErrorField('tugas', { catatan_pengerjaan: 'Isi catatan pengerjaan sebelum menandai pekerjaan selesai.' });
        return;
    }
    if (!window.confirm('Tandai pekerjaan ini selesai? Status laporan akan menjadi Selesai.')) return;
    jalankanAksi(ui.selesai, 'Memproses...', { aksi: 'selesai', catatan_pengerjaan: catatan });
});

$('#tutup-dialog-tugas').addEventListener('click', () => ui.dialog.close());
ui.dialog.addEventListener('cancel', event => { if (state.sibuk) event.preventDefault(); });
ui.dialog.addEventListener('close', () => ui.dialog.querySelectorAll('video').forEach(v => v.pause()));

(async () => {
    const pengguna = await siapkanSesi('teknisi');
    if (!pengguna) return;
    ui.bagian.hidden = false;
    muatTugas();
})();
