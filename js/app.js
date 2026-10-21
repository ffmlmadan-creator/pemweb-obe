import {
    hitungStatistikLaporan,
    filterLaporanByUrgensi,
    cariLaporanById,
    formatRingkasanLaporan
} from './laporan-service.js';
import { initThemeToggle } from './utils.js';

initThemeToggle();

const daftarLaporanKerusakan = [
    {
        id: 101,
        namaPelapor: 'Rizki Ramadhan',
        npm: '2440302001',
        kategoriFasilitas: 'jaringan',
        tingkatUrgensi: 'tinggi',
        lokasiGedung: 'Gedung SBSN, Lab Komputer 1',
        tanggalDitemukan: '2026-09-18',
        status: 'Dalam Perbaikan'
    },
    {
        id: 102,
        namaPelapor: 'Ahmad Fauzi',
        npm: '2440302015',
        kategoriFasilitas: 'elektronik',
        tingkatUrgensi: 'sedang',
        lokasiGedung: 'Gedung Rektorat Lt 2',
        tanggalDitemukan: '2026-09-19',
        status: 'Menunggu Verifikasi'
    },
    {
        id: 103,
        namaPelapor: 'Nurul Hidayah',
        npm: '2440302022',
        kategoriFasilitas: 'sanitasi',
        tingkatUrgensi: 'rendah',
        lokasiGedung: 'Gedung Dekanat FT',
        tanggalDitemukan: '2026-09-20',
        status: 'Selesai'
    },
    {
        id: 104,
        namaPelapor: 'Budi Santoso',
        npm: '2440302030',
        kategoriFasilitas: 'kelistrikan',
        tingkatUrgensi: 'tinggi',
        lokasiGedung: 'Lab Teknik Komputer',
        tanggalDitemukan: '2026-09-21',
        status: 'Dalam Perbaikan'
    }
];

try {
    const statistik = hitungStatistikLaporan(daftarLaporanKerusakan);
    const laporanDarurat = filterLaporanByUrgensi(daftarLaporanKerusakan, 'tinggi');
    const tiket = cariLaporanById(daftarLaporanKerusakan, 101);
    console.info('Ringkasan Statistik SIPERKA:', statistik);
    console.info('Laporan Urgensi Tinggi:', laporanDarurat.length);
    console.info('Contoh Ringkasan Tiket:', formatRingkasanLaporan(tiket));
} catch (error) {
    console.error('Kesalahan pengolahan data laporan:', error.message);
}

const formLapor = document.querySelector('#lapor-form');
const statusForm = document.querySelector('#form-status');
const previewData = document.querySelector('#preview-data');
const previewList = document.querySelector('#preview-list');

const kategoriValid = ['kelistrikan', 'elektronik', 'furnitur', 'sanitasi', 'jaringan'];
const urgensiValid = ['rendah', 'sedang', 'tinggi'];

const labelKolom = {
    nama_pelapor: 'Nama Pelapor',
    identitas_nomor: 'NPM / NIP',
    email_pelapor: 'Email Sivitas UBT',
    kategori_fasilitas: 'Kategori Fasilitas',
    tingkat_urgensi: 'Tingkat Urgensi',
    jumlah_fasilitas: 'Jumlah Unit Rusak',
    lokasi_gedung: 'Lokasi Fasilitas',
    tanggal_ditemukan: 'Tanggal Ditemukan',
    deskripsi_laporan: 'Uraian Masalah'
};

function validateForm(data) {
    const errors = {};

    const nama = String(data.get('nama_pelapor') || '').trim();
    const identitas = String(data.get('identitas_nomor') || '').trim();
    const email = String(data.get('email_pelapor') || '').trim();
    const kategori = String(data.get('kategori_fasilitas') || '').trim();
    const urgensi = String(data.get('tingkat_urgensi') || '').trim();
    const jumlahRaw = String(data.get('jumlah_fasilitas') || '').trim();
    const jumlah = Number(jumlahRaw);
    const lokasi = String(data.get('lokasi_gedung') || '').trim();
    const tanggal = String(data.get('tanggal_ditemukan') || '').trim();
    const deskripsi = String(data.get('deskripsi_laporan') || '').trim();

    if (!nama) {
        errors.nama_pelapor = 'Nama pelapor wajib diisi.';
    } else if (nama.length < 3) {
        errors.nama_pelapor = 'Nama pelapor minimal 3 karakter.';
    } else if (nama.length > 100) {
        errors.nama_pelapor = 'Nama pelapor maksimal 100 karakter.';
    }

    if (!identitas) {
        errors.identitas_nomor = 'NPM atau NIP wajib diisi.';
    }

    if (!email) {
        errors.email_pelapor = 'Email sivitas wajib diisi.';
    } else if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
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
    } else if (!Number.isInteger(jumlah) || jumlah < 1) {
        errors.jumlah_fasilitas = 'Jumlah harus berupa bilangan bulat minimal 1.';
    }

    if (!lokasi) {
        errors.lokasi_gedung = 'Lokasi gedung dan ruangan wajib diisi.';
    }

    if (!tanggal) {
        errors.tanggal_ditemukan = 'Tanggal ditemukan wajib diisi.';
    } else {
        const tglInput = new Date(`${tanggal}T00:00:00`);
        const tglHariIni = new Date();
        tglHariIni.setHours(23, 59, 59, 999);
        if (tglInput > tglHariIni) {
            errors.tanggal_ditemukan = 'Tanggal pelaporan tidak boleh melebihi hari ini.';
        }
    }

    if (!deskripsi) {
        errors.deskripsi_laporan = 'Uraian masalah wajib diisi.';
    } else if (deskripsi.length < 10) {
        errors.deskripsi_laporan = 'Uraian masalah minimal 10 karakter agar jelas bagi teknisi.';
    }

    return errors;
}

function bersihkanStatusForm() {
    if (!formLapor) return;
    document.querySelectorAll('.error-message').forEach(el => {
        el.textContent = '';
    });
    formLapor.querySelectorAll('[aria-invalid="true"]').forEach(el => {
        el.removeAttribute('aria-invalid');
    });
    if (statusForm) {
        statusForm.className = 'form-status';
        statusForm.textContent = '';
    }
    if (previewData) {
        previewData.hidden = true;
    }
    if (previewList) {
        previewList.replaceChildren();
    }
}

if (formLapor) {
    formLapor.addEventListener('submit', event => {
        event.preventDefault();

        const data = new FormData(formLapor);
        const errors = validateForm(data);

        bersihkanStatusForm();

        if (Object.keys(errors).length > 0) {
            for (const [field, message] of Object.entries(errors)) {
                const errorSpan = document.querySelector(`#error-${field}`);
                if (errorSpan) errorSpan.textContent = message;

                const inputEl = formLapor.elements[field];
                if (inputEl) inputEl.setAttribute('aria-invalid', 'true');
            }

            const firstErrorField = Object.keys(errors)[0];
            formLapor.elements[firstErrorField]?.focus();

            statusForm.className = 'form-status is-error';
            statusForm.textContent = 'Laporan belum dapat dikirim. Periksa kembali kolom yang ditandai merah.';
            return;
        }

        statusForm.className = 'form-status is-success';
        statusForm.textContent = 'Data laporan valid. Berikut pratinjau data sebelum dikirim ke server.';

        for (const [key, value] of data.entries()) {
            if (key === 'bukti_kerusakan' || String(value).trim() === '') continue;

            const li = document.createElement('li');
            const strong = document.createElement('strong');
            strong.textContent = `${labelKolom[key] ?? key}: `;
            li.append(strong, document.createTextNode(String(value)));
            previewList.append(li);
        }

        previewData.hidden = false;
    });

    formLapor.addEventListener('reset', () => {
        bersihkanStatusForm();
    });
}

const output = document.querySelector('#api-output');
const message = document.querySelector('#api-message');
const btnRetry = document.querySelector('#btn-retry');
const searchInput = document.querySelector('#api-search');

let allUsers = [];

function renderUsers(users) {
    output.replaceChildren();

    users.forEach(user => {
        const li = document.createElement('li');
        li.className = 'user-card';

        const nameEl = document.createElement('h3');
        nameEl.textContent = user.name;

        const emailEl = document.createElement('p');
        emailEl.textContent = user.email;

        li.append(nameEl, emailEl);
        output.append(li);
    });
}

async function fetchUsersData() {
    try {
        const localResponse = await fetch('data/users.json');
        if (localResponse.ok) {
            return await localResponse.json();
        }
    } catch {
        // Lanjut ke endpoint publik apabila file lokal tidak dapat diakses
    }

    const remoteResponse = await fetch('https://jsonplaceholder.typicode.com/users');
    if (!remoteResponse.ok) {
        throw new Error(`HTTP ${remoteResponse.status}`);
    }
    return await remoteResponse.json();
}

async function loadUsers() {
    btnRetry.hidden = true;
    searchInput.disabled = true;
    searchInput.value = '';
    message.className = 'api-status';
    message.textContent = 'Memuat data pengguna...';
    output.replaceChildren();

    try {
        allUsers = await fetchUsersData();
        renderUsers(allUsers.slice(0, 5));

        searchInput.disabled = false;
        message.className = 'api-status is-success';
        message.textContent = `Berhasil memuat ${allUsers.length} data pengguna. Menampilkan 5 data teratas.`;
    } catch (error) {
        console.error('Fetch error:', error);
        message.className = 'api-status is-error';
        message.textContent = 'Gagal memuat data pengguna. Periksa koneksi server lokal atau coba muat ulang.';
        btnRetry.hidden = false;
    }
}

if (searchInput && output && message && btnRetry) {
    searchInput.addEventListener('input', () => {
        const keyword = searchInput.value.toLowerCase().trim();

        if (keyword === '') {
            renderUsers(allUsers.slice(0, 5));
            message.textContent = `Berhasil memuat ${allUsers.length} data pengguna. Menampilkan 5 data teratas.`;
            message.className = 'api-status is-success';
            return;
        }

        const filtered = allUsers.filter(user =>
            user.name.toLowerCase().includes(keyword) ||
            user.email.toLowerCase().includes(keyword)
        );

        renderUsers(filtered);
        message.textContent = filtered.length > 0
            ? `Ditemukan ${filtered.length} pengguna untuk kata kunci "${searchInput.value}".`
            : `Tidak ada pengguna yang cocok dengan kata kunci "${searchInput.value}".`;
        message.className = 'api-status';
    });

    btnRetry.addEventListener('click', loadUsers);
    loadUsers();
}