import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';
import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

function convert(input) {
  return new Promise((resolve, reject) => {
    const process = spawn('convert', [
      '-limit', 'thread', '1', '-limit', 'memory', '128MiB',
      '-limit', 'map', '192MiB', '-limit', 'area', '32MP', '-limit', 'disk', '0',
      '-[0]', '-auto-orient', '-thumbnail', '480x480^',
      '-gravity', 'center', '-extent', '480x480', '-background', 'white',
      '-alpha', 'remove', '-strip', '-quality', '76', 'jpg:-',
    ], { stdio: ['pipe', 'pipe', 'ignore'], timeout: 10000 });
    const chunks = [];
    process.stdout.on('data', chunk => chunks.push(chunk));
    process.stdin.on('error', () => {});
    process.on('error', reject);
    process.on('close', code => code === 0
      ? resolve(Buffer.concat(chunks))
      : reject(new Error('Unable to resize cover')));
    process.stdin.end(input);
  });
}

export async function buildFeedThumbnails({ output, listings, storageOrigin }) {
  const folder = join(output, 'feed-thumbnails');
  await mkdir(folder, { recursive: true });
  const keys = new Set(listings
    .filter(listing => listing.status === 'available' || listing.status === 'reserved')
    .map(listing => listing.image_path)
    .filter(path => typeof path === 'string' &&
      /^[\w-]+\/[\w.-]+\.(?:jpg|jpeg|png|webp)$/i.test(path) &&
      !/-feed-v1\./.test(path)));
  const pending = [...keys].slice(0, 200);
  const manifest = {};
  let downloaded = 0;
  let delivered = 0;

  await Promise.all(Array.from({ length: 5 }, async () => {
    for (let path = pending.shift(); path; path = pending.shift()) {
      try {
        const name = createHash('sha256').update(path).digest('hex').slice(0, 24) + '.jpg';
        const url = new URL('/storage/v1/object/public/listing-images/' +
          path.split('/').map(encodeURIComponent).join('/'), storageOrigin);
        const response = await fetch(url, { signal: AbortSignal.timeout(12000), redirect: 'error' });
        if (!response.ok) continue;
        const original = Buffer.from(await response.arrayBuffer());
        if (original.length > 6 * 1024 * 1024) continue;
        const thumb = await convert(original);
        if (thumb.length === 0 || thumb.length >= original.length) continue;
        await writeFile(join(folder, name), thumb);
        manifest[path] = name;
        downloaded += original.length;
        delivered += thumb.length;
      } catch (_) {
        // Listings without a successfully generated image keep their source cover.
      }
    }
  }));
  await writeFile(join(folder, 'index.json'), JSON.stringify(manifest));
  console.log(`Feed thumbnails: ${Object.keys(manifest).length}, ${downloaded} → ${delivered} bytes`);
}
