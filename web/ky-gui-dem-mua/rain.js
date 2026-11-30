(() => {
  const scene = document.querySelector('.lamp');
  const photo = scene.querySelector('img');
  const canvas = scene.querySelector('canvas');
  const toggle = document.querySelector('.motion-toggle');
  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const { width, height } = canvas;

  // Coordinates refer to the original photograph scaled to 768 × 512.
  function makePatch(x, y, w, h, points, blur) {
    const tile = document.createElement('canvas');
    tile.width = w;
    tile.height = h;
    const paint = tile.getContext('2d');
    paint.filter = `blur(${blur}px)`;
    paint.beginPath();
    points.forEach(([px, py], index) => {
      if (index === 0) paint.moveTo(px, py);
      else paint.lineTo(px, py);
    });
    paint.closePath();
    paint.fill();
    paint.filter = 'none';
    paint.globalCompositeOperation = 'source-in';
    paint.drawImage(photo, x * 2, y * 2, w * 2, h * 2, 0, 0, w, h);
    return tile;
  }

  const drops = Array.from({length: 58}, () => ({
    x: 608 + Math.random() * 163,
    phase: Math.random(),
    speed: .09 + Math.random() * .27,
    length: 4 + Math.random() * 15,
    opacity: .08 + Math.random() * .26,
  }));

  let shade;
  let page;
  let animation = 0;
  let lastFrame = 0;
  let elapsed = 0;
  let visible = false;
  let paused = false;

  function sway(tile, x, y, hingeX, hingeY, angle) {
    ctx.save();
    ctx.translate(hingeX, hingeY);
    ctx.rotate(angle);
    ctx.drawImage(tile, x - hingeX, y - hingeY);
    ctx.restore();
  }

  function glow(x, y, radius, heightScale, opacity) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(1, heightScale);
    const fade = ctx.createRadialGradient(0, 0, 0, 0, 0, radius);
    fade.addColorStop(0, `rgba(255, 156, 54, ${opacity})`);
    fade.addColorStop(.48, `rgba(250, 136, 40, ${opacity * .44})`);
    fade.addColorStop(1, 'rgba(236, 104, 24, 0)');
    ctx.fillStyle = fade;
    ctx.fillRect(-radius, -radius, radius * 2, radius * 2);
    ctx.restore();
  }

  function render(t) {
    ctx.clearRect(0, 0, width, height);
    const wind = Math.sin(t * 1.38) * .65 + Math.sin(t * 2.17 + .8) * .35;
    sway(shade, 417, 144, 532, 285, wind * .016);
    sway(page, 322, 349, 438, 373, wind * .028);

    ctx.save();
    ctx.globalCompositeOperation = 'screen';
    const pulse = Math.sin(t * 2.15) * .05 + Math.sin(t * 3.87 + .7) * .037 +
      Math.sin(t * 7.31 + 2) * .017 + Math.sin(t * .87) * .035;
    glow(513, 233, 142, 1.02, .18 + pulse);
    glow(501, 396, 176, .25, .17 + pulse * .95);
    glow(405, 364, 107, .48, .085 + pulse * .48);
    ctx.restore();

    ctx.save();
    // The rain sits behind the two mullions and the foreground lampshade.
    ctx.beginPath();
    for (const polygon of [
      [[621, 0], [734, 0], [755, 160], [634, 149]],
      [[746, 0], [768, 0], [768, 159], [762, 159]],
      [[636, 163], [756, 173], [768, 288], [641, 271]],
      [[764, 174], [768, 174], [768, 218]],
    ]) {
      polygon.forEach(([x, y], index) => index ? ctx.lineTo(x, y) : ctx.moveTo(x, y));
      ctx.closePath();
    }
    ctx.clip();
    for (const drop of drops) {
      const progress = (drop.phase + t * drop.speed) % 1;
      const y = progress * 314 - 18;
      const x = drop.x + y * .08;
      const streak = ctx.createLinearGradient(x, y, x + 1.4, y + drop.length);
      streak.addColorStop(0, 'rgba(170, 215, 255, 0)');
      streak.addColorStop(1, `rgba(178, 223, 255, ${drop.opacity})`);
      ctx.strokeStyle = streak;
      ctx.lineWidth = .8;
      ctx.beginPath();
      ctx.moveTo(x, y);
      ctx.lineTo(x + 1.4, y + drop.length);
      ctx.stroke();
    }
    ctx.restore();
  }

  function tick(now) {
    if (!lastFrame || now - lastFrame >= 32) {
      if (lastFrame) elapsed += Math.min(now - lastFrame, 60) / 1000;
      lastFrame = now;
      render(elapsed);
    }
    animation = requestAnimationFrame(tick);
  }

  function sync() {
    toggle.hidden = motion.matches || !shade;
    const play = shade && visible && !paused && !motion.matches && !document.hidden;
    if (play && !animation) animation = requestAnimationFrame(tick);
    if (!play && animation) {
      cancelAnimationFrame(animation);
      animation = 0;
      lastFrame = 0;
    }
    if (motion.matches) ctx.clearRect(0, 0, width, height);
  }

  toggle.addEventListener('click', () => {
    paused = !paused;
    toggle.textContent = paused ? 'Tiếp tục chuyển động' : 'Tạm dừng chuyển động';
    sync();
  });
  motion.addEventListener('change', sync);
  document.addEventListener('visibilitychange', sync);
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    sync();
  }).observe(scene);

  photo.decode().then(() => {
    shade = makePatch(417, 144, 204, 147,
      [[16, 126], [52, 17], [75, 11], [138, 13], [163, 31], [193, 129], [155, 140], [69, 137]], 5);
    page = makePatch(322, 349, 145, 44,
      [[9, 13], [37, 8], [131, 16], [137, 23], [112, 30], [22, 27]], 3);
    sync();
  }).catch(() => { /* The photograph remains visible if decoding fails. */ });
})();
