/**
 * SIPERKA - beranda (index.html): tombol tema dan formulir pelaporan kerusakan.
 */
import { initThemeToggle } from './utils.js';
import { kirimLaporan, periksaFileBukti, LaporanError, tanggalHariIniWita, buatKunciIdempotensi } from './laporan-api.js';

initThemeToggle();

// =====================================================================
// Formulir pelaporan kerusakan -> POST api/laporan.php (Tahap 5)
// Validasi klien membantu pengguna; server (LaporanValidator) tetap sumber
// validasi utama. Data pribadi tidak disimpan di localStorage.
// =====================================================================
const formLapor = document.querySelector('#lapor-form');
const statusForm = document.querySelector('#form-status');
const previewData = document.querySelector('#preview-data');
const previewList = document.querySelector('#preview-list');
const judulPreview = document.querySelector('#judul-preview-data');
const tombolKirim = document.querySelector('#btn-kirim-laporan');
const tombolReset = document.querySelector('#btn-reset-laporan');
const inputBukti = document.querySelector('#bukti-kerusakan');
const infoBukti = document.querySelector('#info-bukti_kerusakan');

const kategoriValid = ['kelistrikan', 'elektronik', 'furnitur', 'sanitasi', 'jaringan'];
const urgensiValid = ['rendah', 'sedang', 'tinggi'];

// Urutan sesuai tampilan formulir (untuk fokus ke field pertama yang salah)
const FIELD_LAPORAN = [
    'nama_pelapor', 'identitas_nomor', 'email_pelapor', 'kategori_fasilitas', 'tingkat_urgensi',
    'jumlah_fasilitas', 'lokasi_gedung', 'tanggal_ditemukan', 'bukti_kerusakan', 'deskripsi_laporan'
];
const FIELD_TEKS = FIELD_LAPORAN.filter(field => field !== 'bukti_kerusakan');

const labelKategori = {
    kelistrikan: 'Kelistrikan & Penerangan',
    elektronik: 'Peralatan Elektronik (AC / Proyektor)',
    furnitur: 'Furnitur (Meja / Kursi / Lemari)',
    sanitasi: 'Sanitasi & Plumbing (Toilet / Air)',
    jaringan: 'Infrastruktur Komputer / Jaringan'
};
const NAMA_BULAN = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli',
    'Agustus', 'September', 'Oktober', 'November', 'Desember'];

let sedangMengirim = false;
// Idempotency-Key pengiriman yang hasilnya belum diketahui. Hanya di memori
// (bukan localStorage); diganti baru setiap kali isian berubah atau sukses.
let kunciPengiriman = null;

/** Nilai teks yang sudah dinormalisasi (trim) dari formulir. */
function ambilNilaiForm() {
    const data = {};
    FIELD_TEKS.forEach(field => {
        data[field] = String(formLapor.elements[field]?.value ?? '').trim();
    });
    return data;
}

/** "Hari ini" menurut WITA (Asia/Makassar), sama dengan validasi server. */
function tanggalHariIni() {
    return tanggalHariIniWita();
}

function validateForm(data, file) {
    const errors = {};
    const {
        nama_pelapor: nama, identitas_nomor: identitas, email_pelapor: email,
        kategori_fasilitas: kategori, tingkat_urgensi: urgensi, jumlah_fasilitas: jumlahRaw,
        lokasi_gedung: lokasi, tanggal_ditemukan: tanggal, deskripsi_laporan: deskripsi
    } = data;
    const jumlah = Number(jumlahRaw);

    if (!nama) {
        errors.nama_pelapor = 'Nama pelapor wajib diisi.';
    } else if (nama.length < 3) {
        errors.nama_pelapor = 'Nama pelapor minimal 3 karakter.';
    } else if (nama.length > 100) {
        errors.nama_pelapor = 'Nama pelapor maksimal 100 karakter.';
    }

    if (!identitas) {
        errors.identitas_nomor = 'NPM atau NIP wajib diisi.';
    } else if (identitas.length > 30 || !/^\d[\d .-]*$/.test(identitas)) {
        errors.identitas_nomor = 'NPM / NIP hanya berisi angka (boleh dipisah spasi, titik, atau tanda hubung), maksimal 30 karakter.';
    }

    if (!email) {
        errors.email_pelapor = 'Email sivitas wajib diisi.';
    } else if (email.length > 190 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        errors.email_pelapor = 'Format email tidak valid.';
    }

    if (!kategori) {
        errors.kategori_fasilitas = 'Kategori kerusakan wajib dipilih.';
    } else if (!kategoriValid.includes(kategori)) {
        errors.kategori_fasilitas = 'Kategori yang dipilih tidak terdaftar.';
    }

    if (!urgensi) {
        errors.tingkat_urgensi = 'Tingkat urgensi wajib dipilih.';
    } else if (!urgensiValid.includes(urgensi)) {
        errors.tingkat_urgensi = 'Tingkat urgensi tidak valid.';
    }

    if (!jumlahRaw) {
        errors.jumlah_fasilitas = 'Jumlah fasilitas rusak wajib diisi.';
    } else if (!/^\d+$/.test(jumlahRaw) || !Number.isInteger(jumlah) || jumlah < 1 || jumlah > 65535) {
        errors.jumlah_fasilitas = 'Jumlah harus berupa bilangan bulat 1 sampai 65535.';
    }

    if (!lokasi) {
        errors.lokasi_gedung = 'Lokasi gedung dan ruangan wajib diisi.';
    } else if (lokasi.length > 150) {
        errors.lokasi_gedung = 'Lokasi maksimal 150 karakter.';
    }

    if (!tanggal) {
        errors.tanggal_ditemukan = 'Tanggal ditemukan wajib diisi.';
    } else if (!/^\d{4}-\d{2}-\d{2}$/.test(tanggal)) {
        errors.tanggal_ditemukan = 'Format tanggal tidak valid.';
    } else if (tanggal > tanggalHariIni()) {
        errors.tanggal_ditemukan = 'Tanggal pelaporan tidak boleh melebihi hari ini.';
    }

    if (file) {
        const pesanFile = periksaFileBukti(file);
        if (pesanFile) errors.bukti_kerusakan = pesanFile;
    }

    if (!deskripsi) {
        errors.deskripsi_laporan = 'Uraian masalah wajib diisi.';
    } else if (deskripsi.length < 10) {
        errors.deskripsi_laporan = 'Uraian masalah minimal 10 karakter agar jelas bagi teknisi.';
    } else if (deskripsi.length > 5000) {
        errors.deskripsi_laporan = 'Uraian masalah maksimal 5000 karakter.';
    }

    return errors;
}

function aturStatus(pesan, kelas = '') {
    statusForm.className = `form-status ${kelas}`.trim();
    statusForm.textContent = pesan;
}

function tandaiField(field, pesan) {
    const errorSpan = document.querySelector(`#error-${field}`);
    if (errorSpan) errorSpan.textContent = pesan;
    const inputEl = formLapor.elements[field];
    if (!inputEl) return;
    if (pesan) inputEl.setAttribute('aria-invalid', 'true');
    else inputEl.removeAttribute('aria-invalid');
}

function bersihkanStatusForm() {
    if (!formLapor) return;
    FIELD_LAPORAN.forEach(field => tandaiField(field, ''));
    aturStatus('');
    if (previewData) previewData.hidden = true;
    if (previewList) previewList.replaceChildren();
}

/** Tampilkan error di dekat field terkait lalu fokus ke field pertama yang salah. */
function tampilkanErrorField(errors) {
    const salah = FIELD_LAPORAN.filter(field => errors[field]);
    salah.forEach(field => tandaiField(field, errors[field]));
    if (salah.length > 0) formLapor.elements[salah[0]]?.focus();
    return salah.length;
}

function formatUkuran(byte) {
    return byte >= 1024 * 1024 ? `${(byte / 1024 / 1024).toFixed(1)} MB` : `${Math.max(1, Math.round(byte / 1024))} KB`;
}

function perbaruiInfoBukti() {
    const file = inputBukti?.files?.[0];
    tandaiField('bukti_kerusakan', '');
    if (!file) {
        infoBukti.textContent = '';
        return;
    }
    const pesan = periksaFileBukti(file);
    if (pesan) {
        // Tolak sebelum dikirim: kosongkan pilihan agar file tidak ikut terkirim
        inputBukti.value = '';
        infoBukti.textContent = '';
        tandaiField('bukti_kerusakan', `${file.name}: ${pesan}`);
        return;
    }
    infoBukti.textContent = `File dipilih: ${file.name} (${formatUkuran(file.size)})`;
}

function aturMengirim(aktif) {
    sedangMengirim = aktif;
    formLapor.setAttribute('aria-busy', String(aktif));
    tombolKirim.disabled = aktif;
    tombolReset.disabled = aktif;
    tombolKirim.textContent = aktif ? 'Mengirim Laporan...' : 'Kirim Laporan Kerusakan';
}

function formatWaktu(nilai) {
    const cocok = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})/.exec(String(nilai ?? ''));
    if (!cocok) return '-';
    const [, th, bl, tg, jam, menit] = cocok;
    return `${Number(tg)} ${NAMA_BULAN[Number(bl) - 1]} ${th}, ${jam}.${menit} WITA`;
}

/** Tanda terima ditampilkan memakai area pratinjau yang sudah ada. */
function tampilkanTandaTerima(hasil, ringkas) {
    previewList.replaceChildren();
    [
        ['Nomor Laporan', `#${hasil.id}`],
        ['Status', hasil.status],
        ['Waktu Dikirim', formatWaktu(hasil.created_at)],
        ['Kategori', labelKategori[ringkas.kategori_fasilitas] ?? ringkas.kategori_fasilitas],
        ['Lokasi', ringkas.lokasi_gedung],
    ].forEach(([label, nilai]) => {
        const li = document.createElement('li');
        const strong = document.createElement('strong');
        strong.textContent = `${label}: `;
        li.append(strong, document.createTextNode(String(nilai)));
        previewList.append(li);
    });
    if (judulPreview) judulPreview.textContent = 'Tanda Terima Laporan';
    previewData.hidden = false;
}

async function kirimFormulir(event) {
    event.preventDefault();
    if (sedangMengirim) return; // cegah pengiriman ganda

    const nilai = ambilNilaiForm();
    const file = inputBukti?.files?.[0] ?? null;

    bersihkanStatusForm();
    const errors = validateForm(nilai, file);
    if (tampilkanErrorField(errors) > 0) {
        aturStatus('Laporan belum dapat dikirim. Periksa kembali kolom yang ditandai merah.', 'is-error');
        return;
    }

    // FormData dari nilai yang sudah dinormalisasi (trim) + file bukti bila ada
    const formData = new FormData();
    Object.entries(nilai).forEach(([field, isi]) => formData.append(field, isi));
    if (file) formData.append('bukti_kerusakan', file, file.name);

    // Key yang sama dipakai ulang bila pengiriman sebelumnya belum jelas hasilnya
    kunciPengiriman ??= buatKunciIdempotensi();

    aturMengirim(true);
    aturStatus(file ? 'Mengirim laporan dan mengunggah bukti...' : 'Mengirim laporan...');

    try {
        const hasil = await kirimLaporan(formData, kunciPengiriman);

        // Berhasil hanya setelah server mengonfirmasi penyimpanan
        kunciPengiriman = null;
        aturMengirim(false);
        formLapor.reset(); // memicu bersihkanStatusForm melalui event reset
        aturStatus(hasil.diulang
            ? `Laporan Anda sudah diterima sebelumnya dengan nomor #${hasil.id} (tidak tercatat dua kali) dan sedang menunggu verifikasi petugas Sarpras.`
            : `Laporan berhasil dikirim dengan nomor #${hasil.id} dan sedang menunggu verifikasi petugas Sarpras.`, 'is-success');
        tampilkanTandaTerima(hasil, nilai);
        statusForm.scrollIntoView({ behavior: 'smooth', block: 'center' });
    } catch (error) {
        aturMengirim(false);
        if (!(error instanceof LaporanError)) {
            console.error(error);
            aturStatus('Terjadi kesalahan tak terduga. Isian Anda tetap tersimpan di formulir; silakan coba kirim lagi.', 'is-error');
            return;
        }
        // 409: key bentrok dengan isi lain -> pengiriman berikutnya memakai key baru
        if (error.status === 409) kunciPengiriman = null;
        // Isian TIDAK dihapus agar pengguna dapat memperbaiki/mengirim ulang
        const adaField = tampilkanErrorField(error.details ?? {}) > 0;
        const tambahan = adaField ? '' : ' Isian Anda tetap tersimpan di formulir.';
        aturStatus(`${error.message}${tambahan}`, 'is-error');
        if (!adaField) tombolKirim.focus();
    }
}

if (formLapor && statusForm && tombolKirim) {
    const inputTanggal = formLapor.elements.tanggal_ditemukan;
    if (inputTanggal) {
        inputTanggal.max = tanggalHariIni();
        // Perbarui batas bila halaman dibiarkan terbuka melewati tengah malam WITA
        inputTanggal.addEventListener('focus', () => { inputTanggal.max = tanggalHariIni(); });
    }

    formLapor.addEventListener('submit', kirimFormulir);

    // Isian berubah = laporan berbeda -> key pengiriman baru
    const lupakanKunci = () => { if (!sedangMengirim) kunciPengiriman = null; };
    formLapor.addEventListener('input', lupakanKunci);
    formLapor.addEventListener('change', lupakanKunci);

    formLapor.addEventListener('reset', () => {
        if (sedangMengirim) return;
        bersihkanStatusForm();
        if (judulPreview) judulPreview.textContent = 'Pratinjau Data Laporan';
        if (infoBukti) infoBukti.textContent = '';
    });

    // Hapus tanda error sebuah field begitu pengguna memperbaikinya
    FIELD_TEKS.forEach(field => {
        const el = formLapor.elements[field];
        el?.addEventListener(el.tagName === 'SELECT' ? 'change' : 'input', () => tandaiField(field, ''));
    });

    inputBukti?.addEventListener('change', perbaruiInfoBukti);
}
