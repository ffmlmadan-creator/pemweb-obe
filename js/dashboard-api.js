/**
 * SIPERKA - klien REST API dashboard admin & teknisi (Tahap 7).
 * Kontrak: docs/api.md bagian "Dashboard".
 *
 * Hak akses SELALU diperiksa server (session + role + kepemilikan tugas).
 * Modul ini tidak menyimpan apa pun di localStorage/sessionStorage.
 * Request pengubah data membawa header X-CSRF-Token (js/csrf.js).
 */
import { fetchDenganCsrf } from './csrf.js';

const BATAS_WAKTU_MS = 15000;

export class ApiError extends Error {
    constructor(pesan, { status = 0, details = {}, jenis = 'http' } = {}) {
        super(pesan);
        this.name = 'ApiError';
        this.status = status;
        this.details = details;
        this.jenis = jenis;
    }
}

function pesanRamah(status, payload) {
    if (status >= 500) return 'Server sedang mengalami gangguan. Silakan coba beberapa saat lagi.';
    if (status === 401) return 'Sesi Anda telah berakhir. Silakan login kembali.';
    if (status === 403) return 'Akun Anda tidak memiliki izin untuk melakukan aksi ini.';
    if (payload && typeof payload.error === 'string') return payload.error;
    return 'Permintaan tidak dapat diproses. Silakan coba lagi.';
}

async function minta(url, { method = 'GET', body } = {}) {
    const pengendali = new AbortController();
    const penghitung = setTimeout(() => pengendali.abort(), BATAS_WAKTU_MS);
    let response;
    try {
        response = await fetchDenganCsrf(url, {
            method,
            headers: { Accept: 'application/json', ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}) },
            body: body !== undefined ? JSON.stringify(body) : undefined,
            credentials: 'same-origin',
            cache: 'no-store',
            signal: pengendali.signal,
        });
    } catch (error) {
        const timeout = error?.name === 'AbortError';
        throw new ApiError(timeout
            ? 'Server terlalu lama merespons. Periksa koneksi Anda lalu coba lagi.'
            : 'Tidak dapat terhubung ke server. Periksa koneksi Anda lalu coba lagi.', { jenis: timeout ? 'timeout' : 'jaringan' });
    } finally {
        clearTimeout(penghitung);
    }
    let payload = null;
    if ((response.headers.get('Content-Type') ?? '').includes('application/json')) {
        try { payload = await response.json(); } catch { payload = null; }
    }
    if (!response.ok) {
        throw new ApiError(pesanRamah(response.status, payload), { status: response.status, details: payload?.details ?? {} });
    }
    if (payload === null || typeof payload !== 'object') {
        throw new ApiError('Data dari server tidak dapat dibaca. Silakan coba lagi.', { status: response.status, jenis: 'format' });
    }
    return payload;
}

const qs = params => {
    const p = new URLSearchParams();
    Object.entries(params).forEach(([k, v]) => { if (v !== undefined && v !== null && v !== '') p.set(k, String(v)); });
    const s = p.toString();
    return s ? `?${s}` : '';
};
const id = v => encodeURIComponent(String(v));

// ---- Admin ----------------------------------------------------------
export const ambilRingkasan = async () => (await minta('api/ringkasan.php')).data;
/** @returns {Promise<{data: object[], meta: {total: number, limit: number, offset: number}}>} */
export const cariLaporan = async filter => minta(`api/laporan.php${qs(filter)}`);
export const ambilLaporan = async laporanId => (await minta(`api/laporan.php?id=${id(laporanId)}`)).data;
export const verifikasiLaporan = async (laporanId, body) => minta(`api/verifikasi.php?id=${id(laporanId)}`, { method: 'POST', body });
export const ambilTeknisi = async kategori => minta(`api/teknisi.php${qs({ kategori })}`);
export const tugaskanTeknisi = async (laporanId, body) => minta(`api/penugasan.php?laporan_id=${id(laporanId)}`, { method: 'POST', body });

// ---- Teknisi --------------------------------------------------------
export const daftarTugas = async filter => minta(`api/tugas.php${qs(filter)}`);
export const ambilTugas = async penugasanId => (await minta(`api/tugas.php?id=${id(penugasanId)}`)).data;
export const aksiTugas = async (penugasanId, body) => minta(`api/tugas.php?id=${id(penugasanId)}`, { method: 'PATCH', body });
