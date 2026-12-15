/**
 * SIPERKA - komponen pengelolaan inventaris untuk ADMIN (tambah/edit/hapus).
 *
 * STATUS: AKTIF untuk role admin (Tahap 6).
 *   - Semua elemen admin tersembunyi dan tombol Edit/Hapus tidak dirender
 *     sampai aktifkanModeAdmin() dipanggil.
 *   - js/inventaris.js memanggil aktifkanModeAdmin() hanya bila api/me.php
 *     (data dibaca ulang dari database) mengonfirmasi role admin.
 *   - Ini hanya pengaturan tampilan. Keamanan tetap di server: tanpa session
 *     admin yang sah, POST/PUT/DELETE ditolak 401/403 dan pesannya ditampilkan;
 *     setelah 401/403 status sesi diperiksa ulang (onAksesDitolak).
 */
import { tambahAlat, ubahAlat, hapusAlat, ApiError } from './inventaris-api.js';

const FIELD = ['nama', 'kategori', 'jumlah', 'kondisi', 'lokasi'];

const state = {
    siap: false,
    aktif: false,
    pengguna: null,
    modeForm: 'tambah',
    itemEdit: null,
    sibuk: false,
    onBerubah: async () => {},
    tampilkanStatus: () => {},
    onAksesDitolak: () => {},
};

const el = {};

/**
 * Menghubungkan event komponen admin. Aman dipanggil untuk publik:
 * tidak ada yang ditampilkan sebelum aktifkanModeAdmin().
 *
 * @param {{onBerubah: (opsi: {pesan: string}) => Promise<void>, tampilkanStatus: (pesan: string, jenis: string) => void, onAksesDitolak?: (pesan: string) => void}} opsi
 */
export function siapkanAdminInventaris({ onBerubah, tampilkanStatus, onAksesDitolak }) {
    if (state.siap) return;
    state.onBerubah = onBerubah;
    state.tampilkanStatus = tampilkanStatus;
    if (onAksesDitolak) state.onAksesDitolak = onAksesDitolak;

    el.panel = document.querySelector('#panel-admin');
    el.tombolTambah = document.querySelector('#btn-tambah-alat');
    el.dialog = document.querySelector('#dialog-form-alat');
    el.form = document.querySelector('#form-alat');
    el.judul = document.querySelector('#judul-form-alat');
    el.kode = document.querySelector('#form-alat-kode');
    el.status = document.querySelector('#form-alat-status');
    el.simpan = document.querySelector('#btn-simpan-alat');
    el.batal = document.querySelector('#btn-batal-alat');
    el.tutup = document.querySelector('#tutup-form-alat');
    if (!el.panel || !el.dialog || !el.form) return;

    el.tombolTambah?.addEventListener('click', () => bukaForm('tambah'));
    el.form.addEventListener('submit', simpanForm);
    el.batal?.addEventListener('click', tutupForm);
    el.tutup?.addEventListener('click', tutupForm);
    el.dialog.addEventListener('cancel', event => {
        if (state.sibuk) event.preventDefault(); // jangan tutup saat sedang menyimpan
    });
    FIELD.forEach(field => {
        el.form.elements[field]?.addEventListener('input', () => tandaiField(field, ''));
    });

    state.siap = true;
}

/**
 * Mengaktifkan mode admin. HANYA dipanggil setelah login dan role admin
 * terverifikasi oleh server (api/me.php).
 * @param {{nama?: string, role: string}} pengguna
 * @returns {boolean}
 */
export function aktifkanModeAdmin(pengguna) {
    if (!state.siap || pengguna?.role !== 'admin') return false;
    state.aktif = true;
    state.pengguna = pengguna;
    el.panel.hidden = false;
    state.onBerubah({ pesan: '' });
    return true;
}

export function nonaktifkanModeAdmin() {
    state.aktif = false;
    state.pengguna = null;
    if (el.panel) el.panel.hidden = true;
    if (el.dialog?.open) el.dialog.close();
}

export function modeAdminAktif() {
    return state.aktif;
}

/** Tombol Edit/Hapus untuk satu baris; kosong bila mode admin tidak aktif. */
export function tombolAksiAdmin(item) {
    if (!state.aktif) return [];
    const buat = (aksi, teks, kelas) => {
        const tombol = document.createElement('button');
        tombol.type = 'button';
        tombol.className = `btn ${kelas} btn-compact`;
        tombol.dataset.action = aksi;
        tombol.dataset.id = String(item.id);
        tombol.textContent = teks;
        tombol.setAttribute('aria-label', `${teks} ${item.nama}`);
        return tombol;
    };
    return [buat('edit', 'Edit', 'btn-secondary'), buat('hapus', 'Hapus', 'btn-secondary')];
}

/** Dipanggil oleh katalog saat tombol Edit/Hapus diklik. */
export async function tanganiAksiAdmin(aksi, item, tombol) {
    if (!state.aktif || !item) return;
    if (aksi === 'edit') bukaForm('edit', item);
    if (aksi === 'hapus') await konfirmasiHapus(item, tombol);
}

// ---------------------------------------------------------------------
// Formulir tambah / edit
// ---------------------------------------------------------------------
function bukaForm(mode, item = null) {
    if (!state.aktif) return;
    state.modeForm = mode;
    state.itemEdit = item;
    el.form.reset();
    bersihkanError();
    aturStatus('', '');

    if (mode === 'edit' && item) {
        el.judul.textContent = 'Edit Inventaris';
        // Kode inventaris hanya ditampilkan, tidak dapat diubah dari frontend.
        el.kode.textContent = `Kode inventaris: ${item.kode_inventaris ?? 'belum ada'} (dibuat otomatis oleh sistem)`;
        el.kode.hidden = false;
        FIELD.forEach(field => {
            if (el.form.elements[field]) el.form.elements[field].value = String(item[field] ?? '');
        });
        el.simpan.textContent = 'Simpan Perubahan';
    } else {
        el.judul.textContent = 'Tambah Inventaris';
        el.kode.textContent = 'Kode inventaris dibuat otomatis oleh sistem setelah data disimpan.';
        el.kode.hidden = false;
        el.form.elements.kondisi.value = 'Baik';
        el.simpan.textContent = 'Simpan';
    }

    if (typeof el.dialog.showModal === 'function') el.dialog.showModal();
    else el.dialog.setAttribute('open', '');
    el.form.elements.nama?.focus();
}

function tutupForm() {
    if (state.sibuk) return;
    if (el.dialog.open) el.dialog.close();
}

function ambilDataForm() {
    const nilai = field => String(el.form.elements[field]?.value ?? '').trim();
    const jumlah = nilai('jumlah');
    return {
        nama: nilai('nama'),
        kategori: nilai('kategori'),
        // Angka dikirim sebagai number; selain itu dikirim apa adanya agar API yang memvalidasi.
        jumlah: /^\d+$/.test(jumlah) ? Number(jumlah) : jumlah,
        kondisi: nilai('kondisi'),
        lokasi: nilai('lokasi'),
    };
}

async function simpanForm(event) {
    event.preventDefault();
    if (state.sibuk || !state.aktif) return;

    bersihkanError();
    aturSibuk(true);
    aturStatus('Menyimpan data ke server...', '');

    try {
        const data = ambilDataForm();
        const hasil = state.modeForm === 'edit'
            ? await ubahAlat(state.itemEdit.id, data)
            : await tambahAlat(data);

        aturSibuk(false);
        el.dialog.close();
        const pesan = state.modeForm === 'edit'
            ? `Perubahan ${hasil.nama} (${hasil.kode_inventaris}) berhasil disimpan.`
            : `${hasil.nama} berhasil ditambahkan dengan kode ${hasil.kode_inventaris}.`;
        await state.onBerubah({ pesan });
    } catch (error) {
        aturSibuk(false);
        tampilkanErrorForm(error);
    }
}

function tampilkanErrorForm(error) {
    if (!(error instanceof ApiError)) {
        aturStatus('Terjadi kesalahan tak terduga. Silakan coba lagi.', 'is-error');
        console.error(error);
        return;
    }
    // 422: pesan validasi per field langsung di bawah input terkait
    let adaFieldError = false;
    Object.entries(error.details ?? {}).forEach(([field, pesan]) => {
        if (FIELD.includes(field)) {
            tandaiField(field, pesan);
            adaFieldError = true;
        }
    });
    const pesanUmum = error.details?._body ?? (adaFieldError ? 'Periksa kembali kolom yang ditandai merah.' : error.message);
    aturStatus(pesanUmum, 'is-error');

    if (error.status === 404) {
        // Data sudah dihapus pengguna lain -> segarkan katalog
        state.onBerubah({ pesan: '' });
    }
    if (error.status === 401 || error.status === 403) state.onAksesDitolak(pesanUmum);
}

// ---------------------------------------------------------------------
// Hapus
// ---------------------------------------------------------------------
async function konfirmasiHapus(item, tombol) {
    const label = `${item.nama} (${item.kode_inventaris ?? 'tanpa kode'})`;
    if (!window.confirm(`Hapus ${label} dari katalog inventaris?\nData yang dihapus tidak dapat dikembalikan.`)) {
        return;
    }
    if (tombol) {
        tombol.disabled = true;
        tombol.textContent = 'Menghapus...';
    }
    try {
        await hapusAlat(item.id);
        await state.onBerubah({ pesan: `${label} berhasil dihapus.` });
    } catch (error) {
        const pesan = error instanceof ApiError ? error.message : 'Terjadi kesalahan tak terduga. Silakan coba lagi.';
        // 409: alat masih dipakai laporan -> pesan dari API menyebut jumlah laporannya
        state.tampilkanStatus(error?.status === 409 ? `Tidak dapat menghapus ${label}: ${pesan}` : pesan, 'is-error');
        if (error?.status === 404) await state.onBerubah({ pesan: '' });
        if (error?.status === 401 || error?.status === 403) state.onAksesDitolak(pesan);
    } finally {
        if (tombol?.isConnected) {
            tombol.disabled = false;
            tombol.textContent = 'Hapus';
        }
    }
}

// ---------------------------------------------------------------------
// Utilitas tampilan formulir
// ---------------------------------------------------------------------
function tandaiField(field, pesan) {
    const input = el.form.elements[field];
    const wadahError = document.querySelector(`#error-alat-${field}`);
    if (wadahError) wadahError.textContent = pesan;
    if (input) {
        if (pesan) {
            input.setAttribute('aria-invalid', 'true');
            input.setAttribute('aria-describedby', `error-alat-${field}`);
        } else {
            input.removeAttribute('aria-invalid');
        }
    }
}

function bersihkanError() {
    FIELD.forEach(field => tandaiField(field, ''));
}

function aturStatus(pesan, kelas) {
    el.status.className = `form-status ${kelas}`.trim();
    el.status.textContent = pesan;
}

function aturSibuk(sibuk) {
    state.sibuk = sibuk;
    el.form.setAttribute('aria-busy', String(sibuk));
    el.simpan.disabled = sibuk;
    el.batal.disabled = sibuk;
    el.tutup.disabled = sibuk;
    if (sibuk) {
        el.simpan.dataset.teks = el.simpan.textContent;
        el.simpan.textContent = 'Menyimpan...';
    } else if (el.simpan.dataset.teks) {
        el.simpan.textContent = el.simpan.dataset.teks;
    }
}
