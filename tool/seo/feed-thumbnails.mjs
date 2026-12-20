import { createHash } from 'node:crypto';
import { spawn } from 'node:child_process';
import { copyFile, mkdir, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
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

// Storage paths are never reused (each upload gets a new name), so a
// thumbnail made once for a path stays right. With a cache folder kept
// between deploys, only covers that are new since the last deploy are
// downloaded from Supabase. With offline set, nothing is downloaded: covers
// that are not cached yet keep their source image until the next full build.
async function readCache(cache) {
  if (!cache) return { files: new Set(), skipped: new Set() };
  await mkdir(cache, { recursive: true });
  let skipped = [];
  try {
    skipped = JSON.parse(await readFile(join(cache, 'skipped.json'), 'utf8'));
  } catch (_) {}
  return { files: new Set(await readdir(cache)), skipped: new Set(Array.isArray(skipped) ? skipped : []) };
}

export async function buildFeedThumbnails({ output, listings, storageOrigin, cache, offline = false }) {
  let resizeCover = convert;
  let dependencyFolder;
  const cached = await readCache(cache);
  if (offline && cached.files.size === 0) {
    // The very first deploy with a cache has nothing to reuse yet.
    console.log('Feed thumbnail cache is empty; building it once.');
    offline = false;
  }
  const keySet = new Set(listings
    .filter(listing => listing.status === 'available' || listing.status === 'reserved')
    .map(listing => listing.image_path)
    .filter(path => typeof path === 'string' &&
      /^[\w-]+\/[\w.-]+\.(?:jpg|jpeg|png|webp)$/i.test(path) &&
      !/-feed-v1\./.test(path)));
  const thumbName = path => createHash('sha256').update(path).digest('hex').slice(0, 24) + '.jpg';
  const needsDownload = [...keySet].slice(0, 200)
    .filter(path => !cached.files.has(thumbName(path)) && !cached.skipped.has(path));
  if (process.env.GITHUB_ACTIONS === 'true' && !offline && needsDownload.length > 0) {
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
  const manifest = {};
  const skipped = new Set();
  let downloaded = 0;
  let delivered = 0;
  let reused = 0;
  let firstFailure;
  const pending = [];
  for (const path of [...keySet].slice(0, 200)) {
    const name = thumbName(path);
    if (cached.files.has(name)) {
      await copyFile(join(cache, name), join(folder, name));
      manifest[path] = name;
      reused++;
    } else if (cached.skipped.has(path)) {
      skipped.add(path);
    } else if (!offline) {
      pending.push(path);
    }
  }

  await Promise.all(Array.from({ length: 5 }, async () => {
    for (let path = pending.shift(); path; path = pending.shift()) {
      try {
        const name = thumbName(path);
        const url = new URL('/storage/v1/object/public/listing-images/' +
          path.split('/').map(encodeURIComponent).join('/'), storageOrigin);
        const response = await fetch(url, { signal: AbortSignal.timeout(12000), redirect: 'error' });
        if (!response.ok) throw new Error(`Storage responded with ${response.status}`);
        const original = Buffer.from(await response.arrayBuffer());
        downloaded += original.length;
        // Covers too big to shrink, or already smaller than a thumbnail, are
        // remembered so the next deploy does not download them again.
        if (original.length > 6 * 1024 * 1024) { skipped.add(path); continue; }
        const thumb = await resizeCover(original);
        if (thumb.length === 0 || thumb.length >= original.length) { skipped.add(path); continue; }
        await writeFile(join(folder, name), thumb);
        if (cache) await writeFile(join(cache, name), thumb);
        manifest[path] = name;
        delivered += thumb.length;
      } catch (error) {
        firstFailure ??= error.message;
        // Listings without a successfully generated image keep their source cover.
      }
    }
  }));
  if (dependencyFolder) await rm(dependencyFolder, { recursive: true, force: true });
  await writeFile(join(folder, 'index.json'), JSON.stringify(manifest));
  if (cache) {
    // Keep only what the current listings use, so the cache stays small.
    const keep = new Set(Object.values(manifest));
    for (const file of await readdir(cache)) {
      if (file.endsWith('.jpg') && !keep.has(file)) await rm(join(cache, file), { force: true });
    }
    await writeFile(join(cache, 'skipped.json'), JSON.stringify([...skipped].filter(path => keySet.has(path))));
  }
  if (firstFailure) console.warn(`A feed thumbnail was skipped: ${firstFailure}`);
  console.log(`Feed thumbnails: ${Object.keys(manifest).length} (${reused} from cache), downloaded ${downloaded} bytes → ${delivered} bytes${offline ? ', offline' : ''}`);
}
