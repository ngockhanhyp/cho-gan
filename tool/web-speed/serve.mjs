#!/usr/bin/env node
// Serves a Flutter web build under /test/ with gzip, the way GitHub Pages does,
// so first-load measurements compare builds on equal terms.
// Usage: node tool/web-speed/serve.mjs <build-dir> <port>
import { createServer } from 'node:http';
import { readFileSync, statSync } from 'node:fs';
import { extname, join, normalize } from 'node:path';
import { gzipSync } from 'node:zlib';

const [root, port = '8080'] = process.argv.slice(2);
const types = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.css': 'text/css', '.json': 'application/json', '.wasm': 'application/wasm',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp',
  '.svg': 'image/svg+xml', '.ttf': 'font/ttf', '.otf': 'font/otf', '.woff2': 'font/woff2',
  '.ico': 'image/x-icon', '.bin': 'application/octet-stream', '.frag': 'application/octet-stream',
};
const compressible = new Set(['.html', '.js', '.mjs', '.css', '.json', '.wasm', '.svg', '.ttf', '.otf', '.bin', '.frag']);
const gz = new Map();

function resolve(pathname) {
  let rel = decodeURIComponent(pathname.replace(/^\/test\/?/, ''));
  rel = normalize(rel).replace(/^(\.\.[/\\])+/, '');
  let file = join(root, rel);
  try {
    if (statSync(file).isDirectory()) file = join(file, 'index.html');
    statSync(file);
    return file;
  } catch (_) {
    return null;
  }
}

createServer((req, res) => {
  const url = new URL(req.url, 'http://local');
  if (!url.pathname.startsWith('/test/') && url.pathname !== '/test') {
    res.writeHead(302, { location: '/test/' }).end();
    return;
  }
  const file = resolve(url.pathname) ?? join(root, 'index.html');
  const ext = extname(file);
  const headers = { 'content-type': types[ext] || 'application/octet-stream', 'cache-control': 'max-age=600' };
  let body = readFileSync(file);
  if (compressible.has(ext) && /\bgzip\b/.test(req.headers['accept-encoding'] || '')) {
    if (!gz.has(file)) gz.set(file, gzipSync(body, { level: 6 }));
    body = gz.get(file);
    headers['content-encoding'] = 'gzip';
  }
  headers['content-length'] = body.length;
  res.writeHead(200, headers).end(body);
}).listen(Number(port), '127.0.0.1', () => console.log(`Serving ${root} at http://127.0.0.1:${port}/test/`));
