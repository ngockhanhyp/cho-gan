import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

function resize(input, command, args) {
  return new Promise((resolve, reject) => {
    const process = spawn(command, args, {
      stdio: ['pipe', 'pipe', 'ignore'], timeout: 10000,
    });
    const chunks = [];
    process.stdout.on('data', chunk => chunks.push(chunk));
    process.stdin.on('error', () => {});
    process.on('error', reject);
    process.on('close', code => code === 0
      ? resolve(Buffer.concat(chunks))
      : reject(new Error(`${command} exited with status ${code}`)));
    process.stdin.end(input);
  });
}

async function convert(input) {
  const args = [
    '-limit', 'thread', '1', '-limit', 'memory', '128MiB',
    '-limit', 'map', '192MiB', '-limit', 'area', '32MP', '-limit', 'disk', '0',
    '-[0]', '-auto-orient', '-thumbnail', '480x480^',
    '-gravity', 'center', '-extent', '480x480', '-background', 'white',
    '-alpha', 'remove', '-strip', '-quality', '76', 'jpg:-',
  ];
  try {
    return await resize(input, 'magick', args);
  } catch (_) {
    try {
      return await resize(input, 'convert', args);
    } catch (_) {
      return resize(input, 'ffmpeg', [
        '-v', 'error', '-filter_threads', '1', '-threads', '1',
        '-max_pixels', '32000000', '-i', 'pipe:0',
        '-vf', 'scale=480:480:force_original_aspect_ratio=increase,crop=480:480',
        '-frames:v', '1', '-threads', '1', '-map_metadata', '-1',
        '-c:v', 'mjpeg', '-q:v', '5', '-f', 'image2pipe', 'pipe:1',
      ]);
    }
  }
}

export async function buildFeedThumbnails({ output, listings, storageOrigin }) {
  let resizeCover = convert;
  let dependencyFolder;
  if (process.env.GITHUB_ACTIONS === 'true') {
    dependencyFolder = await mkdtemp(join(tmpdir(), 'passy-thumbnail-encoder-'));
    try {
      await resize(Buffer.alloc(0), 'npm', [
        'install', '--prefix', dependencyFolder, '--no-audit', '--no-fund',
        '--ignore-scripts', '--fetch-retries=0', 'sharp@0.34.5',
      ]);
      const sharp = createRequire(join(dependencyFolder, 'package.json'))('sharp');
      resizeCover = input => sharp(input, { limitInputPixels: 32000000 })
        .autoOrient().resize(480, 480, { fit: 'cover' }).flatten({ background: 'white' })
        .jpeg({ quality: 76 }).toBuffer();
    } catch (error) {
      console.warn(`Unable to load the staging image encoder: ${error.message}`);
    }
  }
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
  let firstFailure;

  await Promise.all(Array.from({ length: 5 }, async () => {
    for (let path = pending.shift(); path; path = pending.shift()) {
      try {
        const name = createHash('sha256').update(path).digest('hex').slice(0, 24) + '.jpg';
        const url = new URL('/storage/v1/object/public/listing-images/' +
          path.split('/').map(encodeURIComponent).join('/'), storageOrigin);
        const response = await fetch(url, { signal: AbortSignal.timeout(12000), redirect: 'error' });
        if (!response.ok) throw new Error(`Storage responded with ${response.status}`);
        const original = Buffer.from(await response.arrayBuffer());
        if (original.length > 6 * 1024 * 1024) continue;
        const thumb = await resizeCover(original);
        if (thumb.length === 0 || thumb.length >= original.length) continue;
        await writeFile(join(folder, name), thumb);
        manifest[path] = name;
        downloaded += original.length;
        delivered += thumb.length;
      } catch (error) {
        firstFailure ??= error.message;
        // Listings without a successfully generated image keep their source cover.
      }
    }
  }));
  if (dependencyFolder) await rm(dependencyFolder, { recursive: true, force: true });
  await writeFile(join(folder, 'index.json'), JSON.stringify(manifest));
  if (firstFailure) console.warn(`A feed thumbnail was skipped: ${firstFailure}`);
  console.log(`Feed thumbnails: ${Object.keys(manifest).length}, ${downloaded} → ${delivered} bytes`);
}
