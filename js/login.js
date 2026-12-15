/**
 * SIPERKA - halaman login petugas (login.html).
 * Status login selalu ditanyakan ke server (api/me.php); tidak ada data
 * login yang disimpan di browser selain cookie session HttpOnly dari server.
 */
import { initThemeToggle } from './utils.js';
import { login, logout, ambilPenggunaAktif, AuthError, LABEL_ROLE } from './auth-api.js';

initThemeToggle();

const el = {
    memuat: document.querySelector('#sesi-memuat'),
    form: document.querySelector('#form-login'),
    email: document.querySelector('#login-email'),
    password: document.querySelector('#login-password'),
    status: document.querySelector('#login-status'),
    tombol: document.querySelector('#btn-login'),
    panel: document.querySelector('#panel-sesi'),
    panelStatus: document.querySelector('#sesi-status'),
    nama: document.querySelector('#sesi-nama'),
    emailSesi: document.querySelector('#sesi-email'),
    role: document.querySelector('#sesi-role'),
    keterangan: document.querySelector('#sesi-keterangan'),
    katalog: document.querySelector('#link-katalog'),
    dashboard: document.querySelector('#link-dashboard'),
    logout: document.querySelector('#btn-logout'),
};

let sibuk = false;

function aturStatus(target, pesan, kelas = '') {
    target.className = `form-status ${kelas}`.trim();
    target.textContent = pesan;
}

function tandaiField(input, pesan) {
    document.querySelector(`#error-${input.id}`).textContent = pesan;
    if (pesan) input.setAttribute('aria-invalid', 'true');
    else input.removeAttribute('aria-invalid');
}

function tampilkanForm(pesan = '', kelas = '') {
    el.memuat.hidden = true;
    el.panel.hidden = true;
    el.form.hidden = false;
    aturStatus(el.status, pesan, kelas);
}

function tampilkanPanel(pengguna, pesan = '') {
    el.memuat.hidden = true;
    el.form.hidden = true;
    el.panel.hidden = false;
    el.nama.textContent = pengguna.nama;
    el.emailSesi.textContent = pengguna.email;
    el.role.textContent = LABEL_ROLE[pengguna.role] ?? pengguna.role;
    const admin = pengguna.role === 'admin';
    el.katalog.textContent = admin ? 'Kelola Inventaris' : 'Buka Katalog Inventaris';
    el.dashboard.href = admin ? 'admin.html' : 'teknisi.html';
    el.dashboard.textContent = admin ? 'Buka Dashboard Admin' : 'Buka Dashboard Teknisi';
    el.keterangan.textContent = admin
        ? 'Sebagai Admin Sarpras, Anda dapat memverifikasi laporan, menugaskan teknisi, dan mengelola data inventaris.'
        : 'Sebagai Teknisi, Anda dapat melihat dan mengerjakan tugas perbaikan yang ditugaskan kepada Anda. Pengelolaan inventaris khusus Admin Sarpras.';
    aturStatus(el.panelStatus, pesan, pesan ? 'is-success' : '');
}

function validasi() {
    const email = el.email.value.trim();
    let valid = true;
    tandaiField(el.email, '');
    tandaiField(el.password, '');
    if (email === '') {
        tandaiField(el.email, 'Email wajib diisi.');
        valid = false;
    } else if (!el.email.checkValidity()) {
        tandaiField(el.email, 'Format email tidak valid.');
        valid = false;
    }
    if (el.password.value === '') {
        tandaiField(el.password, 'Password wajib diisi.');
        valid = false;
    }
    return valid;
}

function aturSibuk(nilai) {
    sibuk = nilai;
    el.form.setAttribute('aria-busy', String(nilai));
    el.tombol.disabled = nilai;
    el.tombol.textContent = nilai ? 'Memproses...' : 'Masuk';
}

el.form.addEventListener('submit', async event => {
    event.preventDefault();
    if (sibuk) return;
    aturStatus(el.status, '');
    if (!validasi()) {
        aturStatus(el.status, 'Periksa kembali kolom yang ditandai merah.', 'is-error');
        return;
    }
    aturSibuk(true);
    aturStatus(el.status, 'Memeriksa akun...');
    try {
        const pengguna = await login(el.email.value.trim(), el.password.value);
        el.password.value = '';
        el.form.reset();
        tampilkanPanel(pengguna, `Login berhasil. Selamat datang, ${pengguna.nama}.`);
        el.panel.querySelector('h3').focus?.();
    } catch (error) {
        el.password.value = '';
        const pesan = error instanceof AuthError ? error.message : 'Terjadi kesalahan tak terduga. Silakan coba lagi.';
        aturStatus(el.status, pesan, 'is-error');
        el.password.focus();
    } finally {
        aturSibuk(false);
    }
});

[el.email, el.password].forEach(input => input.addEventListener('input', () => tandaiField(input, '')));

el.logout.addEventListener('click', async () => {
    el.logout.disabled = true;
    el.logout.textContent = 'Keluar...';
    try {
        await logout();
        tampilkanForm('Anda telah keluar. Sesi sudah diakhiri.', 'is-success');
        el.email.focus();
    } catch (error) {
        aturStatus(el.panelStatus, error instanceof AuthError ? error.message : 'Logout gagal. Silakan coba lagi.', 'is-error');
    } finally {
        el.logout.disabled = false;
        el.logout.textContent = 'Keluar';
    }
});

(async () => {
    try {
        const pengguna = await ambilPenggunaAktif();
        if (pengguna) tampilkanPanel(pengguna);
        else tampilkanForm();
    } catch (error) {
        tampilkanForm(error instanceof AuthError ? error.message : 'Status login tidak dapat diperiksa.', 'is-error');
    }
})();
