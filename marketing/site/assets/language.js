// Keep only fragments that identify a section in the localized document.
const alternate = document.querySelector('header .langs a[hreflang]');
if (alternate) {
  const updateLanguageLink = () => {
    const id = location.hash.slice(1);
    const node = id && document.getElementById(id);
    alternate.hash = node && node.matches('main section') ? id : '';
  };
  updateLanguageLink();
  window.addEventListener('hashchange', updateLanguageLink);
  window.addEventListener('pageshow', updateLanguageLink);
}
