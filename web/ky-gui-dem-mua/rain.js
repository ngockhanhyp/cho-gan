(() => {
  const scene = document.querySelector('.lamp');
  const photo = scene.querySelector('img');
  const canvas = scene.querySelector('canvas');
  const toggle = document.querySelector('.motion-toggle');
  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  // Keep the source pixels in the canvas, using half-size coordinates for the artwork.
  const scale = 2;
  const width = canvas.width / scale;
  const height = canvas.height / scale;
  ctx.scale(scale, scale);

  // Coordinates refer to the original photograph scaled to 768 × 512.
  function makePatch(x, y, w, h, points, blur) {
    const tile = document.createElement('canvas');
    tile.width = w * scale;
    tile.height = h * scale;
    const paint = tile.getContext('2d');
    paint.scale(scale, scale);
    paint.filter = `blur(${blur * scale}px)`;
    paint.beginPath();
    points.forEach(([px, py], index) => {
      if (index === 0) paint.moveTo(px, py);
      else paint.lineTo(px, py);
    });
    paint.closePath();
    paint.fill();
    paint.filter = 'none';
    paint.globalCompositeOperation = 'source-in';
    paint.drawImage(photo, x * scale, y * scale, w * scale, h * scale, 0, 0, w, h);
    return tile;
  }

  const drops = Array.from({length: 108}, () => ({
    x: 608 + Math.random() * 163,
    phase: Math.random(),
    speed: .18 + Math.random() * .42,
    length: 7 + Math.random() * 24,
    opacity: .09 + Math.random() * .33,
  }));

  let curtain;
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
    ctx.drawImage(tile, x - hingeX, y - hingeY, tile.width / scale, tile.height / scale);
    ctx.restore();
  }

  const curtainX = 404;
  const lampSilhouette = new Path2D(
    'M 480 151 Q 518 149 561 154 L 567 169 L 606 275 ' +
    'L 600 289 L 548 289 L 548 302 Q 566 311 568 336 ' +
    'L 560 399 L 484 399 L 476 336 Q 475 311 494 302 ' +
    'L 494 289 L 429 287 L 427 273 L 474 162 Z'
  );

  function drawCurtain(t, gust) {
    // Leave the attachment at the top still. Folds lower down react later
    // and travel farther as the gust moves through the cloth.
    const band = 4;
    const curtainWidth = curtain.width / scale;
    const curtainHeight = curtain.height / scale;
    for (let y = 0; y < curtainHeight; y += band) {
      const depth = (y + band / 2) / curtainHeight;
      const ripple = Math.sin(t * 3.25 - depth * 6);
      const drift = depth ** 1.5 * (gust * 15 + ripple * (2 + gust * 3));
      const rows = Math.min(band, curtainHeight - y);
      ctx.drawImage(curtain, 0, y * scale, curtain.width, rows * scale,
        curtainX + drift, y, curtainWidth, rows);
    }

    // Composite the original lamp above the moving cloth at fixed coordinates.
    ctx.save();
    ctx.clip(lampSilhouette);
    ctx.drawImage(photo, 0, 0, width, height);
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
    ctx.drawImage(photo, 0, 0, width, height);
    const gust = Math.max(0, Math.sin(t * 1.24 - .44)) ** 2;
    const wind = Math.sin(t * 1.72) * .3 + gust * .7;
    drawCurtain(t, gust);

    // The free end of the page catches the gust a beat after the curtain.
    const lift = Math.max(0, Math.sin((t - .18) * 1.24 - .44)) ** 3;
    sway(page, 304, 330, 444, 367, lift * .135);

    const pulse = lampLevel(t);
    ctx.save();
    ctx.globalCompositeOperation = 'multiply';
    const shadow = '34, 28, 37';
    glow(518, 224, 151, 1.15, (1 - pulse) * .49, shadow);
    glow(501, 398, 204, .40, (1 - pulse) * .53, shadow);
    glow(452, 180, 110, 1.48, (1 - pulse) * .30, shadow);
    ctx.globalCompositeOperation = 'screen';
    const amber = '247, 139, 48';
    glow(515, 228, 153, 1.05, pulse * .18, amber);
    glow(505 + wind * 9, 402, 202, .36, pulse * .23, amber);
    glow(447, 174, 111, 1.44, pulse * .10, amber);
    glow(412, 365, 104, .46, pulse * .12, amber);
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
    toggle.hidden = motion.matches || !page;
    const play = page && visible && !paused && !motion.matches && !document.hidden;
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
    const label = paused ? 'Bật chuyển động' : 'Tắt chuyển động';
    toggle.toggleAttribute('data-paused', paused);
    toggle.setAttribute('aria-pressed', String(paused));
    toggle.title = label;
    sync();
  });
  motion.addEventListener('change', sync);
  document.addEventListener('visibilitychange', sync);
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    sync();
  }).observe(scene);

  photo.decode().then(() => {
    curtain = makePatch(curtainX, 0, 163, 286,
      [[22, -12], [140, -12], [133, 139], [104, 146],
        [75, 151], [58, 175], [37, 246], [15, 271], [12, 164]], 8);
    page = makePatch(304, 330, 166, 68,
      [[11, 28], [50, 14], [135, 18], [151, 35], [153, 47], [20, 49]], 5);
    sync();
  }).catch(() => { /* The photograph remains visible if decoding fails. */ });
})();
