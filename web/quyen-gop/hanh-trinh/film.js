(() => {
  const root = document.documentElement;
  const journey = document.querySelector('.journey');
  const hero = document.querySelector('.hero');
  const opening = document.querySelector('.opening');
  const bridge = document.querySelector('.bridge');
  const header = document.querySelector('.header');
  const desktop = matchMedia('(min-width: 801px)');
  const finePointer = matchMedia('(pointer: fine)');
  const clamp = value => Math.max(0, Math.min(value, 1));
  let lookX = 0;
  let lookY = 0;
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
    const headerHeight = header.offsetHeight;
    root.style.setProperty('--header-height', `${headerHeight}px`);
    const openingRect = opening.getBoundingClientRect();
    const span = Math.max(1, opening.offsetHeight - hero.offsetHeight);
    const progress = desktop.matches
      ? clamp((headerHeight - openingRect.top) / span)
      : clamp(-openingRect.top / Math.max(1, hero.offsetHeight));
    const exit = clamp((progress - .46) / .54);
    const mobileFactor = desktop.matches ? 1 : .32;
    hero.style.setProperty('--peel-x', `${progress * 210 * mobileFactor}px`);
    hero.style.setProperty('--peel-y', `${progress * 125 * mobileFactor}px`);
    hero.style.setProperty('--cards-alpha', 1 - clamp(progress * 1.28));
    hero.style.setProperty('--main-scale', 1 + progress * .23 * mobileFactor);
    hero.style.setProperty('--main-mask', `${exit * 14 * mobileFactor}%`);
    hero.style.setProperty('--main-alpha', 1 - exit * .68 * mobileFactor);
    hero.style.setProperty('--copy-alpha', desktop.matches ? 1 - exit * .66 : 1);
    hero.style.setProperty('--copy-rise', `${-exit * 32 * mobileFactor}px`);
    hero.style.setProperty('--look-x', `${lookX * (1 - progress)}px`);
    hero.style.setProperty('--look-y', `${lookY * (1 - progress)}px`);

    const bridgeProgress = clamp((innerHeight - bridge.getBoundingClientRect().top) / (innerHeight * .86));
    bridge.style.setProperty('--bridge-lift', `${(1 - bridgeProgress) * 72 * mobileFactor}px`);
    bridge.style.setProperty('--bridge-text', `${(1 - bridgeProgress) * 27}px`);
    bridge.style.setProperty('--bridge-alpha', Math.max(.25, clamp((bridgeProgress - .1) / .68)));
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
      lookX = 0;
      lookY = 0;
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
  hero.addEventListener('pointermove', event => {
    if (!enabled || !finePointer.matches || event.pointerType === 'touch') return;
    const bounds = hero.getBoundingClientRect();
    lookX = ((event.clientX - bounds.left) / bounds.width - .5) * 26;
    lookY = ((event.clientY - bounds.top) / bounds.height - .5) * 20;
    schedule();
  }, { passive: true });
  hero.addEventListener('pointerleave', () => {
    lookX = 0;
    lookY = 0;
    schedule();
  });
  addEventListener('scroll', schedule, { passive: true });
  preference.addEventListener('change', configure);
  configure();
  galleryState();
})();
