/**
 * SIPERKA - klien REST API katalog inventaris (api/alats.php).
 * Kontrak: docs/api.md bagian "Inventaris".
 *
 * Semua fungsi melempar ApiError dengan pesan yang aman ditampilkan ke
 * pengguna (tanpa detail teknis). Pesan dari API untuk 400/404/409/422
 * sudah berupa kalimat umum, sehingga diteruskan apa adanya.
 * Request pengubah data membawa header X-CSRF-Token (js/csrf.js).
 */
import { fetchDenganCsrf } from './csrf.js';

// URL relatif agar berfungsi di http://localhost/pemweb-obe/ maupun http://pemweb-obe.test/
const URL_ALAT = 'api/alats.php';
const BATAS_WAKTU_MS = 10000;

export class ApiError extends Error {
    /**
     * @param {string} pesan Pesan ramah pengguna
     * @param {{status?: number, details?: Record<string, string>, jenis?: string}} [info]
     */
    constructor(pesan, { status = 0, details = {}, jenis = 'http' } = {}) {
        super(pesan);
        this.name = 'ApiError';
        this.status = status;
        this.details = details;
        this.jenis = jenis; // 'http' | 'jaringan' | 'timeout' | 'format'
    }
}

function pesanRamah(status, payload) {
    if (status >= 500) return 'Server sedang mengalami gangguan. Silakan coba beberapa saat lagi.';
    if (status === 401) return 'Sesi login diperlukan untuk melakukan aksi ini.';
    if (status === 403) return 'Akun Anda tidak memiliki izin untuk melakukan aksi ini.';
    if (payload && typeof payload.error === 'string') return payload.error;
    return 'Permintaan tidak dapat diproses. Silakan coba lagi.';
}

async function bacaJsonAman(response) {
    const jenis = response.headers.get('Content-Type') ?? '';
    if (!jenis.includes('application/json')) return null;
    try {
        return await response.json();
    } catch {
        return null;
    }
}

/**
 * @param {string} url
 * @param {{method?: string, body?: object}} [opsi]
 * @returns {Promise<object|null>} payload JSON, atau null untuk 204
 */
async function minta(url, { method = 'GET', body } = {}) {
    const pengendali = new AbortController();
    const penghitung = setTimeout(() => pengendali.abort(), BATAS_WAKTU_MS);

    let response;
    try {
        response = await fetchDenganCsrf(url, {
            method,
            headers: {
                Accept: 'application/json',
                ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
            },
            body: body !== undefined ? JSON.stringify(body) : undefined,
            credentials: 'same-origin',
            signal: pengendali.signal,
        });
    } catch (error) {
        const timeout = error?.name === 'AbortError';
        throw new ApiError(
            timeout
                ? 'Server terlalu lama merespons. Periksa koneksi Anda lalu coba lagi.'
                : 'Tidak dapat terhubung ke server. Periksa koneksi Anda lalu coba lagi.',
            { jenis: timeout ? 'timeout' : 'jaringan' }
        );
    } finally {
        clearTimeout(penghitung);
    }

    // Periksa status lebih dulu; body JSON dibaca setelah status diketahui.
    if (!response.ok) {
        const payloadError = await bacaJsonAman(response);
        if (response.status >= 500) {
            // Kode ref hanya untuk pengembang (mencocokkan error_log server), bukan untuk UI.
            console.warn(`[SIPERKA] ${method} ${url} -> HTTP ${response.status}`, payloadError?.ref ?? '');
        }
        throw new ApiError(pesanRamah(response.status, payloadError), {
            status: response.status,
            details: payloadError?.details ?? {},
        });
    }

    if (response.status === 204) return null;

    const payload = await bacaJsonAman(response);
    if (payload === null || typeof payload !== 'object') {
        throw new ApiError('Data dari server tidak dapat dibaca. Silakan coba lagi.', {
            status: response.status,
            jenis: 'format',
        });
    }
    return payload;
}

/** GET api/alats.php -> array alat */
export async function ambilDaftarAlat() {
    const payload = await minta(URL_ALAT);
    if (!Array.isArray(payload.data)) {
        throw new ApiError('Data dari server tidak dapat dibaca. Silakan coba lagi.', { jenis: 'format' });
    }
    return payload.data;
}

/** GET api/alats.php?id= -> objek alat */
export async function ambilDetailAlat(id) {
    const payload = await minta(`${URL_ALAT}?id=${encodeURIComponent(id)}`);
    if (!payload.data || typeof payload.data !== 'object') {
        throw new ApiError('Data dari server tidak dapat dibaca. Silakan coba lagi.', { jenis: 'format' });
    }
    return payload.data;
}

/**
 * POST api/alats.php (admin). kode_inventaris TIDAK dikirim: dibuat server.
 * @param {{nama: string, kategori: string, jumlah: number|string, kondisi: string, lokasi: string}} data
 */
export async function tambahAlat(data) {
    const payload = await minta(URL_ALAT, { method: 'POST', body: data });
    return payload.data;
}

/** PUT api/alats.php?id= (admin) - penggantian penuh kelima field. */
export async function ubahAlat(id, data) {
    const payload = await minta(`${URL_ALAT}?id=${encodeURIComponent(id)}`, { method: 'PUT', body: data });
    return payload.data;
}

/** DELETE api/alats.php?id= (admin) -> 204; 409 bila masih dirujuk laporan. */
export async function hapusAlat(id) {
    await minta(`${URL_ALAT}?id=${encodeURIComponent(id)}`, { method: 'DELETE' });
}
