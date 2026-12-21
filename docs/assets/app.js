(function () {
  // ── Theme toggle ───────────────────────────────────────
  const STORAGE_KEY = 'nc-docs-theme';
  const root = document.documentElement;

  function applyTheme(theme) {
    root.setAttribute('data-theme', theme);
    const btn = document.getElementById('theme-toggle');
    if (btn) {
      btn.textContent = theme === 'dark' ? '☀️' : '🌙';
      btn.setAttribute('aria-label', theme === 'dark' ? 'Switch to light theme' : 'Switch to dark theme');
      btn.setAttribute('title', theme === 'dark' ? 'Light theme' : 'Dark theme');
    }
  }

  const saved = localStorage.getItem(STORAGE_KEY);
  const prefersDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
  applyTheme(saved || (prefersDark ? 'dark' : 'light'));

  document.addEventListener('DOMContentLoaded', () => {
    const themeBtn = document.getElementById('theme-toggle');
    if (themeBtn) {
      applyTheme(root.getAttribute('data-theme') || 'light');
      themeBtn.addEventListener('click', () => {
        const next = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
        localStorage.setItem(STORAGE_KEY, next);
        applyTheme(next);
      });
    }

    // ── Mobile sidebar drawer ────────────────────────────
    const menuBtn = document.getElementById('menu-toggle');
    const sidebar = document.getElementById('sidebar');
    const backdrop = document.getElementById('backdrop');

    function closeDrawer() {
      sidebar && sidebar.classList.remove('open');
      backdrop && backdrop.classList.remove('open');
    }

    if (menuBtn && sidebar && backdrop) {
      menuBtn.addEventListener('click', () => {
        const isOpen = sidebar.classList.toggle('open');
        backdrop.classList.toggle('open', isOpen);
      });
      backdrop.addEventListener('click', closeDrawer);
      sidebar.querySelectorAll('a').forEach((link) => {
        link.addEventListener('click', closeDrawer);
      });
    }

    // ── Copy buttons for code blocks ─────────────────────
    const isFa = root.getAttribute('lang') === 'fa';
    document.querySelectorAll('pre').forEach((pre) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'copy-btn';
      btn.textContent = isFa ? 'کپی' : 'Copy';
      btn.addEventListener('click', async () => {
        const code = pre.querySelector('code');
        const text = code ? code.innerText : pre.innerText;
        try {
          await navigator.clipboard.writeText(text);
          btn.textContent = isFa ? 'کپی شد!' : 'Copied!';
          setTimeout(() => { btn.textContent = isFa ? 'کپی' : 'Copy'; }, 1600);
        } catch (_) {
          btn.textContent = isFa ? 'خطا' : 'Error';
          setTimeout(() => { btn.textContent = isFa ? 'کپی' : 'Copy'; }, 1600);
        }
      });
      pre.appendChild(btn);
    });

    // ── Instant sidebar search ───────────────────────────
    const input = document.getElementById('doc-search');
    const resultsBox = document.getElementById('search-results');
    const index = window.DOC_SEARCH_INDEX || [];

    if (input && resultsBox && index.length) {
      input.addEventListener('input', () => {
        const q = input.value.trim().toLowerCase();
        if (!q) {
          resultsBox.classList.remove('open');
          resultsBox.innerHTML = '';
          return;
        }
        const matches = index.filter((item) => {
          const hay = (item.title + ' ' + item.desc + ' ' + (item.tags || '')).toLowerCase();
          return q.split(/\s+/).every((part) => hay.includes(part));
        }).slice(0, 8);

        if (!matches.length) {
          resultsBox.innerHTML = `<div class="search-empty">${isFa ? 'نتیجه‌ای پیدا نشد.' : 'No matching docs found.'}</div>`;
        } else {
          resultsBox.innerHTML = matches.map((m) => `
            <a class="search-result-item" href="${m.href}">
              <span class="search-result-title">${m.title}</span>
              <span class="search-result-desc">${m.desc}</span>
            </a>
          `).join('');
        }
        resultsBox.classList.add('open');
      });

      document.addEventListener('click', (e) => {
        if (!input.contains(e.target) && !resultsBox.contains(e.target)) {
          resultsBox.classList.remove('open');
        }
      });
    }
  });
})();
