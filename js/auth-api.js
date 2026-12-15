/**
 * SIPERKA - klien autentikasi akun internal (api/login.php, logout.php, me.php).
 * Kontrak: docs/api.md bagian "Autentikasi".
 *
 * Keamanan:
 *   - Session disimpan di cookie HttpOnly milik server; JavaScript tidak
 *     pernah melihat ID session. Satu-satunya token yang dipegang JavaScript
 *     adalah token CSRF (js/csrf.js), di memori saja.
 *   - Tidak ada password, token, role, atau data pengguna yang disimpan di
 *     localStorage / sessionStorage. Status login selalu ditanyakan ke server.
 *   - Data pengguna dari me.php hanya untuk tampilan; hak akses tetap
 *     diperiksa server pada setiap request.
 */

import { simpanTokenCsrf, hapusTokenCsrf } from './csrf.js';

const URL_LOGIN = 'api/login.php';
const URL_LOGOUT = 'api/logout.php';
const URL_ME = 'api/me.php';
const BATAS_WAKTU_MS = 10000;

export class AuthError extends Error {
    /** @param {string} pesan @param {{status?: number, jenis?: string}} [info] */
    constructor(pesan, { status = 0, jenis = 'http' } = {}) {
        super(pesan);
        this.name = 'AuthError';
        this.status = status;
        this.jenis = jenis; // 'http' | 'jaringan' | 'timeout' | 'format'
    }
}

function pesanRamah(status, payload) {
    if (status >= 500) return 'Server sedang mengalami gangguan. Silakan coba beberapa saat lagi.';
    // 401/400/403/429: pesan dari API sudah umum (tidak membocorkan keberadaan akun)
    if (payload && typeof payload.error === 'string') return payload.error;
    return 'Permintaan tidak dapat diproses. Silakan coba lagi.';
}

async function minta(url, { method = 'GET', body } = {}) {
    const pengendali = new AbortController();
    const penghitung = setTimeout(() => pengendali.abort(), BATAS_WAKTU_MS);
    let response;
    try {
        response = await fetch(url, {
            method,
            headers: {
                Accept: 'application/json',
                ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
            },
            body: body !== undefined ? JSON.stringify(body) : undefined,
            credentials: 'same-origin',
            cache: 'no-store',
            signal: pengendali.signal,
        });
    } catch (error) {
        const timeout = error?.name === 'AbortError';
        throw new AuthError(
            timeout
                ? 'Server terlalu lama merespons. Periksa koneksi Anda lalu coba lagi.'
                : 'Tidak dapat terhubung ke server. Periksa koneksi Anda lalu coba lagi.',
            { jenis: timeout ? 'timeout' : 'jaringan' }
        );
    } finally {
        clearTimeout(penghitung);
    }

    let payload = null;
    if ((response.headers.get('Content-Type') ?? '').includes('application/json')) {
        try {
            payload = await response.json();
        } catch {
            payload = null;
        }
    }
    if (!response.ok) {
        throw new AuthError(pesanRamah(response.status, payload), { status: response.status });
    }
    if (payload === null || typeof payload !== 'object') {
        throw new AuthError('Data dari server tidak dapat dibaca. Silakan coba lagi.', { status: response.status, jenis: 'format' });
    }
    return payload;
}

function penggunaValid(data) {
    return data && typeof data === 'object'
        && typeof data.nama === 'string' && typeof data.email === 'string'
        && (data.role === 'admin' || data.role === 'teknisi');
}

/**
 * POST api/login.php
 * @returns {Promise<{id: number, nama: string, email: string, role: 'admin'|'teknisi'}>}
 */
export async function login(email, password) {
    const payload = await minta(URL_LOGIN, { method: 'POST', body: { email, password } });
    if (!penggunaValid(payload.data)) {
        throw new AuthError('Data dari server tidak dapat dibaca. Silakan coba lagi.', { jenis: 'format' });
    }
    simpanTokenCsrf(payload.csrf_token);
    return payload.data;
}

/** POST api/logout.php (aman dipanggil walau session sudah berakhir). */
export async function logout() {
    hapusTokenCsrf();
    await minta(URL_LOGOUT, { method: 'POST' });
}

/**
 * GET api/me.php -> pengguna yang sedang login, atau null bila belum login /
 * session tidak berlaku lagi (401). Error lain dilempar.
 */
export async function ambilPenggunaAktif() {
    try {
        const payload = await minta(URL_ME);
        if (!penggunaValid(payload.data)) return null;
        simpanTokenCsrf(payload.csrf_token);
        return payload.data;
    } catch (error) {
        if (error instanceof AuthError && error.status === 401) return null;
        throw error;
    }
}

export const LABEL_ROLE = Object.freeze({ admin: 'Admin Sarpras', teknisi: 'Teknisi' });
