export function initThemeToggle(buttonSelector = '#theme-button') {
    const savedTheme = localStorage.getItem('siperka_theme') ?? 'light';
    document.documentElement.dataset.theme = savedTheme;

    const themeButton = document.querySelector(buttonSelector);
    if (!themeButton) return;

    const updateButtonState = (theme) => {
        const isDark = theme === 'dark';
        themeButton.setAttribute('aria-pressed', String(isDark));
        themeButton.textContent = isDark ? 'Mode Terang' : 'Mode Gelap';
    };

    updateButtonState(savedTheme);

    themeButton.addEventListener('click', () => {
        const currentTheme = document.documentElement.dataset.theme;
        const nextTheme = currentTheme === 'dark' ? 'light' : 'dark';
        document.documentElement.dataset.theme = nextTheme;
        localStorage.setItem('siperka_theme', nextTheme);
        updateButtonState(nextTheme);
    });
}

export function ringkasInventaris(data) {
    if (!Array.isArray(data)) {
        throw new TypeError('Data harus berupa array');
    }

    return {
        jenisAlat: data.length,
        totalUnit: data.reduce((sum, item) => sum + item.jumlah, 0),
        perluCek: data.filter(item => item.kondisi !== 'Baik').length
    };
}

export function cariAlatById(data, id) {
    if (!Array.isArray(data)) {
        throw new TypeError('Data harus berupa array');
    }

    return data.find(item => item.id === id);
}

export function formatRingkasanAlat({ nama, jumlah, kondisi, lokasi }) {
    return `${nama} | Lokasi: ${lokasi} | Jumlah: ${jumlah} unit | Status: ${kondisi}`;
}