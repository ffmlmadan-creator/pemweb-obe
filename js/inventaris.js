import {
    initThemeToggle,
    ringkasInventaris,
    cariAlatById,
    formatRingkasanAlat
} from './utils.js';

initThemeToggle();

const inventaris = [
    { id: 1, nama: 'AC Split Daikin 2 PK', kategori: 'Elektronik', jumlah: 6, kondisi: 'Baik', lokasi: 'Gedung Kuliah Bersama' },
    { id: 2, nama: 'Proyektor LCD Epson', kategori: 'Elektronik', jumlah: 4, kondisi: 'Perlu Cek', lokasi: 'Gedung SBSN' },
    { id: 3, nama: 'PC Desktop Lab Komputer', kategori: 'Komputer', jumlah: 25, kondisi: 'Baik', lokasi: 'Gedung Fakultas Teknik' },
    { id: 4, nama: 'Router Wi-Fi MikroTik', kategori: 'Jaringan', jumlah: 5, kondisi: 'Baik', lokasi: 'Gedung UPT TIK' },
    { id: 5, nama: 'Kursi Kuliah Lipat', kategori: 'Furnitur', jumlah: 40, kondisi: 'Perlu Cek', lokasi: 'Gedung Kuliah Bersama' },
    { id: 6, nama: 'Lampu LED Koridor 18W', kategori: 'Kelistrikan', jumlah: 12, kondisi: 'Perlu Cek', lokasi: 'Gedung Rektorat' },
    { id: 7, nama: 'Switch Hub Cisco 24 Port', kategori: 'Jaringan', jumlah: 3, kondisi: 'Baik', lokasi: 'Gedung SBSN' },
    { id: 8, nama: 'Papan Tulis Whiteboard', kategori: 'Furnitur', jumlah: 8, kondisi: 'Baik', lokasi: 'Gedung Fakultas Teknik' },
    { id: 9, nama: 'Stopkontak Kabel Roll', kategori: 'Kelistrikan', jumlah: 15, kondisi: 'Baik', lokasi: 'Gedung Fakultas Teknik' },
    { id: 10, nama: 'Dispenser Air Galon', kategori: 'Sanitasi', jumlah: 2, kondisi: 'Perlu Cek', lokasi: 'Gedung Rektorat' }
];

const daftarAlatContainer = document.querySelector('#daftar-alat');
const tombolFilter = document.querySelectorAll('[data-filter]');
const inputCari = document.querySelector('#input-cari');
const selectLimit = document.querySelector('#pilih-limit');
const katalogStatus = document.querySelector('#katalog-status');

const statJenis = document.querySelector('#stat-jenis');
const statTotal = document.querySelector('#stat-total');
const statCek = document.querySelector('#stat-cek');

const dialogDetail = document.querySelector('#dialog-detail');
const isiDialogDetail = document.querySelector('#isi-dialog-detail');
const ringkasanDialogDetail = document.querySelector('#ringkasan-dialog-detail');
const tombolTutupDialog = document.querySelector('#tutup-dialog');

let kondisiTerpilih = 'Semua';

function renderRingkasan() {
    const ringkasan = ringkasInventaris(inventaris);
    if (statJenis) statJenis.textContent = `${ringkasan.jenisAlat} Jenis`;
    if (statTotal) statTotal.textContent = `${ringkasan.totalUnit} Unit`;
    if (statCek) statCek.textContent = `${ringkasan.perluCek} Jenis`;
}

function renderItems(items, totalTersaring) {
    daftarAlatContainer.replaceChildren();

    if (items.length === 0) {
        const trKosong = document.createElement('tr');
        const tdKosong = document.createElement('td');
        tdKosong.colSpan = 7;
        tdKosong.className = 'td-empty';
        tdKosong.textContent = 'Tidak ada fasilitas atau alat yang cocok dengan kriteria pencarian.';
        trKosong.append(tdKosong);
        daftarAlatContainer.append(trKosong);

        if (katalogStatus) {
            katalogStatus.textContent = 'Menampilkan 0 hasil pencarian.';
        }
        return;
    }

    items.forEach((item, index) => {
        const tr = document.createElement('tr');

        const tdNo = document.createElement('td');
        tdNo.textContent = String(index + 1);

        const tdNama = document.createElement('td');
        tdNama.className = 'td-nama';
        tdNama.textContent = item.nama;

        const tdKategori = document.createElement('td');
        tdKategori.textContent = item.kategori;

        const tdLokasi = document.createElement('td');
        tdLokasi.textContent = item.lokasi;

        const tdKondisi = document.createElement('td');
        const spanBadge = document.createElement('span');
        spanBadge.className = item.kondisi === 'Baik' ? 'badge badge-baik' : 'badge badge-cek';
        spanBadge.textContent = item.kondisi;
        tdKondisi.append(spanBadge);

        const tdJumlah = document.createElement('td');
        tdJumlah.textContent = `${item.jumlah} Unit`;

        const tdAksi = document.createElement('td');
        tdAksi.className = 'td-aksi';
        const btnDetail = document.createElement('button');
        btnDetail.type = 'button';
        btnDetail.className = 'btn btn-primary btn-compact';
        btnDetail.dataset.action = 'detail';
        btnDetail.dataset.id = String(item.id);
        btnDetail.textContent = 'Detail';
        tdAksi.append(btnDetail);

        tr.append(tdNo, tdNama, tdKategori, tdLokasi, tdKondisi, tdJumlah, tdAksi);
        daftarAlatContainer.append(tr);
    });

    if (katalogStatus) {
        katalogStatus.textContent = `Menampilkan ${items.length} dari ${totalTersaring} data fasilitas.`;
    }
}

function perbaruiTampilan() {
    const keyword = inputCari.value.toLowerCase().trim();
    const limit = Number(selectLimit.value);

    let hasil = inventaris;

    if (kondisiTerpilih !== 'Semua') {
        hasil = hasil.filter(item => item.kondisi === kondisiTerpilih);
    }

    if (keyword !== '') {
        hasil = hasil.filter(item =>
            item.nama.toLowerCase().includes(keyword) ||
            item.lokasi.toLowerCase().includes(keyword) ||
            item.kategori.toLowerCase().includes(keyword)
        );
    }

    renderItems(hasil.slice(0, limit), hasil.length);
}

function bukaDialogDetail(dataAlat) {
    if (!dialogDetail || !isiDialogDetail) return;

    isiDialogDetail.replaceChildren();
    const barisData = [
        ['ID Inventaris', `#INV-${String(dataAlat.id).padStart(3, '0')}`],
        ['Nama Alat', dataAlat.nama],
        ['Kategori', dataAlat.kategori],
        ['Lokasi', dataAlat.lokasi],
        ['Kondisi', dataAlat.kondisi],
        ['Jumlah Unit', `${dataAlat.jumlah} Unit`]
    ];

    barisData.forEach(([label, nilai]) => {
        const dt = document.createElement('dt');
        dt.textContent = label;
        const dd = document.createElement('dd');
        dd.textContent = nilai;
        isiDialogDetail.append(dt, dd);
    });

    if (ringkasanDialogDetail) {
        ringkasanDialogDetail.textContent = formatRingkasanAlat(dataAlat);
    }

    if (typeof dialogDetail.showModal === 'function') {
        dialogDetail.showModal();
    } else {
        dialogDetail.setAttribute('open', '');
    }
}

tombolFilter.forEach(button => {
    button.addEventListener('click', () => {
        kondisiTerpilih = button.dataset.filter;
        tombolFilter.forEach(btn => {
            const aktif = btn === button;
            btn.classList.toggle('is-active', aktif);
            btn.setAttribute('aria-pressed', String(aktif));
        });
        perbaruiTampilan();
    });
});

inputCari.addEventListener('input', perbaruiTampilan);

daftarAlatContainer.addEventListener('click', event => {
    const tombol = event.target.closest('button[data-action="detail"]');
    if (!tombol) return;

    const idAlat = Number(tombol.dataset.id);
    const dataAlat = cariAlatById(inventaris, idAlat);

    if (dataAlat) {
        bukaDialogDetail(dataAlat);
    }
});

if (tombolTutupDialog && dialogDetail) {
    tombolTutupDialog.addEventListener('click', () => {
        dialogDetail.close();
    });

    dialogDetail.addEventListener('click', event => {
        if (event.target === dialogDetail) {
            dialogDetail.close();
        }
    });
}

const savedLimit = localStorage.getItem('siperka_item_limit') ?? '5';
selectLimit.value = savedLimit;

selectLimit.addEventListener('change', event => {
    const limitBaru = event.target.value;
    localStorage.setItem('siperka_item_limit', limitBaru);
    perbaruiTampilan();
});

renderRingkasan();
perbaruiTampilan();