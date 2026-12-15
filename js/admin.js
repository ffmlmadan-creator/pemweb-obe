/**
 * SIPERKA - Dashboard Admin Sarpras (admin.html).
 * Ringkasan, pencarian & filter laporan, detail (identitas pelapor + bukti),
 * verifikasi, penugasan / pergantian teknisi. Semua aturan status divalidasi
 * di server (api/verifikasi.php, api/penugasan.php); UI hanya menyesuaikan tampilan.
 */
import { initThemeToggle } from './utils.js';
import {
    ambilRingkasan, cariLaporan, ambilLaporan, verifikasiLaporan, ambilTeknisi, tugaskanTeknisi, ApiError,
} from './dashboard-api.js';
import {
    el, badgeStatus, badgeUrgensi, formatWaktu, isiDaftar, isiRiwayat, tampilkanBukti, aturStatus,
    tampilkanErrorField, siapkanSesi, tanganiSesiBerakhir, LABEL_KATEGORI,
} from './dashboard-umum.js';

initThemeToggle();

const PER_HALAMAN = 20;
const KOLOM = 9;
const BOLEH_DITUGASKAN = ['Diverifikasi', 'Ditugaskan', 'Dalam Perbaikan'];

const $ = s => document.querySelector(s);
const ui = {
    bagian: $('#bagian-laporan'),
    filter: $('#form-filter'),
    status: $('#laporan-status'),
    tbody: $('#daftar-laporan'),
    tabel: $('#laporan-tabel'),
    info: $('#info-halaman'),
    sebelum: $('#btn-sebelumnya'),
    berikut: $('#btn-berikutnya'),
    dialog: $('#dialog-laporan'),
    dialogJudul: $('#judul-dialog-laporan'),
    dialogStatus: $('#dialog-status'),
    dialogIsi: $('#dialog-isi'),
    formVerifikasi: $('#form-verifikasi'),
    formPenugasan: $('#form-penugasan'),
    pilihanTeknisi: $('#pilihan-teknisi'),
};
const state = { offset: 0, total: 0, filter: {}, detail: null, nomorMuat: 0, sibuk: false };

// ---------------------------------------------------------------------
// Ringkasan
// ---------------------------------------------------------------------
async function muatRingkasan() {
    try {
        const r = await ambilRingkasan();
        const s = r.per_status;
        const isi = {
            '#stat-total': r.total, '#stat-menunggu': s['Menunggu Verifikasi'], '#stat-diverifikasi': s.Diverifikasi,
            '#stat-ditugaskan': s.Ditugaskan, '#stat-perbaikan': s['Dalam Perbaikan'], '#stat-selesai': s.Selesai,
            '#stat-ditolak': s.Ditolak, '#stat-teknisi': r.teknisi_aktif,
        };
        Object.entries(isi).forEach(([sel, n]) => { $(sel).textContent = String(n ?? 0); });
    } catch (error) {
        tanganiSesiBerakhir(error);
    }
}

// ---------------------------------------------------------------------
// Daftar laporan
// ---------------------------------------------------------------------
function barisPesan(pesan) {
    ui.tbody.replaceChildren(el('tr', {}, el('td', { kelas: 'td-empty', teks: pesan, attr: { colspan: KOLOM } })));
}

async function muatDaftar() {
    const nomor = ++state.nomorMuat;
    ui.tabel.setAttribute('aria-busy', 'true');
    aturStatus(ui.status, 'Memuat laporan...');
    try {
        const hasil = await cariLaporan({ ...state.filter, limit: PER_HALAMAN, offset: state.offset });
        if (nomor !== state.nomorMuat) return;
        state.total = hasil.meta.total;
        renderDaftar(hasil.data);
    } catch (error) {
        if (nomor !== state.nomorMuat) return;
        if (error instanceof ApiError && error.status === 422) {
            const pesan = Object.values(error.details)[0] ?? error.message;
            aturStatus(ui.status, `Filter tidak valid: ${pesan}`, 'is-error');
        } else {
            aturStatus(ui.status, `Laporan belum dapat dimuat. ${error.message}`, 'is-error');
            tanganiSesiBerakhir(error);
        }
        barisPesan('Data laporan belum dapat ditampilkan.');
    } finally {
        if (nomor === state.nomorMuat) ui.tabel.setAttribute('aria-busy', 'false');
    }
}

function renderDaftar(data) {
    if (data.length === 0) {
        barisPesan(state.total === 0 && Object.keys(state.filter).length === 0
            ? 'Belum ada laporan yang masuk.'
            : 'Tidak ada laporan yang cocok dengan pencarian atau filter.');
    } else {
        ui.tbody.replaceChildren(...data.map(l => {
            const tombol = el('button', { kelas: 'btn btn-primary btn-compact', teks: 'Detail', attr: { type: 'button', 'data-id': l.id, 'aria-label': `Detail laporan nomor ${l.id}` } });
            return el('tr', {},
                el('td', { kelas: 'td-kode', teks: `#${l.id}` }),
                el('td', { teks: formatWaktu(l.created_at) }),
                el('td', { kelas: 'td-nama', teks: l.nama_pelapor }),
                el('td', { teks: LABEL_KATEGORI[l.kategori_fasilitas] ?? l.kategori_fasilitas }),
                el('td', {}, badgeUrgensi(l.tingkat_urgensi)),
                el('td', { teks: l.lokasi_gedung }),
                el('td', {}, badgeStatus(l.status)),
                el('td', { teks: l.teknisi_nama ?? '-' }),
                el('td', { kelas: 'td-aksi' }, tombol),
            );
        }));
    }
    const awal = state.total === 0 ? 0 : state.offset + 1;
    const akhir = Math.min(state.offset + PER_HALAMAN, state.total);
    ui.info.textContent = `${awal}–${akhir} dari ${state.total} laporan`;
    ui.sebelum.disabled = state.offset === 0;
    ui.berikut.disabled = akhir >= state.total;
    aturStatus(ui.status, `Menampilkan ${data.length} laporan (total ${state.total}).`, 'is-success');
}

ui.filter.addEventListener('submit', event => {
    event.preventDefault();
    const data = Object.fromEntries(new FormData(ui.filter).entries());
    state.filter = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v).trim()]).filter(([, v]) => v !== ''));
    state.offset = 0;
    muatDaftar();
});
ui.filter.addEventListener('reset', () => {
    window.setTimeout(() => { state.filter = {}; state.offset = 0; muatDaftar(); }, 0);
});
ui.sebelum.addEventListener('click', () => { state.offset = Math.max(0, state.offset - PER_HALAMAN); muatDaftar(); });
ui.berikut.addEventListener('click', () => { state.offset += PER_HALAMAN; muatDaftar(); });
ui.tbody.addEventListener('click', event => {
    const tombol = event.target.closest('button[data-id]');
    if (tombol) bukaDetail(Number(tombol.dataset.id));
});

// ---------------------------------------------------------------------
// Detail laporan
// ---------------------------------------------------------------------
async function bukaDetail(id, pesan = '') {
    ui.dialogJudul.textContent = `Laporan #${id}`;
    if (!ui.dialog.open) {
        ui.dialogIsi.hidden = true;
        aturStatus(ui.dialogStatus, 'Memuat detail laporan...');
        ui.dialog.showModal();
    }
    try {
        state.detail = await ambilLaporan(id);
        await renderDetail(state.detail);
        ui.dialogIsi.hidden = false;
        aturStatus(ui.dialogStatus, pesan, pesan ? 'is-success' : '');
    } catch (error) {
        aturStatus(ui.dialogStatus, error.message, 'is-error');
        tanganiSesiBerakhir(error);
    }
}

async function renderDetail(d) {
    isiDaftar($('#dl-kerusakan'), [
        ['Status', badgeStatus(d.status)],
        ['Kategori', LABEL_KATEGORI[d.kategori_fasilitas] ?? d.kategori_fasilitas],
        ['Urgensi', badgeUrgensi(d.tingkat_urgensi)],
        ['Jumlah unit', `${d.jumlah_fasilitas} unit`],
        ['Lokasi', d.lokasi_gedung],
        ['Ditemukan', formatWaktu(d.tanggal_ditemukan)],
        ['Dikirim', formatWaktu(d.created_at)],
        ['Alat katalog', d.alat_kode ? `${d.alat_kode} - ${d.alat_nama}` : '-'],
        ['Deskripsi', d.deskripsi_laporan, 'teks-panjang'],
    ]);
    isiDaftar($('#dl-pelapor'), [
        ['Nama', d.nama_pelapor],
        ['NPM / NIP', d.identitas_nomor],
        ['Email', d.email_pelapor],
    ]);
    tampilkanBukti($('#wadah-bukti'), d.bukti);

    // Verifikasi
    const menunggu = d.status === 'Menunggu Verifikasi';
    ui.formVerifikasi.hidden = !menunggu;
    tampilkanErrorField('verifikasi');
    aturStatus($('#verifikasi-status'), '');
    if (menunggu) {
        ui.formVerifikasi.reset();
        isiDaftar($('#dl-verifikasi'), [['Status', 'Belum diverifikasi']]);
    } else {
        isiDaftar($('#dl-verifikasi'), [
            ['Keputusan', d.status === 'Ditolak' ? 'Ditolak' : 'Disetujui'],
            ['Oleh', d.diverifikasi_oleh_nama ?? '-'],
            ['Waktu', formatWaktu(d.diverifikasi_pada)],
            ['Catatan', d.catatan_verifikasi ?? '-', 'teks-panjang'],
        ]);
    }

    // Penugasan
    const aktif = d.penugasan_aktif;
    const pasanganAktif = aktif
        ? [
            ['Teknisi', aktif.teknisi_nama],
            ['Pekerjaan', badgeStatus(aktif.status_pekerjaan)],
            ['Ditugaskan', `${formatWaktu(aktif.ditugaskan_pada)} oleh ${aktif.ditugaskan_oleh_nama}`],
            ['Catatan admin', aktif.catatan_penugasan ?? '-', 'teks-panjang'],
            ['Catatan teknisi', aktif.catatan_pengerjaan ?? 'Belum ada', 'teks-panjang'],
            ['Mulai dikerjakan', aktif.mulai_pada ? formatWaktu(aktif.mulai_pada) : 'Belum dimulai'],
        ]
        : [['Teknisi', d.status === 'Ditolak'
            ? 'Laporan ditolak tidak dapat ditugaskan.'
            : d.status === 'Menunggu Verifikasi' ? 'Verifikasi laporan terlebih dahulu.' : (d.status === 'Selesai' ? '-' : 'Belum ada teknisi.')]];
    isiDaftar($('#dl-penugasan-aktif'), pasanganAktif);
    isiRiwayatPenugasan(d.penugasan);
    isiRiwayat($('#riwayat-status'), d.riwayat);

    const bolehTugaskan = BOLEH_DITUGASKAN.includes(d.status);
    ui.formPenugasan.hidden = !bolehTugaskan;
    if (bolehTugaskan) await siapkanFormPenugasan(d);
}

function isiRiwayatPenugasan(daftar) {
    const ol = $('#riwayat-penugasan');
    if (!daftar?.length) {
        ol.replaceChildren(el('li', { teks: 'Belum pernah ditugaskan.' }));
        return;
    }
    ol.replaceChildren(...daftar.map(p => el('li', {},
        el('strong', { teks: `${p.teknisi_nama} ` }), badgeStatus(p.status_pekerjaan),
        el('span', { kelas: 'form-help', teks: `Ditugaskan ${formatWaktu(p.ditugaskan_pada)} oleh ${p.ditugaskan_oleh_nama}` }),
        p.mulai_pada ? el('span', { kelas: 'form-help', teks: `Mulai dikerjakan ${formatWaktu(p.mulai_pada)}` }) : null,
        p.selesai_pada ? el('span', { kelas: 'form-help', teks: `Selesai ${formatWaktu(p.selesai_pada)}` }) : null,
        p.catatan_penugasan ? el('span', { kelas: 'form-help', teks: `Catatan admin: ${p.catatan_penugasan}` }) : null,
        p.catatan_pengerjaan ? el('span', { kelas: 'form-help', teks: `Catatan teknisi: ${p.catatan_pengerjaan}` }) : null,
    )));
}

async function siapkanFormPenugasan(d) {
    const aktif = d.penugasan_aktif;
    ui.formPenugasan.reset();
    tampilkanErrorField('penugasan');
    aturStatus($('#penugasan-status'), '');
    $('#btn-tugaskan').textContent = aktif ? 'Ganti Teknisi' : 'Tugaskan Teknisi';
    const disarankan = d.keahlian_disarankan ?? [];
    $('#keahlian-disarankan').textContent = disarankan.length
        ? `Keahlian yang sesuai kategori ${LABEL_KATEGORI[d.kategori_fasilitas]}: ${disarankan.join(', ')}. Pilihan tetap di tangan Anda.`
        : `Tidak ada tag keahlian khusus untuk kategori ${LABEL_KATEGORI[d.kategori_fasilitas]}. Pilih teknisi secara manual.`;

    ui.pilihanTeknisi.replaceChildren(el('legend', { kelas: 'sr-only', teks: 'Pilih teknisi' }), el('p', { kelas: 'form-help', teks: 'Memuat daftar teknisi...' }));
    try {
        const { data } = await ambilTeknisi(d.kategori_fasilitas);
        if (data.length === 0) {
            ui.pilihanTeknisi.replaceChildren(el('legend', { kelas: 'sr-only', teks: 'Pilih teknisi' }),
                el('p', { kelas: 'form-help', teks: 'Belum ada teknisi aktif. Akun teknisi dibuat pengelola sistem melalui CLI (docs/akun-internal.md).' }));
            $('#btn-tugaskan').disabled = true;
            return;
        }
        $('#btn-tugaskan').disabled = false;
        ui.pilihanTeknisi.replaceChildren(el('legend', { kelas: 'sr-only', teks: 'Pilih teknisi' }), ...data.map(t => {
            const sedangMenangani = aktif && aktif.teknisi_id === t.id;
            const tags = t.keahlian.length
                ? t.keahlian.map(k => el('span', { kelas: `tag${disarankan.includes(k) ? ' tag-sesuai' : ''}`, teks: k }))
                : [el('span', { kelas: 'tag', teks: 'Belum ada tag keahlian' })];
            return el('label', {},
                el('input', { attr: { type: 'radio', name: 'teknisi_id', value: t.id, disabled: sedangMenangani } }),
                el('span', {},
                    el('strong', { teks: t.nama }),
                    t.sesuai ? el('span', { kelas: 'badge badge-baik', teks: ' Sesuai kategori' }) : null,
                    el('span', { kelas: 'form-help', teks: sedangMenangani ? 'Sedang menangani laporan ini' : `${t.beban_aktif} tugas aktif` }),
                    el('span', {}, ...tags),
                ),
            );
        }));
    } catch (error) {
        ui.pilihanTeknisi.replaceChildren(el('legend', { kelas: 'sr-only', teks: 'Pilih teknisi' }), el('p', { kelas: 'api-status is-error', teks: error.message }));
        tanganiSesiBerakhir(error);
    }
}

// ---------------------------------------------------------------------
// Aksi: verifikasi & penugasan
// ---------------------------------------------------------------------
function aturSibuk(tombol, sibuk, teksSibuk) {
    state.sibuk = sibuk;
    tombol.disabled = sibuk;
    if (sibuk) {
        tombol.dataset.teks = tombol.textContent;
        tombol.textContent = teksSibuk;
    } else if (tombol.dataset.teks) {
        tombol.textContent = tombol.dataset.teks;
    }
}

async function setelahBerhasil(pesan) {
    await Promise.all([bukaDetail(state.detail.id, pesan), muatDaftar(), muatRingkasan()]);
}

async function tanganiGagal(error, prefix, statusEl) {
    tampilkanErrorField(prefix, error?.details ?? {});
    aturStatus(statusEl, error instanceof ApiError ? error.message : 'Terjadi kesalahan tak terduga.', 'is-error');
    if (tanganiSesiBerakhir(error)) return;
    if (error?.status === 409) {
        // Data sudah berubah (admin lain / status baru): tampilkan kondisi terkini
        const pesan = error.message;
        await Promise.all([bukaDetail(state.detail.id), muatDaftar(), muatRingkasan()]);
        aturStatus(ui.dialogStatus, pesan, 'is-error');
    }
}

ui.formVerifikasi.addEventListener('submit', async event => {
    event.preventDefault();
    if (state.sibuk || !state.detail) return;
    const keputusan = ui.formVerifikasi.elements.keputusan.value;
    const catatan = $('#verifikasi-catatan').value.trim();
    tampilkanErrorField('verifikasi');
    if (keputusan === 'Ditolak' && catatan.length < 10) {
        tampilkanErrorField('verifikasi', { catatan_verifikasi: 'Alasan penolakan wajib diisi (minimal 10 karakter).' });
        aturStatus($('#verifikasi-status'), 'Periksa kembali catatan verifikasi.', 'is-error');
        return;
    }
    const tombol = $('#btn-verifikasi');
    aturSibuk(tombol, true, 'Menyimpan...');
    try {
        const hasil = await verifikasiLaporan(state.detail.id, { keputusan, ...(catatan ? { catatan_verifikasi: catatan } : {}) });
        aturSibuk(tombol, false);
        await setelahBerhasil(hasil.message);
    } catch (error) {
        aturSibuk(tombol, false);
        await tanganiGagal(error, 'verifikasi', $('#verifikasi-status'));
    }
});

ui.formPenugasan.addEventListener('submit', async event => {
    event.preventDefault();
    if (state.sibuk || !state.detail) return;
    const pilihan = ui.formPenugasan.querySelector('input[name="teknisi_id"]:checked');
    tampilkanErrorField('penugasan');
    if (!pilihan) {
        tampilkanErrorField('penugasan', { teknisi_id: 'Pilih salah satu teknisi.' });
        aturStatus($('#penugasan-status'), 'Pilih teknisi terlebih dahulu.', 'is-error');
        return;
    }
    const aktif = state.detail.penugasan_aktif;
    if (aktif && !window.confirm(`Ganti teknisi ${aktif.teknisi_nama}? Penugasan lama akan ditandai Dibatalkan (riwayat tetap tersimpan).`)) {
        return;
    }
    const catatan = $('#penugasan-catatan').value.trim();
    const tombol = $('#btn-tugaskan');
    aturSibuk(tombol, true, 'Menyimpan...');
    try {
        const hasil = await tugaskanTeknisi(state.detail.id, {
            teknisi_id: Number(pilihan.value),
            ...(catatan ? { catatan_penugasan: catatan } : {}),
            ...(aktif ? { ganti_penugasan_id: aktif.id } : {}),
        });
        aturSibuk(tombol, false);
        await setelahBerhasil(hasil.message);
    } catch (error) {
        aturSibuk(tombol, false);
        await tanganiGagal(error, 'penugasan', $('#penugasan-status'));
    }
});

$('#tutup-dialog-laporan').addEventListener('click', () => ui.dialog.close());
ui.dialog.addEventListener('cancel', event => { if (state.sibuk) event.preventDefault(); });
ui.dialog.addEventListener('close', () => {
    // hentikan video bukti yang mungkin sedang diputar
    ui.dialog.querySelectorAll('video').forEach(v => v.pause());
});

// ---------------------------------------------------------------------
(async () => {
    const pengguna = await siapkanSesi('admin');
    if (!pengguna) return;
    ui.bagian.hidden = false;
    muatRingkasan();
    muatDaftar();
})();
