// One place where every photo a user adds to Passy is prepared for upload.
//
// People may pick any photo their browser can open: any size, JPG, PNG, WebP,
// GIF, BMP, AVIF, and HEIC on Safari. Passy then encodes it once, here:
// - the long edge is brought down to `edge` pixels (never enlarged);
// - WebP where the browser can write it (Chrome, Edge, Firefox, Android),
//   JPEG otherwise (Safari and iPhone cannot write WebP from a canvas);
// - drawing to a canvas drops EXIF data (camera, GPS position), and browsers
//   apply the EXIF rotation while drawing, so photos stay upright;
// - transparency is flattened onto white, as listing photos are shown on white.
//
// Used by the Flutter app (lib/listing_photo_web.dart) and by the static
// consignment pages under /ky-gui*, so both send the same small files.
(() => {
  const WEBP_QUALITY = 0.8;
  const JPEG_QUALITY = 0.82;
  // A detailed 1600 px photo can reach this size; above it we lower the
  // quality a little, which a phone screen does not show.
  const SOFT_LIMIT = 700 * 1024;
  const HARD_LIMIT = 4.5 * 1024 * 1024;
  // iPhone Safari refuses canvases above about 16.7 million pixels.
  const MAX_CANVAS_AREA = 16 * 1000 * 1000;

  let webpWritable;
  async function canWriteWebp() {
    if (webpWritable !== undefined) return webpWritable;
    const probe = document.createElement('canvas');
    probe.width = probe.height = 2;
    const blob = await new Promise(resolve => probe.toBlob(resolve, 'image/webp', 0.8));
    // Browsers that cannot write WebP silently return a PNG instead.
    webpWritable = !!blob && blob.type === 'image/webp';
    return webpWritable;
  }

  function toBlob(input) {
    if (input instanceof Blob) return input;
    return new Blob([input]);
  }

  async function decode(input) {
    const url = URL.createObjectURL(toBlob(input));
    const image = new Image();
    image.decoding = 'async';
    try {
      image.src = url;
      await image.decode();
      if (!image.naturalWidth || !image.naturalHeight) throw new Error('empty image');
      return {source: image, width: image.naturalWidth, height: image.naturalHeight,
        release: () => URL.revokeObjectURL(url)};
    } catch (error) {
      URL.revokeObjectURL(url);
      throw error;
    }
  }

  function canvasOf(width, height) {
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(width));
    canvas.height = Math.max(1, Math.round(height));
    const context = canvas.getContext('2d', {alpha: false});
    context.imageSmoothingEnabled = true;
    context.imageSmoothingQuality = 'high';
    context.fillStyle = '#fff';
    context.fillRect(0, 0, canvas.width, canvas.height);
    return [canvas, context];
  }

  // Shrinks in halves before the last step. One big jump (4000 px to 1600 px)
  // looks grainy in browsers that ignore imageSmoothingQuality.
  function draw(source, sx, sy, sw, sh, width, height) {
    let current = source, cx = sx, cy = sy, cw = sw, ch = sh;
    while (cw / 2 >= width && ch / 2 >= height && (cw / 2) * (ch / 2) <= MAX_CANVAS_AREA) {
      const [step, context] = canvasOf(cw / 2, ch / 2);
      context.drawImage(current, cx, cy, cw, ch, 0, 0, step.width, step.height);
      current = step;
      cx = 0; cy = 0; cw = step.width; ch = step.height;
    }
    const [canvas, context] = canvasOf(width, height);
    context.drawImage(current, cx, cy, cw, ch, 0, 0, canvas.width, canvas.height);
    return canvas;
  }

  async function encodeCanvas(canvas, {quality, jpeg = false} = {}) {
    const webp = !jpeg && await canWriteWebp();
    const type = webp ? 'image/webp' : 'image/jpeg';
    let level = quality ?? (webp ? WEBP_QUALITY : JPEG_QUALITY);
    let blob = await new Promise(resolve => canvas.toBlob(resolve, type, level));
    while (blob && blob.size > SOFT_LIMIT && level > 0.62) {
      level = Math.round((level - 0.08) * 100) / 100;
      blob = await new Promise(resolve => canvas.toBlob(resolve, type, level));
    }
    if (!blob || blob.type !== type) throw new Error('encode failed');
    return blob;
  }

  // Draws `source` (an image, video frame or canvas of width x height) so its
  // long edge is at most `edge`, or as a centred square of `edge` when square.
  async function encodeSource(source, width, height, {edge = 1600, square = false, quality, jpeg = false} = {}) {
    let sx = 0, sy = 0, sw = width, sh = height, outW, outH;
    if (square) {
      const side = Math.min(width, height);
      sx = (width - side) / 2;
      sy = (height - side) / 2;
      sw = sh = side;
      outW = outH = Math.min(edge, side);
    } else {
      const scale = Math.min(1, edge / Math.max(width, height));
      outW = width * scale;
      outH = height * scale;
    }
    let canvas = draw(source, sx, sy, sw, sh, outW, outH);
    let blob = await encodeCanvas(canvas, {quality, jpeg});
    // Practically never happens, but storage refuses files over 5 MB.
    while (blob.size > HARD_LIMIT && canvas.width > 640) {
      canvas = draw(canvas, 0, 0, canvas.width, canvas.height, canvas.width * 0.75, canvas.height * 0.75);
      blob = await encodeCanvas(canvas, {quality, jpeg});
    }
    return {blob, type: blob.type, width: canvas.width, height: canvas.height};
  }

  async function prepare(input, options = {}) {
    const image = await decode(input);
    try {
      return await encodeSource(image.source, image.width, image.height, options);
    } finally {
      image.release();
    }
  }

  // iPhone photos that Safari is not the one opening (for example a HEIC file
  // copied to a computer) cannot be decoded by Chrome or Firefox.
  function looksLikeHeic(bytes) {
    if (!bytes || bytes.length < 12) return false;
    const brand = String.fromCharCode(...bytes.slice(8, 12));
    return bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70 &&
      ['heic', 'heix', 'hevc', 'heim', 'heis', 'hevm', 'hevs', 'mif1', 'msf1'].includes(brand);
  }

  async function headerOf(input) {
    const blob = toBlob(input);
    return new Uint8Array(await blob.slice(0, 16).arrayBuffer());
  }

  window.passyPhoto = {
    prepare,
    encodeSource,
    canWriteWebp,
    async isHeic(input) {
      return looksLikeHeic(await headerOf(input));
    },
  };

  // Flutter bridge: returns {type, bytes} or throws. Errors carry a short code
  // the app turns into a message: 'heic' or 'unreadable'. `jpeg` forces JPEG,
  // used for a listing's cover because some link previews (Zalo, LinkedIn)
  // may not show WebP.
  window.passyEncodePhoto = async (bytes, edge, square, jpeg) => {
    try {
      const result = await prepare(bytes, {edge, square, jpeg: !!jpeg});
      return {type: result.type, bytes: new Uint8Array(await result.blob.arrayBuffer())};
    } catch (_) {
      throw new Error(looksLikeHeic(bytes) ? 'heic' : 'unreadable');
    }
  };

  // Turns a captured canvas (camera, video poster) into final upload bytes.
  window.passyEncodeCanvas = async (canvas, edge) => {
    const result = await encodeSource(canvas, canvas.width, canvas.height, {edge});
    return {type: result.type, bytes: new Uint8Array(await result.blob.arrayBuffer())};
  };
})();
