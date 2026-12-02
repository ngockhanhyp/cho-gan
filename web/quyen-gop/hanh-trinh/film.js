(() => {
  const root = document.documentElement;
  const journey = document.querySelector('.journey');
  const hero = document.querySelector('.hero');
  const chapters = [...document.querySelectorAll('[data-chapter]')];
  const frames = [...document.querySelectorAll('[data-frame]')];
  const links = [...document.querySelectorAll('.chapter-nav a')];
  const counter = document.querySelector('#frame-number');
  const motion = document.querySelector('#motion');
  const gallery = document.querySelector('.gallery');
  const controls = document.querySelector('.gallery-controls');
  const previous = controls.querySelector('[data-gallery="-1"]');
  const next = controls.querySelector('[data-gallery="1"]');
  const preference = matchMedia('(prefers-reduced-motion: reduce)');
  const key = 'passy.donation.reduce-motion';
  let override = null;
  let frame = 0;
  let active = -1;
  let enabled = false;

  try {
    const value = localStorage.getItem(key);
    if (value !== null) override = value === 'true';
  } catch (_) { /* Browser storage is optional. */ }

  if (location.pathname.startsWith('/test/')) document.querySelector('.preview').hidden = false;

  function paint() {
    frame = 0;
    if (!enabled) return;
    const limit = document.documentElement.scrollHeight - innerHeight;
    root.style.setProperty('--progress', limit > 0 ? Math.min(1, Math.max(0, scrollY / limit)) : 0);
    hero.style.setProperty('--drift', `${Math.max(0, Math.min(scrollY * .15, 74))}px`);
    const line = innerHeight * .72;
    let current = 0;
    chapters.forEach((chapter, index) => {
      if (chapter.getBoundingClientRect().top <= line) current = index;
    });
    if (current === active) return;
    active = current;
    journey.dataset.active = String(active);
    frames.forEach((image, i) => image.classList.toggle('is-current', i === active));
    links.forEach((link, i) => i === active
      ? link.setAttribute('aria-current', 'location')
      : link.removeAttribute('aria-current'));
    counter.textContent = `0${active + 1} / 0${chapters.length}`;
  }

  function schedule() {
    if (enabled && !frame) frame = requestAnimationFrame(paint);
  }

  function configure() {
    enabled = !(override ?? preference.matches);
    root.classList.toggle('film', enabled);
    motion.setAttribute('aria-pressed', String(!enabled));
    motion.textContent = enabled ? 'Giảm chuyển động' : 'Bật chuyển động';
    if (enabled) paint();
    else {
      links.forEach(link => link.removeAttribute('aria-current'));
      active = -1;
      hero.style.removeProperty('--drift');
    }
  }

  function galleryState() {
    previous.disabled = gallery.scrollLeft < 2;
    next.disabled = gallery.scrollLeft + gallery.clientWidth >= gallery.scrollWidth - 2;
  }

  controls.hidden = false;
  motion.hidden = false;
  motion.addEventListener('click', () => {
    override = enabled;
    try { localStorage.setItem(key, String(override)); } catch (_) { /* Keep preference in memory. */ }
    configure();
  });
  controls.addEventListener('click', event => {
    const button = event.target.closest('[data-gallery]');
    if (!button) return;
    const first = gallery.querySelector('figure');
    const gap = parseFloat(getComputedStyle(gallery).columnGap) || 0;
    gallery.scrollBy({
      left: (first.offsetWidth + gap) * Number(button.dataset.gallery),
      behavior: enabled ? 'smooth' : 'auto',
    });
  });
  gallery.addEventListener('scroll', galleryState, { passive: true });
  addEventListener('resize', () => {
    galleryState();
    schedule();
  });
  addEventListener('scroll', schedule, { passive: true });
  preference.addEventListener('change', configure);
  configure();
  galleryState();
})();
