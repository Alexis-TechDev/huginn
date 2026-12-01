(() => {
  const storageKey = 'dfs-theme';
  const preference = window.matchMedia('(prefers-color-scheme: dark)');
  let choice;
  try { choice = localStorage.getItem(storageKey); } catch { /* Follow the browser theme if storage is unavailable. */ }
  const buttons = () => document.querySelectorAll('[data-theme-toggle]');
  function applyTheme() {
    const dark = choice === 'dark' || (choice !== 'light' && preference.matches);
    document.documentElement.dataset.theme = dark ? 'dark' : 'light';
    buttons().forEach(button => {
      button.setAttribute('aria-pressed', String(dark));
      button.title = dark ? 'Switch to light mode' : 'Switch to dark mode';
    });
  }
  applyTheme();
  document.addEventListener('DOMContentLoaded', () => {
    applyTheme();
    buttons().forEach(button => {
      button.hidden = false;
      button.addEventListener('click', () => {
        choice = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
        applyTheme();
        try { localStorage.setItem(storageKey, choice); } catch { /* The current page still uses the selected theme. */ }
      });
    });
  });
  preference.addEventListener('change', applyTheme);
  window.addEventListener('storage', event => {
    if (event.key === storageKey) {
      choice = event.newValue;
      applyTheme();
    }
  });
})();
