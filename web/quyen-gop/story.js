(() => {
  const root = document.documentElement;
  const journey = document.querySelector('.journey-grid');
  const chapters = [...document.querySelectorAll('[data-chapter]')];
  const scenes = [...document.querySelectorAll('[data-scene]')];
  const chapterLinks = [...document.querySelectorAll('.chapter-nav a')];
  const counter = document.querySelector('.scene-counter');
  const indicators = [...document.querySelectorAll('.scene-progress span')];
  const reveals = [...document.querySelectorAll('.reveal')];
  const toggle = document.querySelector('.motion-toggle');
  const preference = matchMedia('(prefers-reduced-motion: reduce)');
  const storageKey = 'passy.donation.reduce-motion';
  let override = null;
  let frame = 0;
  let current = -1;
  let animationEnabled = false;

  if (location.pathname.startsWith('/test/')) {
    document.querySelector('.demo-link').hidden = false;
  }
  if (!('IntersectionObserver' in window)) return;

  try {
    const stored = localStorage.getItem(storageKey);
    if (stored !== null) override = stored === 'true';
  } catch (_) { /* Motion remains controllable for this page. */ }

  const observer = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      entry.target.classList.add('is-visible');
      observer.unobserve(entry.target);
    }
  }, { threshold: .12 });

  function setScene(index) {
    if (index === current) return;
    current = index;
    scenes.forEach((image, i) => image.classList.toggle('active', i === index));
    indicators.forEach((marker, i) => marker.classList.toggle('active', i === index));
    chapters.forEach((chapter, i) => chapter.classList.toggle('active', i === index));
    chapterLinks.forEach((link, i) => {
      if (i === index) link.setAttribute('aria-current', 'location');
      else link.removeAttribute('aria-current');
    });
    counter.textContent = `0${index + 1} / 0${chapters.length}`;
    journey.dataset.activeScene = String(index);
  }

  function paint() {
    frame = 0;
    if (!animationEnabled) return;
    const readingLine = innerHeight * .69;
    let index = 0;
    for (let i = 1; i < chapters.length; i++) {
      if (chapters[i].getBoundingClientRect().top <= readingLine) index = i;
    }
    setScene(index);
    const distance = document.documentElement.scrollHeight - innerHeight;
    root.style.setProperty('--reading-progress', String(distance > 0 ? Math.min(1, Math.max(0, scrollY / distance)) : 0));
    root.style.setProperty('--hero-scale', String(1 + Math.min(scrollY / 9000, .065)));
  }

  function schedule() {
    if (!frame && animationEnabled) frame = requestAnimationFrame(paint);
  }

  function configure() {
    const reduced = override ?? preference.matches;
    animationEnabled = !reduced;
    root.classList.toggle('motion-off', reduced);
    root.classList.toggle('motion', animationEnabled);
    toggle.setAttribute('aria-pressed', String(reduced));
    toggle.textContent = reduced ? 'Bật chuyển động' : 'Giảm chuyển động';
    observer.disconnect();
    if (animationEnabled) {
      for (const section of reveals) observer.observe(section);
      paint();
    } else {
      root.style.removeProperty('--hero-scale');
      chapterLinks.forEach(link => link.removeAttribute('aria-current'));
      current = -1;
    }
  }

  setScene(0);
  toggle.hidden = false;
  toggle.addEventListener('click', () => {
    override = animationEnabled;
    try {
      localStorage.setItem(storageKey, String(override));
    } catch (_) { /* Keep the in-memory preference. */ }
    configure();
  });
  preference.addEventListener('change', configure);
  addEventListener('scroll', schedule, { passive: true });
  addEventListener('resize', schedule);
  configure();
})();
