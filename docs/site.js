const themeButton = document.querySelector('.theme-toggle');
const systemTheme = window.matchMedia('(prefers-color-scheme: dark)');
function updateThemeLabel() {
  const current = document.documentElement.dataset.theme || (systemTheme.matches ? 'dark' : 'light');
  themeButton.textContent = current === 'dark' ? 'Light' : 'Dark';
  themeButton.setAttribute('aria-label', `Switch to ${current === 'dark' ? 'light' : 'dark'} theme`);
}
themeButton.hidden = false;
themeButton.addEventListener('click', () => {
  const current = document.documentElement.dataset.theme || (systemTheme.matches ? 'dark' : 'light');
  document.documentElement.dataset.theme = current === 'dark' ? 'light' : 'dark';
  updateThemeLabel();
});
systemTheme.addEventListener('change', updateThemeLabel);
updateThemeLabel();
