/**
 * SIPERKA - katalog inventaris publik (hanya baca).
 * Data diambil dari GET api/alats.php (lihat docs/api.md); pencarian,
 * filter, dan batas baris diproses lokal tanpa request tambahan.
 */
import { initThemeToggle, ringkasInventaris, formatRingkasanAlat } from './utils.js';
import { ambilDaftarAlat, ambilDetailAlat, ApiError } from './inventaris-api.js';
import {
    siapkanAdminInventaris, tombolAksiAdmin, tanganiAksiAdmin, modeAdminAktif,
    aktifkanModeAdmin, nonaktifkanModeAdmin,
} from './inventaris-admin.js';
import { ambilPenggunaAktif, logout, AuthError, LABEL_ROLE } from './auth-api.js';

initThemeToggle();

const KOLOM_TABEL = 8;
const JEDA_CARI_MS = 200;
const NAMA_BULAN = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli',
    'Agustus', 'September', 'Oktober', 'November', 'Desember'];

const el = {
    tbody: document.querySelector('#daftar-alat'),
    tabel: document.querySelector('#katalog-tabel'),
    status: document.querySelector('#katalog-status'),
    retry: document.querySelector('#katalog-retry'),
    tombolRetry: document.querySelector('#btn-retry-katalog'),
    tombolFilter: document.querySelectorAll('[data-filter]'),
    cari: document.querySelector('#input-cari'),
    kategori: document.querySelector('#pilih-kategori'),
    limit: document.querySelector('#pilih-limit'),
    statJenis: document.querySelector('#stat-jenis'),
    statTotal: document.querySelector('#stat-total'),
    statCek: document.querySelector('#stat-cek'),
    dialog: document.querySelector('#dialog-detail'),
    dialogIsi: document.querySelector('#isi-dialog-detail'),
    dialogStatus: document.querySelector('#status-dialog-detail'),
    dialogRingkasan: document.querySelector('#ringkasan-dialog-detail'),
    dialogTutup: document.querySelector('#tutup-dialog'),
};

const state = {
    inventaris: [],
    sudahDimuat: false,
    sedangMemuat: false,
    kondisi: 'Semua',
    nomorDetail: 0,
};

// ---------------------------------------------------------------------
// Penyimpanan preferensi (aman bila localStorage diblokir)
// ---------------------------------------------------------------------
function bacaPreferensi(kunci, bawaan) {
    try {
        return localStorage.getItem(kunci) ?? bawaan;
    } catch {
        return bawaan;
    }
}
function simpanPreferensi(kunci, nilai) {
    try {
        localStorage.setItem(kunci, nilai);
    } catch {
        /* abaikan */
    }
}

// ---------------------------------------------------------------------
// Status katalog: loading / success / empty / error
// ---------------------------------------------------------------------
function aturStatus(pesan, kelas = '') {
    el.status.className = `api-status ${kelas}`.trim();
    el.status.textContent = pesan;
}

function barisPesan(pesan) {
    const tr = document.createElement('tr');
    const td = document.createElement('td');
    td.colSpan = KOLOM_TABEL;
    td.className = 'td-empty';
    td.textContent = pesan;
    tr.append(td);
    el.tbody.replaceChildren(tr);
}

function aturSibuk(sibuk) {
    state.sedangMemuat = sibuk;
    el.tabel?.setAttribute('aria-busy', String(sibuk));
    if (el.tombolRetry) {
        el.tombolRetry.disabled = sibuk;
        el.tombolRetry.textContent = sibuk ? 'Memuat...' : 'Muat Ulang Data';
    }
}

/**
 * Memuat katalog dari API.
 * @param {{pesan?: string}} [opsi] pesan sukses setelah operasi admin
 */
async function muatKatalog({ pesan = '' } = {}) {
    if (state.sedangMemuat) return;
    aturSibuk(true);
    el.retry.hidden = true;
    aturStatus('Memuat data inventaris dari server...');
    if (!state.sudahDimuat) barisPesan('Memuat data inventaris...');

    try {
        state.inventaris = await ambilDaftarAlat();
        state.sudahDimuat = true;
        renderRingkasan();
        perbaruiTampilan(pesan);
    } catch (error) {
        const pesanError = error instanceof ApiError
            ? error.message
            : 'Terjadi kesalahan saat memuat katalog. Silakan coba lagi.';
        if (!(error instanceof ApiError)) console.error(error);
        aturStatus(`Katalog belum dapat dimuat. ${pesanError}`, 'is-error');
        el.retry.hidden = false;
        if (!state.sudahDimuat) {
            barisPesan('Data inventaris belum dapat ditampilkan.');
            renderRingkasan();
        }
    } finally {
        aturSibuk(false);
    }
}

function renderRingkasan() {
    if (!state.sudahDimuat) {
        el.statJenis.textContent = '-';
        el.statTotal.textContent = '-';
        el.statCek.textContent = '-';
        return;
    }
    const ringkasan = ringkasInventaris(state.inventaris);
    el.statJenis.textContent = `${ringkasan.jenisAlat} Jenis`;
    el.statTotal.textContent = `${ringkasan.totalUnit} Unit`;
    el.statCek.textContent = `${ringkasan.perluCek} Jenis`;
}

// ---------------------------------------------------------------------
// Pencarian, filter, dan batas baris (lokal, tanpa request baru)
// ---------------------------------------------------------------------
function dataTersaring() {
    const kataKunci = el.cari.value.toLowerCase().trim();
    const kategori = el.kategori.value;

    return state.inventaris.filter(item => {
        if (state.kondisi !== 'Semua' && item.kondisi !== state.kondisi) return false;
        if (kategori !== '' && item.kategori !== kategori) return false;
        if (kataKunci === '') return true;
        return [item.kode_inventaris, item.nama, item.lokasi, item.kategori]
            .some(nilai => String(nilai ?? '').toLowerCase().includes(kataKunci));
    });
}

function perbaruiTampilan(pesanSukses = '') {
    if (!state.sudahDimuat) return;

    if (state.inventaris.length === 0) {
        barisPesan('Belum ada data inventaris yang tercatat.');
        aturStatus(pesanSukses || 'Katalog inventaris masih kosong.', pesanSukses ? 'is-success' : '');
        return;
    }

    const hasil = dataTersaring();
    const limit = Number(el.limit.value) || 5;
    const ditampilkan = hasil.slice(0, limit);

    if (hasil.length === 0) {
        barisPesan('Tidak ada fasilitas yang cocok dengan pencarian atau filter.');
        aturStatus(pesanSukses || 'Menampilkan 0 hasil. Ubah kata kunci atau filter untuk melihat data lain.', pesanSukses ? 'is-success' : '');
        return;
    }

    renderBaris(ditampilkan);
    const ringkas = `Menampilkan ${ditampilkan.length} dari ${hasil.length} fasilitas`
        + (hasil.length !== state.inventaris.length ? ` (total ${state.inventaris.length} di katalog).` : '.');
    aturStatus(pesanSukses ? `${pesanSukses} ${ringkas}` : ringkas, 'is-success');
}

function kelasBadge(kondisi) {
    if (kondisi === 'Baik') return 'badge badge-baik';
    if (kondisi === 'Rusak') return 'badge badge-rusak';
    return 'badge badge-cek';
}

function sel(teks, kelas = '') {
    const td = document.createElement('td');
    if (kelas) td.className = kelas;
    td.textContent = teks;
    return td;
}

function renderBaris(items) {
    const baris = items.map((item, index) => {
        const tr = document.createElement('tr');

        const tdKondisi = document.createElement('td');
        const badge = document.createElement('span');
        badge.className = kelasBadge(item.kondisi);
        badge.textContent = item.kondisi;
        tdKondisi.append(badge);

        const tdAksi = document.createElement('td');
        tdAksi.className = 'td-aksi';
        const tombolDetail = document.createElement('button');
        tombolDetail.type = 'button';
        tombolDetail.className = 'btn btn-primary btn-compact';
        tombolDetail.dataset.action = 'detail';
        tombolDetail.dataset.id = String(item.id);
        tombolDetail.textContent = 'Detail';
        tombolDetail.setAttribute('aria-label', `Detail ${item.nama}`);
        // Tombol Edit/Hapus hanya muncul bila mode admin aktif (Tahap 6)
        tdAksi.append(tombolDetail, ...tombolAksiAdmin(item));

        tr.append(
            sel(String(index + 1)),
            sel(item.kode_inventaris ?? '—', 'td-kode'),
            sel(item.nama, 'td-nama'),
            sel(item.kategori),
            sel(item.lokasi),
            tdKondisi,
            sel(`${item.jumlah} Unit`),
            tdAksi
        );
        return tr;
    });
    el.tbody.replaceChildren(...baris);
}

// ---------------------------------------------------------------------
// Dialog detail - data diambil langsung dari GET api/alats.php?id=
// ---------------------------------------------------------------------
function formatWaktu(nilai) {
    const cocok = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})/.exec(String(nilai ?? ''));
    if (!cocok) return '-';
    const [, th, bl, tg, jam, menit] = cocok;
    return `${Number(tg)} ${NAMA_BULAN[Number(bl) - 1]} ${th}, ${jam}.${menit} WITA`;
}

function isiDialog(alat) {
    const baris = [
        ['Kode Inventaris', alat.kode_inventaris ?? 'Belum ada kode'],
        ['Nama Alat', alat.nama],
        ['Kategori', alat.kategori],
        ['Lokasi', alat.lokasi],
        ['Kondisi', alat.kondisi],
        ['Jumlah Unit', `${alat.jumlah} Unit`],
        ['Tercatat', formatWaktu(alat.created_at)],
        ['Diperbarui', formatWaktu(alat.updated_at)],
    ];
    el.dialogIsi.replaceChildren(...baris.flatMap(([label, nilai]) => {
        const dt = document.createElement('dt');
        dt.textContent = label;
        const dd = document.createElement('dd');
        dd.textContent = nilai;
        return [dt, dd];
    }));
    el.dialogRingkasan.textContent = `${alat.kode_inventaris ?? '-'} | ${formatRingkasanAlat(alat)}`;
}

async function bukaDialogDetail(id) {
    const nomor = ++state.nomorDetail; // abaikan respons lama bila pengguna membuka detail lain
    el.dialogIsi.replaceChildren();
    el.dialogRingkasan.textContent = '';
    el.dialogStatus.className = 'api-status';
    el.dialogStatus.textContent = 'Memuat rincian dari server...';
    el.dialogStatus.hidden = false;
    if (!el.dialog.open) {
        if (typeof el.dialog.showModal === 'function') el.dialog.showModal();
        else el.dialog.setAttribute('open', '');
    }

    try {
        const alat = await ambilDetailAlat(id);
        if (nomor !== state.nomorDetail) return;
        el.dialogStatus.hidden = true;
        el.dialogStatus.textContent = '';
        isiDialog(alat);
    } catch (error) {
        if (nomor !== state.nomorDetail) return;
        el.dialogStatus.className = 'api-status is-error';
        el.dialogStatus.textContent = error instanceof ApiError
            ? (error.status === 404 ? 'Data ini sudah tidak tersedia di katalog.' : error.message)
            : 'Rincian belum dapat dimuat. Silakan coba lagi.';
        if (!(error instanceof ApiError)) console.error(error);
        if (error?.status === 404) muatKatalog();
    }
}

// ---------------------------------------------------------------------
// Event
// ---------------------------------------------------------------------
el.tombolFilter.forEach(tombol => {
    tombol.addEventListener('click', () => {
        state.kondisi = tombol.dataset.filter;
        el.tombolFilter.forEach(t => {
            const aktif = t === tombol;
            t.classList.toggle('is-active', aktif);
            t.setAttribute('aria-pressed', String(aktif));
        });
        perbaruiTampilan();
    });
});

let penundaCari;
el.cari.addEventListener('input', () => {
    clearTimeout(penundaCari);
    penundaCari = setTimeout(() => perbaruiTampilan(), JEDA_CARI_MS);
});

el.kategori.addEventListener('change', () => perbaruiTampilan());

el.limit.value = bacaPreferensi('siperka_item_limit', '5');
if (!el.limit.value) el.limit.value = '5';
el.limit.addEventListener('change', () => {
    simpanPreferensi('siperka_item_limit', el.limit.value);
    perbaruiTampilan();
});

el.tombolRetry.addEventListener('click', () => muatKatalog());

el.tbody.addEventListener('click', event => {
    const tombol = event.target.closest('button[data-action]');
    if (!tombol) return;
    const id = Number(tombol.dataset.id);
    const aksi = tombol.dataset.action;

    if (aksi === 'detail') {
        bukaDialogDetail(id);
        return;
    }
    if (modeAdminAktif()) {
        const item = state.inventaris.find(alat => alat.id === id);
        tanganiAksiAdmin(aksi, item, tombol);
    }
});

el.dialogTutup.addEventListener('click', () => el.dialog.close());
el.dialog.addEventListener('click', event => {
    if (event.target === el.dialog) el.dialog.close();
});
el.dialog.addEventListener('close', () => {
    state.nomorDetail++; // batalkan render detail yang masih menunggu
});

// ---------------------------------------------------------------------
// Sesi petugas: status login & role SELALU dari server (api/me.php).
// Mode admin hanya mengatur tampilan; CRUD tetap diperiksa server (401/403).
// ---------------------------------------------------------------------
const sesi = {
    panel: document.querySelector('#panel-sesi'),
    nama: document.querySelector('#sesi-nama'),
    role: document.querySelector('#sesi-role'),
    logout: document.querySelector('#btn-logout'),
    dashboard: document.querySelector('#link-dashboard'),
};

async function perbaruiSesi() {
    let pengguna = null;
    try {
        pengguna = await ambilPenggunaAktif();
    } catch {
        pengguna = null; // server tidak terjangkau -> anggap publik
    }

    if (!pengguna) {
        sesi.panel.hidden = true;
    } else {
        sesi.nama.textContent = pengguna.nama;
        sesi.role.textContent = LABEL_ROLE[pengguna.role] ?? pengguna.role;
        // Kembali ke dashboard sesuai role (alamat dari server, api/me.php)
        sesi.dashboard.href = pengguna.dashboard ?? 'login.html';
        sesi.dashboard.textContent = `Dashboard ${LABEL_ROLE[pengguna.role] ?? ''}`.trim();
        sesi.panel.hidden = false;
    }

    const bolehKelola = pengguna?.role === 'admin' && pengguna?.izin?.kelola_inventaris === true;
    if (bolehKelola && !modeAdminAktif()) {
        aktifkanModeAdmin(pengguna);
    } else if (!bolehKelola && modeAdminAktif()) {
        nonaktifkanModeAdmin();
        perbaruiTampilan(); // hilangkan tombol Edit/Hapus
    }
}

sesi.logout.addEventListener('click', async () => {
    sesi.logout.disabled = true;
    try {
        await logout();
        await perbaruiSesi();
        aturStatus('Anda telah keluar. Sesi petugas sudah diakhiri.', 'is-success');
    } catch (error) {
        aturStatus(error instanceof AuthError ? error.message : 'Logout gagal. Silakan coba lagi.', 'is-error');
    } finally {
        sesi.logout.disabled = false;
    }
});

siapkanAdminInventaris({
    onBerubah: opsi => muatKatalog(opsi),
    tampilkanStatus: (pesan, kelas) => aturStatus(pesan, kelas),
    // 401/403 dari server (sesi berakhir, akun dinonaktifkan, role diubah) -> cek ulang sesi
    onAksesDitolak: async pesan => {
        await perbaruiSesi();
        if (!modeAdminAktif()) aturStatus(pesan, 'is-error'); // dialog admin sudah ditutup
    },
});

muatKatalog();
perbaruiSesi();
