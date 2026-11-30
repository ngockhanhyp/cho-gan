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

  const drops = Array.from({length: 108}, () => ({
    x: 608 + Math.random() * 163,
    phase: Math.random(),
    speed: .18 + Math.random() * .42,
    length: 7 + Math.random() * 24,
    opacity: .09 + Math.random() * .33,
  }));

  let backdrop;
  let curtain;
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

  function glow(x, y, radius, heightScale, opacity, color) {
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(1, heightScale);
    const fade = ctx.createRadialGradient(0, 0, 0, 0, 0, radius);
    fade.addColorStop(0, `rgba(${color}, ${opacity})`);
    fade.addColorStop(.48, `rgba(${color}, ${opacity * .6})`);
    fade.addColorStop(1, `rgba(${color}, 0)`);
    ctx.fillStyle = fade;
    ctx.fillRect(-radius, -radius, radius * 2, radius * 2);
    ctx.restore();
  }

  // Each dip has its own depth and length. Interpolate the rise and fall
  // instead of cutting between full brightness and darkness.
  const lightBeats = [
    [0, .88], [.65, .96], [1.08, .21], [1.52, .89],
    [2.2, .94], [2.63, .12], [3.03, .8], [3.45, .33],
    [4.05, .93], [5.08, .98], [5.67, .43], [6.15, .79],
    [6.58, .2], [7.34, .97], [8.4, .88],
  ];

  function lampLevel(t) {
    const phase = t % lightBeats.at(-1)[0];
    const end = lightBeats.findIndex(([time]) => time > phase);
    const [startTime, startLevel] = lightBeats[end - 1];
    const [endTime, endLevel] = lightBeats[end];
    const fraction = (phase - startTime) / (endTime - startTime);
    const smooth = fraction * fraction * (3 - 2 * fraction);
    return startLevel + (endLevel - startLevel) * smooth;
  }

  function render(t) {
    ctx.drawImage(backdrop, 0, 0);
    const gust = Math.max(0, Math.sin(t * 1.24 - .44)) ** 2;
    const wind = Math.sin(t * 1.72) * .3 + gust * .7;
    sway(curtain, 348, 0, 502, 8, -wind * .092);
    sway(shade, 397, 126, 530, 299, wind * .051);

    // The free end of the page catches the gust a beat after the curtain.
    const lift = Math.max(0, Math.sin((t - .18) * 1.24 - .44)) ** 3;
    sway(page, 304, 330, 444, 367, lift * .135);

    const pulse = lampLevel(t);
    ctx.save();
    ctx.globalCompositeOperation = 'multiply';
    const shadow = '34, 28, 37';
    glow(518, 224, 151, 1.15, (1 - pulse) * .65, shadow);
    glow(501, 398, 204, .40, (1 - pulse) * .69, shadow);
    glow(452, 180, 110, 1.48, (1 - pulse) * .41, shadow);
    ctx.globalCompositeOperation = 'screen';
    const amber = '247, 139, 48';
    glow(515 + wind * 5, 228, 153, 1.05, pulse * .46, amber);
    glow(505 + wind * 9, 402, 202, .36, pulse * .51, amber);
    glow(447, 174, 111, 1.44, pulse * .24, amber);
    glow(412, 365, 104, .46, pulse * .29, amber);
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
      const x = drop.x + y * .08 + wind * 5;
      const streak = ctx.createLinearGradient(x, y, x + 2.3, y + drop.length);
      streak.addColorStop(0, 'rgba(170, 215, 255, 0)');
      streak.addColorStop(1, `rgba(178, 223, 255, ${drop.opacity})`);
      ctx.strokeStyle = streak;
      ctx.lineWidth = .8;
      ctx.beginPath();
      ctx.moveTo(x, y);
      ctx.lineTo(x + 2.3, y + drop.length);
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
    backdrop = document.createElement('canvas');
    backdrop.width = width;
    backdrop.height = height;
    backdrop.getContext('2d').drawImage(photo, 0, 0, width, height);
    curtain = makePatch(348, 0, 259, 189,
      [[27, 2], [240, 2], [247, 100], [242, 147], [188, 145], [159, 158], [79, 182], [27, 167]], 12);
    // Include a margin of background so the old edges do not show through the sway.
    shade = makePatch(397, 126, 252, 182,
      [[16, 151], [58, 18], [154, 15], [211, 40], [235, 151], [218, 163], [47, 164]], 8);
    page = makePatch(304, 330, 166, 68,
      [[11, 28], [50, 14], [135, 18], [151, 35], [153, 47], [20, 49]], 5);
    sync();
  }).catch(() => { /* The photograph remains visible if decoding fails. */ });
})();
