const registration = document.querySelector('#dang-ky');
const disclosure = document.querySelector('details#chinh-sach');

for (const link of document.querySelectorAll('a[href="#dang-ky"]')) {
  link.addEventListener('click', () => {
    // Run after the anchor scroll and keep the user's current form step.
    requestAnimationFrame(() => {
      const step = registration.querySelector('[data-step]:not([hidden])');
      const field = step?.querySelector('[name="item-name"]:not(:disabled)');
      (field ?? step?.querySelector('h3'))?.focus({preventScroll: true});
    });
  });
}

if (disclosure) {
  function revealPolicy() {
    if (location.hash === '#chinh-sach') disclosure.open = true;
  }

  for (const link of document.querySelectorAll('a[href="#chinh-sach"]')) {
    link.addEventListener('click', () => { disclosure.open = true; });
  }
  window.addEventListener('hashchange', revealPolicy);
  revealPolicy();
}
