import {mkdirSync, existsSync, readdirSync, readFileSync, writeFileSync, rmSync} from 'node:fs';
import {join} from 'node:path';
import assert from 'node:assert/strict';

const dir = 'build/web';
const read = f => readFileSync(join(dir, f), 'utf8');
const write = (f, data) => writeFileSync(join(dir, f), data);
const bundle = read('main.dart.js');
assert(bundle.includes('efhxwiqbbmtctwjzunpw'), 'Expected staging Supabase project');
assert(!bundle.includes('yfqvfkmbvaaujheiivuz'), 'Production project in web bundle');
for (const name of ['CNAME', 'sitemap.xml', '404.html']) rmSync(join(dir, name), {force:true});
for (const file of readdirSync(dir, {recursive:true})) {
  if (!/\.html$|^story-assets[\\/].*\.js$/.test(file)) continue;
  let body = read(file).replaceAll('https://passy.id.vn/', '/');
  if (file === 'index.html') {
    body = body.replace('content="index, follow"', 'content="noindex, nofollow"')
      .replace(/.*(?:rel="canonical"|zalo-platform-site-verification).*\n/g, '');
  }
  write(file, body);
}
// Staging skips the production thumbnail generator. Without an index the
// SPA fallback serves HTML to both the web and Android JSON readers.
const index = 'feed-thumbnails/index.json';
if (!existsSync(join(dir, index))) {
  mkdirSync(join(dir, 'feed-thumbnails'), {recursive: true});
  write(index, '{}');
}
write('robots.txt', 'User-agent: *\nDisallow: /\n');
write('_headers', '/*\n  X-Robots-Tag: noindex, nofollow\n  Cache-Control: no-cache\n  Referrer-Policy: strict-origin-when-cross-origin\n');
