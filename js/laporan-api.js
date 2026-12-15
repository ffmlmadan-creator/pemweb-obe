/**
 * SIPERKA - klien REST API pelaporan kerusakan (POST api/laporan.php).
 * Kontrak: docs/api.md bagian "Laporan Kerusakan".
 *
 * Body dikirim sebagai FormData (multipart/form-data) karena formulir dapat
 * memuat file bukti. Header Content-Type TIDAK diset manual agar browser
 * menambahkan boundary multipart dengan benar.
 */

// URL relatif agar berfungsi di http://localhost/pemweb-obe/ maupun http://pemweb-obe.test/
const URL_LAPORAN = 'api/laporan.php';
const BATAS_WAKTU_MS = 60000; // unggahan video hingga 10 MB dapat memerlukan waktu

/** Sama dengan PenyimpananBukti::UKURAN_MAKS dan MIME_DIIZINKAN di backend. */
export const BUKTI_MAKS_BYTE = 10 * 1024 * 1024;
export const BUKTI_DIIZINKAN = {
    'image/jpeg': ['jpg', 'jpeg'],
    'image/png': ['png'],
    'image/webp': ['webp'],
    'video/mp4': ['mp4'],
    'video/webm': ['webm'],
    'video/quicktime': ['mov'],
};

/**
 * Tanggal "hari ini" menurut standar waktu aplikasi: Asia/Makassar (WITA,
 * UTC+8, tanpa DST) - sama dengan validasi PHP (LaporanValidator) dan MySQL.
 * Dihitung dari instan waktu, tidak bergantung zona waktu perangkat pengguna.
 * @param {Date} [waktu]
 * @returns {string} YYYY-MM-DD
 */
export function tanggalHariIniWita(waktu = new Date()) {
    const OFFSET_WITA_MS = 8 * 60 * 60 * 1000;
    return new Date(waktu.getTime() + OFFSET_WITA_MS).toISOString().slice(0, 10);
}

/**
 * Idempotency-Key acak (UUID v4). crypto.randomUUID() hanya tersedia pada
 * konteks aman (https/localhost); host http lain memakai getRandomValues().
 */
export function buatKunciIdempotensi() {
    if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
        return crypto.randomUUID();
    }
    const b = crypto.getRandomValues(new Uint8Array(16));
    b[6] = (b[6] & 0x0f) | 0x40; // versi 4
    b[8] = (b[8] & 0x3f) | 0x80; // varian RFC 4122
    const h = [...b].map(x => x.toString(16).padStart(2, '0')).join('');
    return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

export class LaporanError extends Error {
    /**
     * @param {string} pesan Pesan ramah pengguna (tanpa detail teknis)
     * @param {{status?: number, details?: Record<string, string>, jenis?: string}} [info]
     */
    constructor(pesan, { status = 0, details = {}, jenis = 'http' } = {}) {
        super(pesan);
        this.name = 'LaporanError';
        this.status = status;
        this.details = details;
        this.jenis = jenis; // 'http' | 'jaringan' | 'timeout' | 'format'
    }
}

/**
 * Pemeriksaan awal file bukti sebelum dikirim. Server tetap memeriksa ISI
 * file (finfo); pemeriksaan ini hanya mencegah unggahan yang pasti ditolak.
 * @param {File} file
 * @returns {string} pesan error, atau '' bila file dapat dikirim
 */
export function periksaFileBukti(file) {
    if (!file || file.size === 0) return 'File bukti kosong atau tidak dapat dibaca.';
    const ekstensi = (file.name.split('.').pop() ?? '').toLowerCase();
    const tipeDikenal = Object.prototype.hasOwnProperty.call(BUKTI_DIIZINKAN, file.type);
    const ekstensiDikenal = Object.values(BUKTI_DIIZINKAN).flat().includes(ekstensi);
    // Sebagian browser tidak mengisi file.type (mis. .mov) -> andalkan ekstensi
    const cocok = tipeDikenal ? BUKTI_DIIZINKAN[file.type].includes(ekstensi) || ekstensiDikenal : (file.type === '' && ekstensiDikenal);
    if (!cocok) return 'Format file tidak didukung. Gunakan JPG, PNG, WEBP, MP4, WEBM, atau MOV.';
    if (file.size > BUKTI_MAKS_BYTE) return 'Ukuran file bukti maksimal 10 MB.';
    return '';
}

function pesanRamah(status, payload) {
    if (status >= 500) return 'Server sedang mengalami gangguan sehingga laporan belum tersimpan. Silakan coba kirim lagi beberapa saat lagi.';
    if (status === 422) return 'Laporan belum dapat dikirim. Periksa kembali kolom yang ditandai merah.';
    // 429 (rate limit) & 409 (konflik Idempotency-Key): pesan API sudah ramah
    if ((status === 429 || status === 409) && typeof payload?.error === 'string') return payload.error;
    if (status === 400 && typeof payload?.error === 'string') return `Laporan belum dapat dikirim. ${payload.error}.`.replace('..', '.');
    return 'Laporan belum dapat dikirim. Silakan coba lagi.';
}

async function bacaJsonAman(response) {
    if (!(response.headers.get('Content-Type') ?? '').includes('application/json')) return null;
    try {
        return await response.json();
    } catch {
        return null;
    }
}

/**
 * Mengirim laporan. Hanya dianggap berhasil bila server membalas 2xx
 * dengan nomor laporan.
 *
 * @param {FormData} formData
 * @param {string} kunci Idempotency-Key. Pakai key YANG SAMA saat mengulang
 *   pengiriman yang hasilnya belum diketahui (jaringan putus, timeout, 5xx):
 *   server tidak akan membuat laporan kedua dan mengembalikan hasil pertama.
 * @returns {Promise<{id: number, status: string, created_at: string, diulang: boolean}>}
 */
export async function kirimLaporan(formData, kunci) {
    const pengendali = new AbortController();
    const penghitung = setTimeout(() => pengendali.abort(), BATAS_WAKTU_MS);

    let response;
    try {
        response = await fetch(URL_LAPORAN, {
            method: 'POST',
            // tanpa Content-Type: boundary multipart diatur browser
            headers: { Accept: 'application/json', ...(kunci ? { 'Idempotency-Key': kunci } : {}) },
            body: formData,
            credentials: 'same-origin',
            signal: pengendali.signal,
        });
    } catch (error) {
        const timeout = error?.name === 'AbortError';
        throw new LaporanError(
            timeout
                ? 'Server terlalu lama merespons dan laporan belum dapat dipastikan tersimpan. Periksa koneksi Anda, lalu kirim kembali.'
                : 'Tidak dapat terhubung ke server sehingga laporan belum terkirim. Periksa koneksi Anda, lalu kirim kembali.',
            { jenis: timeout ? 'timeout' : 'jaringan' }
        );
    } finally {
        clearTimeout(penghitung);
    }

    if (!response.ok) {
        const payload = await bacaJsonAman(response);
        if (response.status >= 500) {
            // Kode ref hanya untuk pengembang (mencocokkan error_log server), bukan untuk UI.
            console.warn(`[SIPERKA] POST ${URL_LAPORAN} -> HTTP ${response.status}`, payload?.ref ?? '');
        }
        throw new LaporanError(pesanRamah(response.status, payload), {
            status: response.status,
            details: payload?.details ?? {},
        });
    }

    const payload = await bacaJsonAman(response);
    const data = payload?.data;
    if (!data || !Number.isInteger(data.id)) {
        throw new LaporanError('Respons server tidak dapat dibaca, sehingga status laporan belum dapat dipastikan.', {
            status: response.status,
            jenis: 'format',
        });
    }
    return { ...data, diulang: response.headers.get('Idempotent-Replayed') === 'true' };
}
