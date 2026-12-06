/* Passy — trang Quyên góp. Cuộn mượt (Lenis) + GSAP ScrollTrigger.
   Không có chuyển động nào bắt buộc để đọc nội dung: chế độ tĩnh hiển thị đủ mọi thứ. */
(() => {
  'use strict';
  const root = document.documentElement;
  const body = document.body;
  const $ = (s, c = document) => c.querySelector(s);
  const $$ = (s, c = document) => [...c.querySelectorAll(s)];
  const state = { lenis: null, menuOpen: false };
  const easeOut4 = (t) => 1 - Math.pow(1 - t, 4);

  /* ---------- Chia sẻ ---------- */
  const toast = $('.toast');
  let toastTimer = 0;
  function showToast(msg) {
    toast.textContent = msg;
    toast.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.classList.remove('show'), 2400);
  }
  function initShare() {
    $$('.share').forEach((btn) => btn.addEventListener('click', async () => {
      const data = { title: document.title, text: btn.dataset.text || '', url: location.href.split('#')[0] };
      try {
        if (navigator.share) { await navigator.share(data); return; }
        await navigator.clipboard.writeText(data.url);
        showToast('Đã sao chép liên kết');
      } catch (err) {
        if (err && err.name === 'AbortError') return;
        showToast('Không chia sẻ được. Hãy sao chép liên kết trên thanh địa chỉ.');
      }
    }));
  }

  /* ---------- Cuộn tới mục ---------- */
  function goTo(target) {
    if (state.lenis) state.lenis.scrollTo(target, { duration: 1.8, easing: easeOut4 });
    else target.scrollIntoView({ behavior: 'auto', block: 'start' });
  }

  /* ---------- Menu ---------- */
  function initMenu() {
    const btn = $('.menu-btn');
    const menu = $('#menu');
    function setOpen(open) {
      state.menuOpen = open;
      btn.setAttribute('aria-expanded', String(open));
      btn.setAttribute('aria-label', open ? 'Đóng menu' : 'Mở menu');
      const mt = btn.querySelector('.mb-t'); if (mt) mt.textContent = open ? 'Đóng' : 'Menu';
      menu.classList.toggle('is-open', open);
      menu.setAttribute('aria-hidden', String(!open));
      menu.inert = !open;
      if (state.lenis) (open ? state.lenis.stop() : state.lenis.start());
      else body.style.overflow = open ? 'hidden' : '';
      if (open) menu.querySelector('a').focus({ preventScroll: true });
    }
    btn.addEventListener('click', () => setOpen(!state.menuOpen));
    addEventListener('keydown', (e) => { if (e.key === 'Escape' && state.menuOpen) { setOpen(false); btn.focus(); } });
    document.addEventListener('click', (e) => {
      const a = e.target.closest('a[href^="#"]');
      if (!a || a.hash.length < 2) return;
      const target = document.getElementById(a.hash.slice(1));
      if (!target) return;
      e.preventDefault();
      history.replaceState(null, '', a.hash);
      if (menu.contains(a)) { setOpen(false); setTimeout(() => goTo(target), 380); }
      else goTo(target);
    });
    const toggle = $('#motion-toggle');
    const off = root.classList.contains('is-static');
    toggle.setAttribute('aria-pressed', String(off));
    toggle.textContent = off ? 'Bật chuyển động' : 'Giảm chuyển động';
    toggle.addEventListener('click', () => {
      try { localStorage.setItem('passy.qg.static', off ? '0' : '1'); } catch (_) { /* bỏ qua */ }
      location.reload();
    });
  }

  /* ---------- Bộ đếm chương ở thanh nổi ---------- */
  const numWrap = $('.pill-num');
  let curNum = '01';
  function setNum(n, animate = true) {
    if (n === curNum) return;
    const dir = Number(n) > Number(curNum) ? 1 : -1;
    curNum = n;
    const old = numWrap.lastElementChild;
    const next = document.createElement('span');
    next.textContent = n;
    numWrap.appendChild(next);
    if (!animate || !window.gsap) { old.remove(); return; }
    gsap.fromTo(next, { yPercent: 100 * dir }, { yPercent: 0, duration: 0.6, ease: 'expo.out' });
    gsap.to(old, { yPercent: -100 * dir, duration: 0.6, ease: 'expo.out', onComplete: () => old.remove() });
  }

  /* ---------- Tách từ (giữ <em>) ---------- */
  function splitWords(el, mask = true) {
    const label = el.textContent.trim().replace(/\s+/g, ' ');
    const out = [];
    const tmp = document.createElement('div');
    const walk = (node, parent) => {
      node.childNodes.forEach((n) => {
        if (n.nodeType === 3) {
          n.textContent.split(/(\s+)/).forEach((tok) => {
            if (!tok) return;
            if (/^\s+$/.test(tok)) { parent.appendChild(document.createTextNode(' ')); return; }
            const w = document.createElement('span');
            w.className = mask ? 'w' : 'qw';
            w.setAttribute('aria-hidden', 'true');
            if (mask) { const i = document.createElement('span'); i.textContent = tok; w.appendChild(i); out.push(i); }
            else { w.textContent = tok; out.push(w); }
            parent.appendChild(w);
          });
        } else if (n.nodeType === 1) {
          const c = n.cloneNode(false);
          parent.appendChild(c);
          walk(n, c);
        }
      });
    };
    walk(el, tmp);
    if (!el.hasAttribute('aria-hidden')) el.setAttribute('aria-label', label);
    el.replaceChildren(...tmp.childNodes);
    return out;
  }

  /* ---------- Điều hướng chương ---------- */
  const chapters = $$('[data-chapter]');
  let curIdx = 0;
  function markNav(n) {
    $$('.vn-dots a').forEach((a, i) => a.classList.toggle('on', i === n - 1));
    curIdx = n - 1;
  }
  function initVnav() {
    $$('.vn-arrow').forEach((b) => b.addEventListener('click', () => {
      const i = Math.max(0, Math.min(chapters.length - 1, curIdx + Number(b.dataset.dir)));
      goTo(chapters[i]);
    }));
    markNav(1);
  }
  function onChapter(n) { setNum(n); markNav(Number(n)); }

  /* ---------- Ảnh lỗi: giữ ô màu ---------- */
  function initImgFallback() {
    $$('img').forEach((im) => im.addEventListener('error', () => { im.style.visibility = 'hidden'; }, { once: true }));
  }

  /* ---------- Chế độ tĩnh ---------- */
  function initStatic() {
    initShare(); initMenu(); initImgFallback();
    if ('IntersectionObserver' in window) {
      const io = new IntersectionObserver((entries) => {
        entries.forEach((en) => { if (en.isIntersecting) setNum(en.target.dataset.chapter, false); });
      }, { rootMargin: '-45% 0px -50% 0px' });
      chapters.forEach((s) => io.observe(s));
    }
  }

  function animateOpening() {
    const cover = $$('.cover-photo');
    const returning = $$('.return-ribbon .ribbon-tile');
    const departing = $$('.departure-ribbon .ribbon-tile');
    // Store equal-length samples so wheel events never measure layout or SVG geometry.
    function arc(pathData, width, height) {
      const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      path.setAttribute('d', pathData);
      const length = path.getTotalLength();
      return Array.from({length: 121}, (_, i) => {
        const point = path.getPointAtLength(length * i / 120);
        return {x: point.x / width, y: point.y / height};
      });
    }
    const loop = arc('M62 697 C487 653 1076 493 1279 339 S1409 23 1264 6 C1014 -24 454 77 -27 653', 1405, 698);
    const sweep = arc('M-2 1 C316 440 883 623 1537 623', 1512, 625);
    const bounded = gsap.utils.clamp(0, 1);
    function at(curve, t) {
      const index = bounded(t) * (curve.length - 1);
      const low = Math.floor(index), high = Math.ceil(index);
      const weight = index - low;
      return {x: curve[low].x + weight * (curve[high].x - curve[low].x),
        y: curve[low].y + weight * (curve[high].y - curve[low].y)};
    }
    const vector = (curve, t, span) => {
      const a = at(curve, t), b = at(curve, t + span);
      return {x: b.x - a.x, y: b.y - a.y};
    };
    const entrance = gsap.timeline();
    entrance.fromTo('.hero .ln > span', {yPercent: 50, rotation: 5, autoAlpha: 0},
      {yPercent: 0, rotation: 0, autoAlpha: 1, duration: 0.5, stagger: 0.15, ease: 'power1.out'});
    cover.forEach((tile, i) => {
      const u = i / (cover.length - 1);
      const travel = 0.06 - 0.04 * u;
      const delta = vector(loop, u * (0.5 - travel), travel);
      entrance.fromTo(tile.firstElementChild,
        {x: -delta.x * innerWidth, y: -delta.y * innerWidth * 0.497, scale: 0, opacity: 0},
        {x: 0, y: 0, scale: 1, opacity: 1, duration: 0.7, ease: 'power3.out'}, 0.95 + u * 0.7);
    });

    ScrollTrigger.create({trigger: '.hero', start: 'top top', end: 'bottom center', pin: true, pinSpacing: false});
    gsap.to('.hero-title', {scale: 0.75, opacity: 0, ease: 'none',
      scrollTrigger: {trigger: '.opening-story', start: 'center 90%', end: 'center top', scrub: 0.5}});
    gsap.to('.logo', {autoAlpha: 0, scrollTrigger: {trigger: '.hero', start: 'top top', end: '+=40%', scrub: true}});

    const returnStart = 1.7;
    const departureStart = returnStart + (returning.length - 1) * 0.5 + 2.5;
    const duration = departureStart + (departing.length - 1) * 0.5 + 1;
    const driftDuration = duration + departureStart;
    const clock = {time: 0, drift: 0};
    let frames = [];
    function measure() {
      const width = document.documentElement.clientWidth;
      const curveHeight = width * 698 / 1405;
      const stage = $('.opening-plates');
      function tangent(curve, u, aspect) {
        const d = vector(curve, Math.max(0, u - 0.01), 0.02);
        const length = Math.hypot(d.x, d.y * aspect) || 1;
        return {x: d.x / length, y: d.y * aspect / length};
      }
      frames = cover.map((tile, i) => {
        const x = ((width - stage.offsetWidth) / 2 + tile.offsetLeft + tile.offsetWidth / 2) / width + 0.02;
        const y = ((stage.parentElement.clientHeight - stage.offsetHeight) / 2 + tile.offsetTop + tile.offsetHeight / 2 - (innerHeight - curveHeight) / 2) / curveHeight;
        let closest = 0;
        for (let k = 1; k <= 72; k++) {
          if (Math.hypot(loop[k].x - x, loop[k].y - y) < Math.hypot(loop[closest].x - x, loop[closest].y - y)) closest = k;
        }
        const u = i / (cover.length - 1);
        const origin = closest / 120;
        const length = Math.min(0.6 - origin, 0.06 - 0.04 * i / cover.length);
        return {tile, start: 0.2 * i, cover: true, origin, length, width, curveHeight,
          driftStart: 0, tangent: tangent(loop, 0.06 + u * 0.54, 0.497)};
      });
      function ribbon(items, curve, start, from, aspect) {
        items.forEach((tile, i) => {
          const direction = tangent(curve, from + i / (items.length - 1) * (1 - from), aspect);
          frames.push({tile, start: start + i * 0.5, dx: -direction.x * width * 0.15,
            dy: -direction.y * width * 0.15, driftStart: start, tangent: direction});
        });
      }
      ribbon(returning, loop, returnStart, 0.6, 0.497);
      ribbon(departing, sweep, departureStart, 0, 625 / 1512);
      for (const frame of frames) frame.driftDistance = width * 0.2;
      render();
    }
    const shrink = gsap.parseEase('power2.inOut');
    const reveal = gsap.parseEase('power2.out');
    function render() {
      for (const frame of frames) {
        const elapsed = clock.time - frame.start;
        const shift = frame.cover ? shrink(bounded(elapsed / 0.8)) : 1 - reveal(bounded(elapsed));
        const scale = 1 - shift;
        const drift = frame.driftDistance * bounded((clock.drift - frame.driftStart) / duration);
        const delta = frame.cover ? vector(loop, frame.origin, frame.length * shift) : null;
        const x = (delta ? delta.x * frame.width : frame.dx * shift) + frame.tangent.x * drift;
        const y = (delta ? delta.y * frame.curveHeight : frame.dy * shift) + frame.tangent.y * drift;
        frame.tile.style.transform = `translate3d(${x}px,${y}px,0) scale(${scale})`;
        frame.tile.style.opacity = frame.cover ? Math.min(1, scale / 0.4) : scale;
      }
    }
    measure();
    const bounds = {trigger: '.opening-story', start: 'top top', endTrigger: '.departure-ribbon', scrub: 0.1};
    gsap.to(clock, {time: duration, ease: 'none', onUpdate: render,
      scrollTrigger: {...bounds, end: () => innerWidth < 768 ? 'bottom 25%' : 'bottom center', onRefresh: measure}});
    gsap.to(clock, {drift: driftDuration, ease: 'none', onUpdate: render,
      scrollTrigger: {...bounds, end: 'bottom top'}});
  }

  /* ---------- Chế độ chuyển động ---------- */
  function initMotion() {
    gsap.registerPlugin(ScrollTrigger);
    const small = matchMedia('(max-width: 760px)').matches;

    const lenis = new Lenis({ duration: 1.2, easing: (t) => Math.min(1, 1.001 - Math.pow(2, -10 * t)), smoothWheel: true, syncTouch: false });
    state.lenis = lenis;
    lenis.on('scroll', ScrollTrigger.update);
    gsap.ticker.add((t) => lenis.raf(t * 1000));
    gsap.ticker.lagSmoothing(0);

    initShare(); initMenu(); initVnav(); initImgFallback();

    const heads = $$('.split').map((el) => ({ el, words: splitWords(el, true) }));
    const quoteWords = splitWords($('.quote-text'), false);

    animateOpening();

    /* --- Đường dọc, tiêu đề, đoạn văn --- */
    gsap.fromTo('.vline .stem', { scaleY: 0 }, { scaleY: 1, ease: 'none', scrollTrigger: { trigger: '.vline', start: 'top 88%', end: 'bottom 50%', scrub: true } });
    gsap.from('.vline .dot', { scale: 0, duration: 0.7, ease: 'back.out(2.4)', stagger: 0.6, scrollTrigger: { trigger: '.vline', start: 'top 88%' } });
    heads.forEach(({ el, words }) => gsap.from(words, { yPercent: 115, rotate: 5, transformOrigin: '0% 100%', duration: 0.75, ease: 'back.out(1.7)', stagger: 0.025, scrollTrigger: { trigger: el, start: 'top 86%' } }));
    $$('.reveal').forEach((el) => gsap.from(el, { y: 36, autoAlpha: 0, duration: 1.2, ease: 'power3.out', scrollTrigger: { trigger: el, start: 'top 90%' } }));

    /* --- Image trail: mỗi ảnh tự có một vector (đo từ web gốc), dịch theo tiến độ cuộn rồi dừng; ảnh luôn thẳng đứng --- */
    $$('.trail').forEach((trail, ti) => {
      const dirX = ti % 2 ? -1 : 1;
      const its = $$('.tr', trail).sort((p, q) => p.offsetLeft - q.offsetLeft);
      if (dirX < 0) its.reverse();
      its.forEach((it, i) => {
        const u = its.length > 1 ? i / (its.length - 1) : 0;
        const dx = () => dirX * innerWidth * (ti % 2 ? 0.18 + 0.12 * u : 0.12 + 0.08 * u);
        const dy = () => innerHeight * (0.34 - 0.32 * u);
        gsap.fromTo(it, { x: 0, y: 0 }, { x: dx, y: dy, ease: 'sine.out', scrollTrigger: { trigger: trail, start: 'top 90%', end: () => '+=' + Math.round(innerHeight * 2.2), scrub: 0.5, invalidateOnRefresh: true } });
      });
    });

    const orbit = $('.ring-stick .ring');
    const tiles = $$('.ri', orbit);
    const heading = $('.ring-h');
    const introCopy = $('.ring-intro');
    const nextCopy = $('.after-copy');
    const arc = $$('.after-arc > span');
    const clamp = gsap.utils.clamp(0, 1);
    const between = (value, start, end) => clamp((value - start) / (end - start));
    let width, height, radius;

    function renderChapter(progress) {
      const build = between(progress, 0, 0.53);
      const zoom = between(progress, 0.53, 0.65) ** 3;
      const turn = Math.PI * (1 - (1 - build) ** 2);
      tiles.forEach((tile, i) => {
        const offset = i / tiles.length;
        const appear = 1 - (1 - clamp(build * (tiles.length + 1) / 2 - i / 2)) ** 3;
        const angle = 0.32 + 2 * Math.PI * offset + turn - 0.3 * (1 - appear);
        const distance = radius * (1 + zoom);
        tile.style.transform = `translate3d(${Math.cos(angle) * distance}px,${Math.sin(angle) * distance}px,0) scale(${appear * (1 + 0.4 * zoom)})`;
        tile.style.opacity = appear * (1 - zoom);
      });
      introCopy.style.opacity = 1 - between(progress, 0.05, 0.12);
      heading.style.opacity = between(progress, 0.11, 0.19) * (1 - between(progress, 0.54, 0.64));
      const enter = between(progress, 0.61, 0.77);
      nextCopy.style.opacity = between(progress, 0.61, 0.66);
      nextCopy.style.transform = `translateY(${(1 - enter) * height * 0.35}px)`;
      arc.forEach((tile, i) => {
        const position = i / (arc.length - 1);
        const appear = between(progress, 0.77 + position * 0.16, 0.83 + position * 0.16);
        const advance = 1 - (1 - appear) ** 3;
        const x = (0.53 - position * 0.91 + 0.12 * (1 - advance)) * width;
        const y = (-0.18 + 0.56 * Math.sin(position * Math.PI / 1.65) - 0.06 * (1 - advance)) * height;
        tile.style.transform = `translate3d(${x}px,${y}px,0) scale(${advance})`;
        tile.style.opacity = advance;
      });
    }
    ScrollTrigger.create({
      trigger: '.ring-sec', start: 'top top', end: 'bottom bottom',
      onRefresh(self) {
        width = orbit.clientWidth;
        height = orbit.clientHeight;
        radius = Math.min(width * 0.425, height * 0.385);
        renderChapter(self.progress);
      },
      onUpdate(self) { renderChapter(self.progress); }
    });

    /* --- 03: thẻ nhỏ mở thành toàn màn hình, khung đổi bằng lau dọc --- */
    const cine = $('.cine');
    if (cine) {
      const box = $('.cine-box', cine);
      const frames = $$('.cf', cine);
      const endP = $('.cine-end', cine);
      const share = $('.cine-sticky > .share', cine);
      const count = $('.cc-n', cine);
      const dims = () => {
        const W = innerWidth, H = innerHeight;
        const h0 = small ? Math.min(H * 0.5, (W * 0.62) / 0.82) : H * 0.5;
        return { w0: Math.round(h0 * 0.82), h0: Math.round(h0), W, H };
      };
      const d0 = dims();
      gsap.set(box, { xPercent: -50, yPercent: -50, left: '50%', top: '50%', width: d0.w0, height: d0.h0, borderRadius: 3 });
      const ava = $('.cine-ava', cine);
      const placeAva = () => { const d = dims(); gsap.set(ava, { x: d.w0 / 2 - 34, y: -d.h0 / 2 + 6 }); };
      placeAva();
      addEventListener('resize', () => { if (ScrollTrigger.getAll().length && tlRef.progress() < 0.001) { const d = dims(); gsap.set(box, { width: d.w0, height: d.h0 }); placeAva(); } });
      gsap.set(share, { autoAlpha: 0 });
      gsap.set($('.cine-count', cine), { autoAlpha: 0 });
      const content = (fr) => ({
        draws: $$('[data-draw]', fr), pops: $$('[data-pop]', fr), grows: $$('[data-grow]', fr),
        slide: $('[data-slide]', fr), text: $('.cf-text', fr),
      });
      const C = frames.map(content);
      C.forEach((c) => {
        gsap.set(c.draws, { strokeDashoffset: 1 });
        gsap.set(c.pops, { scale: 0 });
        gsap.set(c.grows, { scaleY: 0, transformOrigin: '50% 100%' });
        gsap.set(c.text, { autoAlpha: 0, y: 40 });
        if (c.slide) gsap.set(c.slide, { left: c.slide.dataset.from });
      });
      frames.slice(1).forEach((fr) => gsap.set(fr, { clipPath: 'inset(100% 0% 0% 0%)' }));
      const tl = gsap.timeline({ defaults: { ease: 'none' }, scrollTrigger: { trigger: cine, start: 'top top', end: 'bottom bottom', scrub: 0.7, invalidateOnRefresh: true } });
      var tlRef = tl;
      gsap.set(endP, { autoAlpha: 0, clipPath: 'inset(50% 50% 50% 50%)' });
      const draw = (c, at, d = 0.07) => {
        if (c.draws.length) tl.to(c.draws, { strokeDashoffset: (i, el) => Number(el.dataset.to || 0), duration: d, stagger: d * 0.18 }, at);
        if (c.grows.length) tl.to(c.grows, { scaleY: 1, duration: d, stagger: d * 0.2, ease: 'power2.out' }, at);
        if (c.pops.length) tl.to(c.pops, { scale: 1, duration: d * 0.6, stagger: d * 0.1, ease: 'back.out(2)' }, at + d * 0.5);
        if (c.slide) tl.to(c.slide, { left: c.slide.dataset.to, duration: d * 1.6, ease: 'power2.inOut' }, at + d * 0.8);
        tl.to(c.text, { autoAlpha: 1, y: 0, duration: d * 0.9, ease: 'power2.out' }, at + d * 0.4);
      };
      tl.to(box, { width: () => innerWidth, duration: 0.1, ease: 'power2.inOut' }, 0)
        .to(box, { height: () => innerHeight, borderRadius: 0, duration: 0.1, ease: 'power1.inOut' }, 0)
        .to(ava, { autoAlpha: 0, scale: 0.4, duration: 0.04, ease: 'power2.in' }, 0)
        .to(share, { autoAlpha: 1, duration: 0.03 }, 0.1)
        .to($('.cine-count', cine), { autoAlpha: 1, duration: 0.03 }, 0.1);
      frames.forEach((fr, k) => {
        const img = $('.cf-img img', fr);
        const T = k === 0 ? 0.1 : 0.17 + k * 0.145;
        if (k > 0) {
          tl.to(fr, { clipPath: 'inset(0% 0% 0% 0%)', duration: 0.05, ease: 'power3.inOut' }, T - 0.05);
          tl.call(() => { count.textContent = String(k + 1); }, null, T - 0.025);
          tl.call(() => { count.textContent = String(k + 1); }, null, T - 0.025);
        }
        tl.fromTo(img, { scale: 1.06 }, { scale: 1.0, duration: 0.2 }, Math.max(0, T - 0.05));
        draw(C[k], T + 0.005);
      });
      tl.to(endP, { autoAlpha: 1, clipPath: 'inset(0% 0% 0% 0%)', duration: 0.08, ease: 'power2.inOut' }, 0.86)
        .to(box, { scale: 0.75, duration: 0.08, ease: 'power2.inOut' }, 0.86)
        .to([share, $('.cine-count', cine)], { autoAlpha: 0, duration: 0.03 }, 0.88)
        .to({}, { duration: 0.04 }, 0.96);
      // reset đếm khi cuộn ngược
      ScrollTrigger.create({ trigger: cine, start: 'top top', end: 'bottom bottom', onUpdate: (s) => {
        const p = s.progress; let n = 1; for (let k = 1; k < frames.length; k++) if (p >= 0.17 + k * 0.145 - 0.025) n = k + 1; count.textContent = String(n);
      } });
    }

    /* --- 04: thẻ chân dung ghim, chữ đổi bên trái phải, ảnh thứ hai lau lên --- */
    const pt = $('.pt');
    if (pt) {
      const t1 = $('.pt-t1'), t2 = $('.pt-t2'), t3 = $('.pt-t3'), i2 = $('.pt-i2'), card = $('.pt-card'), chips = $$('.pt-chip');
      gsap.set(i2, { clipPath: 'inset(100% 0% 0% 0%)' });
      gsap.set([t2, t3], { autoAlpha: 0, y: 50 });
      gsap.set(card, { clipPath: 'inset(100% 0% 0% 0%)' });
      gsap.set(t1, { autoAlpha: 0, y: 50 });
      gsap.set(chips, { scale: 0 });
      const tl = gsap.timeline({ defaults: { ease: 'none' }, scrollTrigger: { trigger: pt, start: 'top 40%', end: 'bottom bottom', scrub: 0.7 } });
      tl.to(card, { clipPath: 'inset(0% 0% 0% 0%)', duration: 0.12, ease: 'power3.out' }, 0)
        .to(t1, { autoAlpha: 1, y: 0, duration: 0.1, ease: 'power2.out' }, 0.08)
        .to(chips, { scale: 1, duration: 0.06, stagger: 0.03, ease: 'back.out(2)' }, 0.14)
        .to(t1, { autoAlpha: 0, y: -40, duration: 0.08 }, 0.36)
        .to(i2, { clipPath: 'inset(0% 0% 0% 0%)', duration: 0.12, ease: 'power3.inOut' }, 0.4)
        .fromTo($('.pt-i2 img'), { scale: 1.3 }, { scale: 1.02, duration: 0.2 }, 0.4)
        .to(t2, { autoAlpha: 1, y: 0, duration: 0.1, ease: 'power2.out' }, 0.46)
        .to(t2, { autoAlpha: 0, y: -40, duration: 0.08 }, 0.7)
        .to(t3, { autoAlpha: 1, y: 0, duration: 0.1, ease: 'power2.out' }, 0.76)
        .to({}, { duration: 0.14 }, 0.86);
      gsap.to(chips, { y: (i) => (i ? 40 : -50), ease: 'none', scrollTrigger: { trigger: pt, start: 'top bottom', end: 'bottom top', scrub: 1 } });
    }

    /* --- 05: thẻ vuông mở dần từ giữa ra, số liệu nổi lên --- */
    $$('.dcard').forEach((c) => {
      const frame = $('.dc-img', c), img = $('.dc-img img', c);
      const bits = $$('.dc-stat > *', c);
      gsap.fromTo(frame, { clipPath: 'inset(25% 25% 25% 25%)' }, { clipPath: 'inset(0% 0% 0% 0%)', ease: 'power2.out', scrollTrigger: { trigger: c, start: 'top 88%', end: 'center 55%', scrub: 0.6 } });
      gsap.fromTo(img, { scale: 1.5 }, { scale: 1.05, ease: 'none', scrollTrigger: { trigger: c, start: 'top 90%', end: 'bottom 20%', scrub: 0.6 } });
      gsap.from(bits, { y: 40, autoAlpha: 0, duration: 1.1, ease: 'power3.out', stagger: 0.12, scrollTrigger: { trigger: c, start: 'top 55%' } });
      gsap.fromTo(c, { y: 50 }, { y: -50, ease: 'none', scrollTrigger: { trigger: c, start: 'top bottom', end: 'bottom top', scrub: 1 } });
    });

    /* --- Bậc thang chéo: hàng ô ghim cố định, trượt sang trái và lên trên khi cuộn --- */
    const stair = $('.stair');
    if (stair) {
      const row = $('.stair-row', stair), tiles = $$('.st-t', stair);
      const STEP_Y = 1;
      const geo = () => {
        const W = innerWidth, H = innerHeight;
        const T = Math.min(small ? W * 0.72 : W * 0.394, H * 0.7), step = T + 48;
        tiles.forEach((t, i) => { t.style.width = T + 'px'; t.style.height = T + 'px'; t.style.left = ((W - T) / 2 + i * step) + 'px'; t.style.top = ((H - T) / 2 + i * step * STEP_Y) + 'px'; });
        stair.style.height = (H + (tiles.length - 1) * step * 1.25) + 'px';
        return { dx: (tiles.length - 1) * step, dy: (tiles.length - 1) * step * STEP_Y };
      };
      let g = geo();
      gsap.fromTo(row, { x: 0, y: 0 }, { x: () => -(g = geo()).dx, y: () => -g.dy, ease: 'none', scrollTrigger: { trigger: stair, start: 'top top', end: 'bottom bottom', scrub: 0.5, invalidateOnRefresh: true } });
      gsap.fromTo($('.st-img', tiles[0]), { clipPath: 'inset(25% 25% 25% 25%)' }, { clipPath: 'inset(0% 0% 0% 0%)', ease: 'power2.out', scrollTrigger: { trigger: stair, start: 'top 75%', end: 'top 25%', scrub: 0.5 } });
      gsap.from($$('.st-t figcaption > *', stair), { y: 30, autoAlpha: 0, duration: 0.9, ease: 'power3.out', stagger: 0.08, scrollTrigger: { trigger: stair, start: 'top 60%', toggleActions: 'play none none reverse' } });
    }

    /* --- 06, 07: cột ảnh nhỏ trôi lên với tốc độ khác nhau, mở bằng clip --- */
    $$('.dk').forEach((sec) => {
      $$('.dk-fig', sec).forEach((fig) => {
        const f = Number(fig.dataset.f) || 0.85;
        const img = $('.dk-img', fig), im = $('img', fig);
        gsap.fromTo(fig, { y: () => 160 * (1 - f) * 3 }, { y: () => -160 * (1 - f) * 3, ease: 'none', scrollTrigger: { trigger: fig, start: 'top bottom', end: 'bottom top', scrub: true, invalidateOnRefresh: true } });
        gsap.fromTo(img, { clipPath: 'inset(100% 0% 0% 0%)' }, { clipPath: 'inset(0% 0% 0% 0%)', duration: 1.3, ease: 'expo.out', scrollTrigger: { trigger: fig, start: 'top 88%', toggleActions: 'play none none reverse' } });
        gsap.fromTo(im, { scale: 1.4 }, { scale: 1.02, ease: 'none', scrollTrigger: { trigger: fig, start: 'top bottom', end: 'bottom top', scrub: true } });
      });
      gsap.from($$('.dk-item, .btn-pill', sec), { y: 40, autoAlpha: 0, duration: 1.1, ease: 'power3.out', stagger: 0.14, scrollTrigger: { trigger: $('.dk-items', sec), start: 'top 85%' } });
    });

    /* --- 08: ba ảnh bên trái lau lên, chữ bên phải; câu trích đậm dần --- */
    $$('.fin-fig').forEach((fig) => {
      const f = Number(fig.dataset.f) || 0.85;
      gsap.fromTo(fig, { clipPath: 'inset(100% 0% 0% 0%)' }, { clipPath: 'inset(0% 0% 0% 0%)', duration: 1.4, ease: 'expo.out', scrollTrigger: { trigger: fig, start: 'top 88%' } });
      gsap.fromTo(fig, { y: 90 * (1 - f) * 3 }, { y: -90 * (1 - f) * 3, ease: 'none', scrollTrigger: { trigger: fig, start: 'top bottom', end: 'bottom top', scrub: true } });
      gsap.fromTo($('img', fig), { scale: 1.35 }, { scale: 1, ease: 'none', scrollTrigger: { trigger: fig, start: 'top bottom', end: 'bottom 30%', scrub: true } });
    });
    gsap.fromTo(quoteWords, { opacity: 0.14 }, { opacity: 1, stagger: 0.12, ease: 'none', scrollTrigger: { trigger: '.quote', start: 'top 82%', end: 'bottom 52%', scrub: true } });

    /* --- Thanh tiến độ, thanh nổi, điều hướng dọc --- */
    gsap.to('.progress i', { scaleX: 1, ease: 'none', scrollTrigger: { start: 0, end: 'max', scrub: true } });
    gsap.to(['#pill', '.vnav'], { autoAlpha: 1, y: 0, x: 0, duration: 0.8, ease: 'expo.out', scrollTrigger: { trigger: '.intro', start: 'top 88%', toggleActions: 'play none none reverse' } });
    chapters.forEach((sec) => {
      ScrollTrigger.create({ trigger: sec, start: 'top 58%', end: 'bottom 58%', onToggle: (self) => { if (self.isActive) onChapter(sec.dataset.chapter); } });
    });

    /* --- Logo sáng khi nền tối --- */
    const dark = (trigger, start, end) => ScrollTrigger.create({ trigger, start, end, onToggle: (s) => { body.classList.toggle('on-dark', s.isActive); } });
    // thẻ điện ảnh: tối từ lúc mở rộng đến khi tấm giấy cuối phủ kín
    ScrollTrigger.create({ trigger: '.cine', start: () => `top+=${Math.round(innerHeight * 0.3)} top`, end: () => `bottom-=${Math.round(innerHeight * 1.2)} top`, onToggle: (s) => body.classList.toggle('on-dark', s.isActive) });
    $$('.dk').forEach((d) => dark(d, 'top 70px', 'bottom 70px'));
    dark('.foot', 'top 70px', 'bottom top');

    const refresh = () => ScrollTrigger.refresh();
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(refresh);
    addEventListener('load', refresh);
    let rt2 = 0;
    addEventListener('resize', () => { clearTimeout(rt2); rt2 = setTimeout(refresh, 200); });
  }

  /* ---------- Khởi động ---------- */
  const ready = window.gsap && window.ScrollTrigger && window.Lenis;
  if (root.classList.contains('is-static') || !ready) {
    root.classList.remove('motion');
    root.classList.add('is-static');
    initStatic();
  } else {
    initMotion();
  }
})();
