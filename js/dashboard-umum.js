/**
 * SIPERKA - utilitas tampilan bersama dashboard admin & teknisi.
 * Semua data dari server dimasukkan lewat textContent (tidak ada innerHTML),
 * sehingga isi laporan dari publik tidak dapat menyisipkan HTML/script.
 */
import { ambilPenggunaAktif, logout, LABEL_ROLE } from './auth-api.js';

export const LABEL_KATEGORI = Object.freeze({
    kelistrikan: 'Kelistrikan', elektronik: 'Elektronik', furnitur: 'Furnitur', sanitasi: 'Sanitasi', jaringan: 'Jaringan',
});
export const LABEL_URGENSI = Object.freeze({ rendah: 'Rendah', sedang: 'Sedang', tinggi: 'Tinggi' });

const KELAS_STATUS = {
    'Menunggu Verifikasi': 'badge-cek', Diverifikasi: 'badge-info', Ditolak: 'badge-rusak',
    Ditugaskan: 'badge-info', 'Dalam Perbaikan': 'badge-cek', Selesai: 'badge-baik',
    Dikerjakan: 'badge-cek', Dibatalkan: 'badge-netral',
};
const KELAS_URGENSI = { tinggi: 'badge-rusak', sedang: 'badge-cek', rendah: 'badge-baik' };
const BULAN = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];

/** Membuat elemen dengan teks aman. */
export function el(tag, { kelas = '', teks = null, attr = {} } = {}, ...anak) {
    const e = document.createElement(tag);
    if (kelas) e.className = kelas;
    if (teks !== null && teks !== undefined) e.textContent = String(teks);
    Object.entries(attr).forEach(([k, v]) => { if (v !== null && v !== undefined && v !== false) e.setAttribute(k, v === true ? '' : String(v)); });
    anak.flat().forEach(a => { if (a) e.append(a); });
    return e;
}

export const badgeStatus = status => el('span', { kelas: `badge ${KELAS_STATUS[status] ?? 'badge-netral'}`, teks: status });
export const badgeUrgensi = u => el('span', { kelas: `badge ${KELAS_URGENSI[u] ?? 'badge-netral'}`, teks: LABEL_URGENSI[u] ?? u });

/** "2026-11-15 09:30:12" (WITA dari server) -> "15 Nov 2026, 09.30 WITA" */
export function formatWaktu(nilai) {
    const m = /^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2}))?/.exec(String(nilai ?? ''));
    if (!m) return '-';
    const tanggal = `${Number(m[3])} ${BULAN[Number(m[2]) - 1]} ${m[1]}`;
    return m[4] ? `${tanggal}, ${m[4]}.${m[5]} WITA` : tanggal;
}

/** Mengisi <dl> dari pasangan [label, nilai | Node]. */
export function isiDaftar(dl, pasangan) {
    dl.replaceChildren(...pasangan.flatMap(([label, nilai, kelas]) => [
        el('dt', { teks: label }),
        nilai instanceof Node ? el('dd', { kelas: kelas ?? '' }, nilai) : el('dd', { kelas: kelas ?? '', teks: nilai ?? '-' }),
    ]));
}

/** Riwayat status sebagai daftar kronologis. */
export function isiRiwayat(ol, riwayat) {
    if (!riwayat?.length) {
        ol.replaceChildren(el('li', { teks: 'Belum ada riwayat.' }));
        return;
    }
    ol.replaceChildren(...riwayat.map(r => el('li', {},
        el('strong', { teks: r.status_lama ? `${r.status_lama} → ${r.status_baru}` : r.status_baru }),
        el('span', { kelas: 'form-help', teks: `${formatWaktu(r.created_at)} · ${r.diubah_oleh_nama ?? 'Pelapor (formulir publik)'}` }),
        r.catatan ? el('span', { kelas: 'form-help', teks: r.catatan }) : null,
    )));
}

/** Bukti foto/video dari endpoint terlindungi api/bukti.php (cookie session ikut otomatis). */
export function tampilkanBukti(wadah, bukti) {
    if (!bukti) {
        wadah.replaceChildren(el('p', { kelas: 'form-help', teks: 'Pelapor tidak melampirkan bukti.' }));
        return;
    }
    const media = bukti.jenis === 'video'
        ? el('video', { kelas: 'bukti-media', attr: { src: bukti.url, controls: true, preload: 'metadata' } })
        : el('img', { kelas: 'bukti-media', attr: { src: bukti.url, alt: 'Bukti kerusakan dari pelapor', loading: 'lazy' } });
    media.addEventListener('error', () => {
        wadah.replaceChildren(el('p', { kelas: 'form-help', teks: 'Bukti tidak dapat dimuat (file tidak tersedia atau sesi berakhir).' }));
    }, { once: true });
    wadah.replaceChildren(media, el('p', { kelas: 'form-help' }, el('a', { teks: 'Buka bukti di tab baru', attr: { href: bukti.url, target: '_blank', rel: 'noopener' } })));
}

export function aturStatus(target, pesan, kelas = '') {
    target.className = `${target.dataset.kelasDasar ?? 'api-status'} ${kelas}`.trim();
    target.textContent = pesan;
}

/** Pesan error 422 per field ke elemen #error-<prefix>-<field>. */
export function tampilkanErrorField(prefix, details = {}) {
    document.querySelectorAll(`[id^="error-${prefix}-"]`).forEach(e => { e.textContent = ''; });
    Object.entries(details).forEach(([field, pesan]) => {
        const wadah = document.querySelector(`#error-${prefix}-${field}`);
        if (wadah) wadah.textContent = pesan;
    });
}

/**
 * Penjaga halaman: tanyakan sesi ke server (api/me.php). Bila belum login atau
 * role tidak sesuai, konten dashboard tidak ditampilkan. Ini hanya tampilan;
 * setiap endpoint tetap menolak (401/403) di server.
 */
export async function siapkanSesi(roleDiminta) {
    const akses = document.querySelector('#akses-info');
    const konten = document.querySelector('#konten-dashboard');
    let pengguna = null;
    try {
        pengguna = await ambilPenggunaAktif();
    } catch (error) {
        akses.replaceChildren(el('p', { kelas: 'api-status is-error', teks: error.message }));
        return null;
    }
    if (!pengguna || pengguna.role !== roleDiminta) {
        const judul = !pengguna ? 'Silakan login terlebih dahulu.' : `Halaman ini khusus ${LABEL_ROLE[roleDiminta]}.`;
        const tujuan = !pengguna ? ['login.html', 'Ke Halaman Login'] : [pengguna.dashboard ?? 'login.html', `Buka Dashboard ${LABEL_ROLE[pengguna.role]}`];
        akses.replaceChildren(
            el('p', { kelas: 'api-status is-error', teks: judul }),
            el('a', { kelas: 'btn btn-primary', teks: tujuan[1], attr: { href: tujuan[0] } }),
        );
        konten.hidden = true;
        return null;
    }
    akses.hidden = true;
    konten.hidden = false;
    document.querySelector('#sesi-nama').textContent = pengguna.nama;
    document.querySelector('#sesi-role').textContent = LABEL_ROLE[pengguna.role];
    document.querySelector('#btn-logout').addEventListener('click', async event => {
        event.currentTarget.disabled = true;
        try { await logout(); } finally { window.location.href = 'login.html'; }
    });
    return pengguna;
}

/** 401 di tengah pemakaian -> sesi berakhir: arahkan ke login. */
export function tanganiSesiBerakhir(error) {
    if (error?.status === 401) {
        window.setTimeout(() => { window.location.href = 'login.html'; }, 1500);
        return true;
    }
    return false;
}
