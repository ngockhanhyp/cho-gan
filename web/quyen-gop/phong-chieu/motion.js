(() => {
  const root = document.documentElement;
  const header = document.querySelector('.header');
  const toggle = document.querySelector('.motion');
  const preference = matchMedia('(prefers-reduced-motion: reduce)');
  const wide = matchMedia('(min-width: 761px)');
  const finePointer = matchMedia('(pointer: fine)');
  const storageKey = 'passy.donation.reduce-motion';
  const scenes = [...document.querySelectorAll('[data-scene]')].map(element => ({
    element,
    stage: element.querySelector('.stage'),
    copy: element.querySelector('.scene-copy'),
    tiles: [...element.querySelectorAll('.tile')].map((image, index) => ({
      image,
      x: Number(image.dataset.x),
      y: Number(image.dataset.y),
      turn: Number(image.dataset.turn),
      depth: Number(image.dataset.depth),
      index,
    })),
  }));
  const links = [...header.querySelectorAll('nav a')];
  const destinations = links.map(link => document.querySelector(link.hash));
  const clamp = value => Math.min(1, Math.max(0, value));
  const ease = value => value * value * (3 - 2 * value);
  let request = 0;
  let enabled = false;
  let override = null;
  let targetX = 0;
  let targetY = 0;
  let cursorX = 0;
  let cursorY = 0;
  let currentLink = null;
  let headerHeight = header.offsetHeight;

  try {
    const stored = localStorage.getItem(storageKey);
    if (stored !== null) override = stored === 'true';
  } catch (_) { /* Continue with system preference. */ }

  if (location.pathname.startsWith('/test/')) document.querySelector('.preview').hidden = false;

  function setNumber(element, key, value, unit = '') {
    element.style.setProperty(key, `${value.toFixed(3)}${unit}`);
  }

  function schedule() {
    if (!request) request = requestAnimationFrame(paint);
  }

  function paint() {
    request = 0;
    const maxScroll = Math.max(1, root.scrollHeight - innerHeight);
    setNumber(root, '--progress', clamp(scrollY / maxScroll));
    const navigationLine = headerHeight + innerHeight * .22;
    let active = null;
    destinations.forEach((section, index) => {
      if (section.getBoundingClientRect().top <= navigationLine) active = links[index];
    });
    if (active !== currentLink) {
      currentLink?.removeAttribute('aria-current');
      active?.setAttribute('aria-current', 'location');
      currentLink = active;
    }
    if (!enabled) return;

    cursorX += (targetX - cursorX) * .17;
    cursorY += (targetY - cursorY) * .17;
    const scale = wide.matches ? 1 : .35;
    for (const [index, scene] of scenes.entries()) {
      const bounds = scene.element.getBoundingClientRect();
      if (bounds.top > innerHeight + 30 || bounds.bottom < -30) continue;
      const travel = Math.max(1, scene.element.offsetHeight - scene.stage.offsetHeight);
      const leave = ease(clamp((headerHeight - bounds.top) / travel));
      const visible = index === 0 ? 1 : ease(clamp((innerHeight - bounds.top) / (innerHeight - headerHeight)));
      const fade = ease(clamp((leave - .54) / .46));
      setNumber(scene.copy, '--copy-y', (22 * (1 - visible) - fade * 40) * scale, 'px');
      setNumber(scene.copy, '--copy-opacity', wide.matches ? Math.max(.18, visible * (1 - fade * .82)) : 1);
      for (const tile of scene.tiles) {
        const enter = ease(clamp((visible - tile.index * .045) / .82));
        const exit = ease(clamp((leave - tile.index * .055) / .68));
        const travelWeight = exit - (1 - enter) * .42;
        const depth = (1 - exit) * tile.depth;
        setNumber(tile.image, '--x', (travelWeight * tile.x + depth * cursorX) * scale, 'px');
        setNumber(tile.image, '--y', (travelWeight * tile.y + depth * cursorY) * scale, 'px');
        setNumber(tile.image, '--tilt', exit * tile.turn, 'deg');
        setNumber(tile.image, '--scale', 0.84 + enter * .16 + exit * .15);
        setNumber(tile.image, '--alpha', enter * (1 - exit * (wide.matches ? 1 : .52)));
      }
    }
    if (Math.abs(targetX - cursorX) + Math.abs(targetY - cursorY) > .12) schedule();
  }

  function resize() {
    headerHeight = header.offsetHeight;
    setNumber(root, '--header', headerHeight, 'px');
    schedule();
  }

  function configure() {
    enabled = !(override ?? preference.matches);
    root.classList.toggle('animated', enabled);
    toggle.setAttribute('aria-pressed', String(!enabled));
    toggle.textContent = enabled ? 'Giảm chuyển động' : 'Bật chuyển động';
    if (!enabled) {
      for (const scene of scenes) {
        scene.copy.removeAttribute('style');
        for (const tile of scene.tiles) tile.image.removeAttribute('style');
      }
      targetX = cursorX = 0;
      targetY = cursorY = 0;
    }
    resize();
  }

  toggle.hidden = false;
  toggle.addEventListener('click', () => {
    override = enabled;
    try { localStorage.setItem(storageKey, String(override)); } catch (_) { /* Preference stays available on this page. */ }
    configure();
  });
  addEventListener('scroll', schedule, {passive: true});
  addEventListener('resize', resize);
  preference.addEventListener('change', configure);
  addEventListener('pointermove', event => {
    if (!enabled || !finePointer.matches || event.pointerType === 'touch') return;
    targetX = (event.clientX / innerWidth - .5) * 34;
    targetY = (event.clientY / innerHeight - .5) * 25;
    schedule();
  }, {passive: true});
  document.documentElement.addEventListener('mouseleave', () => {
    targetX = targetY = 0;
    schedule();
  });
  configure();
})();
