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

  /* ---------- Chế độ tĩnh ---------- */
  function initStatic() {
    initShare();
    initMenu();
    const secs = $$('[data-chapter]');
    if ('IntersectionObserver' in window) {
      const io = new IntersectionObserver((entries) => {
        entries.forEach((en) => { if (en.isIntersecting) setNum(en.target.dataset.chapter, false); });
      }, { rootMargin: '-45% 0px -50% 0px' });
      secs.forEach((s) => io.observe(s));
    }
  }

  /* ---------- Chế độ chuyển động ---------- */
  function initMotion() {
    gsap.registerPlugin(ScrollTrigger);
    const small = matchMedia('(max-width: 760px)').matches;
    const canHover = matchMedia('(hover: hover) and (pointer: fine)').matches;

    // Cuộn mượt, gồm cả quán tính khi vuốt trên màn hình cảm ứng.
    const lenis = new Lenis({
      lerp: 0.085,
      smoothWheel: true,
      wheelMultiplier: 0.95,
      syncTouch: true,
      syncTouchLerp: 0.075,
    });
    state.lenis = lenis;
    lenis.on('scroll', ScrollTrigger.update);
    gsap.ticker.add((t) => lenis.raf(t * 1000));
    gsap.ticker.lagSmoothing(0);

    initShare();
    initMenu();

    // Tách chữ cho tiêu đề và câu trích.
    const heads = $$('.split').map((el) => ({ el, words: splitWords(el, true) }));
    const quoteEl = $('.quote-text');
    const quoteWords = splitWords(quoteEl, false);

    // Hero: chữ trượt lên, ảnh bung ra theo thứ tự ngẫu nhiên.
    const intro = gsap.timeline({ defaults: { ease: 'expo.out' } });
    intro
      .from('.hero .ln > span', { yPercent: 118, autoAlpha: 0, duration: 1.5, stagger: 0.09 }, 0.1)
      .from('.hero .plate .pi', { scale: 0, rotate: () => gsap.utils.random(-14, 14), autoAlpha: 0, duration: 1.15, ease: 'back.out(1.6)', stagger: { each: 0.07, from: 'random' } }, 0.3)
      .from('.top, .menu-btn', { autoAlpha: 0, y: -12, duration: 1 }, 0.6);
    gsap.set('.hero .plate', { autoAlpha: 1 });

    // Hero: mỗi ảnh bay lên với tốc độ riêng, chữ nhạt dần.
    const heroST = { trigger: '.hero', start: 'top top', end: 'bottom top', scrub: true };
    $$('.hero .plate').forEach((p, i) => {
      const d = Number(p.dataset.depth) || 0.5;
      gsap.to(p, { y: () => -innerHeight * (0.25 + d * 0.85), ease: 'none', scrollTrigger: heroST });
      if (i === 0) gsap.to(p, { scale: 0.72, ease: 'none', scrollTrigger: heroST });
    });
    gsap.to('.hero-title', { color: 'rgba(72,35,41,.26)', y: () => innerHeight * 0.14, ease: 'none', scrollTrigger: heroST });

    // Hero: ảnh trôi nhẹ theo con trỏ chuột.
    if (canHover) {
      const movers = $$('.hero .plate').map((p) => {
        const pi = $('.pi', p);
        return {
          d: Number(p.dataset.depth) || 0.5,
          x: gsap.quickTo(pi, 'x', { duration: 1.1, ease: 'power3.out' }),
          y: gsap.quickTo(pi, 'y', { duration: 1.1, ease: 'power3.out' }),
        };
      });
      addEventListener('pointermove', (e) => {
        const nx = e.clientX / innerWidth - 0.5;
        const ny = e.clientY / innerHeight - 0.5;
        movers.forEach((m) => { m.x(nx * -64 * m.d); m.y(ny * -44 * m.d); });
      }, { passive: true });
    }

    // Đường dọc nối hero với phần mở đầu.
    gsap.fromTo('.vline .stem', { scaleY: 0 }, { scaleY: 1, ease: 'none', scrollTrigger: { trigger: '.vline', start: 'top 88%', end: 'bottom 50%', scrub: true } });
    gsap.from('.vline .dot', { scale: 0, duration: 0.7, ease: 'back.out(2.4)', stagger: 0.6, scrollTrigger: { trigger: '.vline', start: 'top 88%' } });

    // Tiêu đề: từng từ trượt lên khi vào màn hình.
    heads.forEach(({ el, words }) => {
      gsap.from(words, { yPercent: 115, duration: 1.25, ease: 'expo.out', stagger: 0.035, scrollTrigger: { trigger: el, start: 'top 86%' } });
    });

    // Đoạn văn, danh sách: hiện dần.
    $$('.reveal').forEach((el) => {
      gsap.from(el, { y: 36, autoAlpha: 0, duration: 1.2, ease: 'power3.out', scrollTrigger: { trigger: el, start: 'top 90%' } });
    });

    // Ảnh nhỏ và ô màu trôi trong khoảng trống giữa các phần.
    $$('.gap').forEach((g) => {
      $$('.fl', g).forEach((f) => {
        const s = Number(f.dataset.speed) || 0.6;
        gsap.fromTo(f, { y: () => innerHeight * s * 0.75 }, { y: () => -innerHeight * s * 0.75, ease: 'none', scrollTrigger: { trigger: g, start: 'top bottom', end: 'bottom top', scrub: true } });
        gsap.from(f, { scale: 0, duration: 0.9, ease: 'back.out(1.6)', scrollTrigger: { trigger: g, start: 'top 85%' } });
      });
    });

    // Thẻ điện ảnh: thẻ nhỏ mở rộng thành toàn màn hình, sơ đồ nối điểm hiện ra.
    $$('.cine').forEach((sec) => {
      const frame = $('.cine-frame', sec);
      const img = $('.cine-frame > img', sec);
      const lines = $$('.cine-lines line', sec);
      const nodes = $$('.node', sec);
      const text = $('.cine-text', sec);
      const share = $('.share', sec);
      const start = small ? 'inset(24% 12% 24% 12% round 6px)' : 'inset(15% 32% 15% 32% round 6px)';
      gsap.set(frame, { clipPath: start });
      gsap.set(lines, { strokeDashoffset: 1 });
      gsap.set(nodes, { scale: 0 });
      gsap.set([text, share], { autoAlpha: 0, y: 36 });
      const tl = gsap.timeline({ defaults: { ease: 'none' }, scrollTrigger: { trigger: sec, start: 'top top', end: 'bottom bottom', scrub: 0.7 } });
      tl.to(frame, { clipPath: 'inset(0% 0% 0% 0% round 0px)', duration: 0.34, ease: 'power2.inOut' }, 0)
        .fromTo(img, { scale: 1.45 }, { scale: 1.06, duration: 1 }, 0)
        .to(nodes, { scale: 1, duration: 0.14, stagger: 0.025, ease: 'back.out(2)' }, 0.34)
        .to(lines, { strokeDashoffset: 0, duration: 0.2, stagger: 0.035 }, 0.38)
        .to([text, share], { autoAlpha: 1, y: 0, duration: 0.18 }, 0.52)
        .to({}, { duration: 0.3 });
      // Các điểm trôi nhẹ để sơ đồ có cảm giác sống.
      nodes.filter((n) => !n.classList.contains('core')).forEach((n, i) => {
        gsap.to(n, { y: i % 2 ? 7 : -7, x: i % 3 ? 5 : -5, duration: 2.4 + i * 0.25, ease: 'sine.inOut', repeat: -1, yoyo: true });
      });
    });

    // Thẻ dọc: ảnh mở dần từ dưới lên, hai chấm tròn trôi qua thẻ.
    $$('.stat-row').forEach((row) => {
      const frame = $('.card-img', row);
      const img = $('.card-img img', row);
      const o1 = $('.o1', row);
      const o2 = $('.o2', row);
      const textBits = $$('.stat-text > *, .card-text > *', row);
      const share = $('.share', row);
      gsap.fromTo(frame, { clipPath: 'inset(100% 0% 0% 0%)' }, { clipPath: 'inset(0% 0% 0% 0%)', ease: 'power2.out', scrollTrigger: { trigger: row, start: 'top 82%', end: 'top 30%', scrub: 0.6 } });
      gsap.fromTo(img, { scale: 1.5, yPercent: 8 }, { scale: 1.08, yPercent: -6, ease: 'none', scrollTrigger: { trigger: row, start: 'top 85%', end: 'bottom 15%', scrub: 0.6 } });
      gsap.from(textBits, { y: 34, autoAlpha: 0, duration: 1.1, ease: 'power3.out', stagger: 0.12, scrollTrigger: { trigger: row, start: 'top 60%' } });
      if (share) gsap.from(share, { autoAlpha: 0, duration: 0.8, scrollTrigger: { trigger: row, start: 'top 55%' } });
      gsap.from([o1, o2], { scale: 0, duration: 0.8, ease: 'back.out(2.6)', stagger: 0.15, scrollTrigger: { trigger: row, start: 'top 55%' } });
      const st = { trigger: row, start: 'top bottom', end: 'bottom top', scrub: 1 };
      gsap.fromTo(o1, { x: -34, y: 70 }, { x: 46, y: -90, ease: 'none', scrollTrigger: st });
      gsap.fromTo(o2, { x: 60, y: -50 }, { x: -48, y: 80, ease: 'none', scrollTrigger: st });
    });

    // Câu trích: từng chữ đậm dần theo nhịp cuộn.
    gsap.fromTo(quoteWords, { opacity: 0.14 }, { opacity: 1, stagger: 0.12, ease: 'none', scrollTrigger: { trigger: '.quote', start: 'top 82%', end: 'bottom 52%', scrub: true } });

    // Thanh tiến độ trên cùng.
    gsap.to('.progress i', { scaleX: 1, ease: 'none', scrollTrigger: { start: 0, end: 'max', scrub: true } });

    // Thanh nổi: hiện sau phần hero, đếm chương theo vị trí cuộn.
    gsap.to('#pill', {
      autoAlpha: 1, y: 0, duration: 0.8, ease: 'expo.out',
      scrollTrigger: { trigger: '.intro', start: 'top 88%', toggleActions: 'play none none reverse' },
    });
    $$('[data-chapter]').forEach((sec) => {
      ScrollTrigger.create({
        trigger: sec, start: 'top 58%', end: 'bottom 58%',
        onToggle: (self) => { if (self.isActive) setNum(sec.dataset.chapter); },
      });
    });

    // Logo chuyển sang chữ sáng khi nền tối (thẻ điện ảnh mở rộng, chân trang).
    ScrollTrigger.create({
      trigger: '.cine', start: () => `top+=${Math.round(innerHeight * 0.3)} top`, end: 'bottom bottom',
      onToggle: (s) => body.classList.toggle('on-dark', s.isActive),
    });
    ScrollTrigger.create({
      trigger: '.foot', start: 'top 70px', end: 'bottom top',
      onToggle: (s) => body.classList.toggle('on-dark', s.isActive),
    });

    // Tính lại vị trí sau khi font và ảnh tải xong.
    const refresh = () => ScrollTrigger.refresh();
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(refresh);
    addEventListener('load', refresh);
    let rt = 0;
    addEventListener('resize', () => { clearTimeout(rt); rt = setTimeout(refresh, 200); });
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
