/**
 * SIPERKA - token CSRF untuk request pengubah data (POST/PUT/PATCH/DELETE).
 *
 * Token dibuat server per session (api/login.php, api/me.php) dan dikirim
 * kembali lewat header X-CSRF-Token; server membandingkannya dengan
 * hash_equals(). Token hanya disimpan di memori modul ini, tidak pernah di
 * localStorage/sessionStorage, dan tidak berguna tanpa cookie session.
 */

let token = null;
let permintaan = null;

const tokenValid = t => typeof t === 'string' && /^[0-9a-f]{64}$/.test(t);

export function simpanTokenCsrf(t) {
    token = tokenValid(t) ? t : null;
}

export function hapusTokenCsrf() {
    token = null;
}

/** Token aktif; diambil dari api/me.php bila belum ada. null bila belum login. */
export async function ambilTokenCsrf() {
    if (token) return token;
    permintaan ??= fetch('api/me.php', { headers: { Accept: 'application/json' }, credentials: 'same-origin', cache: 'no-store' })
        .then(r => (r.ok ? r.json() : null))
        .then(p => { simpanTokenCsrf(p?.csrf_token); return token; })
        .catch(() => null)
        .finally(() => { permintaan = null; });
    return permintaan;
}

/**
 * fetch() yang menyisipkan X-CSRF-Token untuk method selain GET/HEAD.
 * Bila server menolak karena token kedaluwarsa (header X-CSRF-Invalid,
 * mis. setelah login ulang di tab lain), token diambil ulang dan request
 * diulang satu kali.
 */
export async function fetchDenganCsrf(url, opsi = {}) {
    const method = (opsi.method ?? 'GET').toUpperCase();
    if (method === 'GET' || method === 'HEAD') return fetch(url, opsi);

    const kirim = async () => {
        const t = await ambilTokenCsrf();
        return fetch(url, { ...opsi, headers: { ...(opsi.headers ?? {}), ...(t ? { 'X-CSRF-Token': t } : {}) } });
    };
    const response = await kirim();
    if (response.status === 403 && response.headers.get('X-CSRF-Invalid') === '1') {
        hapusTokenCsrf();
        return kirim();
    }
    return response;
}
