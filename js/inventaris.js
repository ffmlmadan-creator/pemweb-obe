import { initThemeToggle, ringkasInventaris, formatRingkasanAlat } from './utils.js';

initThemeToggle();

let inventaris = []; // Data kini dinamis dari database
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

// D.6 Integrasi Frontend: Load List dari API
async function loadAlat() {
    try {
        if (katalogStatus) katalogStatus.textContent = 'Memuat data dari server...';
        
        const response = await fetch('/pemweb-obe/api/alats.php');
        if (!response.ok) throw new Error(`HTTP Error: ${response.status}`);
        
        const result = await response.json();
        inventaris = result.data || [];
        
        renderRingkasan();
        perbaruiTampilan();
    } catch (error) {
        console.error('Fetch error:', error);
        if (katalogStatus) {
            katalogStatus.className = 'api-status is-error';
            katalogStatus.textContent = 'Gagal memuat data dari database. Pastikan server Laragon berjalan.';
        }
    }
}

// D.6 Integrasi Frontend: Delete dengan Confirmation
async function hapusAlat(id) {
    if (!confirm('Hapus data fasilitas ini secara permanen?')) return;

    try {
        const response = await fetch(`/pemweb-obe/api/alats.php?id=${encodeURIComponent(id)}`, {
            method: 'DELETE',
            headers: { 'Accept': 'application/json' }
        });

        if (response.status === 204) {
            alert('Data berhasil dihapus!');
            await loadAlat(); // Refresh data setelah hapus
            return;
        }

        const payload = await response.json().catch(() => ({}));
        throw new Error(payload.error ?? `HTTP ${response.status}`);
    } catch (error) {
        alert('Gagal menghapus data: ' + error.message);
    }
}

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
        tdKosong.textContent = 'Tidak ada fasilitas atau alat yang ditemukan di database.';
        trKosong.append(tdKosong);
        daftarAlatContainer.append(trKosong);
        if (katalogStatus) katalogStatus.textContent = 'Menampilkan 0 hasil pencarian.';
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

        const btnHapus = document.createElement('button');
        btnHapus.type = 'button';
        btnHapus.className = 'btn btn-secondary btn-compact';
        btnHapus.style.marginLeft = '0.3rem';
        btnHapus.dataset.action = 'hapus';
        btnHapus.dataset.id = String(item.id);
        btnHapus.textContent = 'Hapus';
        
        tdAksi.append(btnDetail, btnHapus);

        tr.append(tdNo, tdNama, tdKategori, tdLokasi, tdKondisi, tdJumlah, tdAksi);
        daftarAlatContainer.append(tr);
    });

    if (katalogStatus) {
        katalogStatus.className = 'api-status is-success';
        katalogStatus.textContent = `Berhasil memuat ${items.length} dari ${totalTersaring} data fasilitas.`;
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
    const btnDetail = event.target.closest('button[data-action="detail"]');
    const btnHapus = event.target.closest('button[data-action="hapus"]');

    if (btnDetail) {
        const idAlat = Number(btnDetail.dataset.id);
        const dataAlat = inventaris.find(item => item.id === idAlat);
        if (dataAlat) bukaDialogDetail(dataAlat);
    }

    if (btnHapus) {
        const idAlat = Number(btnHapus.dataset.id);
        hapusAlat(idAlat);
    }
});

if (tombolTutupDialog && dialogDetail) {
    tombolTutupDialog.addEventListener('click', () => dialogDetail.close());
    dialogDetail.addEventListener('click', event => {
        if (event.target === dialogDetail) dialogDetail.close();
    });
}

const savedLimit = localStorage.getItem('siperka_item_limit') ?? '5';
selectLimit.value = savedLimit;

selectLimit.addEventListener('change', event => {
    localStorage.setItem('siperka_item_limit', event.target.value);
    perbaruiTampilan();
});

// Jalankan fetch data saat halaman pertama dimuat
loadAlat();