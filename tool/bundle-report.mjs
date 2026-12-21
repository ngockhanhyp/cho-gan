#!/usr/bin/env node
// Summarises a dart2js --dump-info file: bytes per package and per app file.
import { readFileSync, appendFileSync } from 'node:fs';

const info = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const libs = Object.values(info.elements?.library || {});
const units = new Map();
for (const u of info.outputUnits || []) { units.set(String(u.id), u.name); units.set(String(u.id).split('/').pop(), u.name); }
const group = (uri = '') => {
  let m = uri.match(/^package:([^/]+)/) || uri.match(/\.pub-cache\/hosted\/[^/]+\/([^/]+?)-\d[^/]*\//) || uri.match(/\/packages\/([^/]+)\/lib\//);
  if (m) return m[1];
  if (uri.startsWith('dart:')) return 'dart:' + uri.slice(5).split('/')[0];
  m = uri.match(/\/flutter\/lib\/src\/([^/]+)\//); if (m) return 'flutter/' + m[1];
  m = uri.match(/\/lib\/([^/]+\.dart)$/); if (m) return 'app/' + m[1];
  return uri.slice(-50);
};
const total = new Map();
for (const l of libs) {
  const g = group(l.canonicalUri);
  total.set(g, (total.get(g) || 0) + (l.size || 0));
}
const kb = (b) => Math.round(b / 1024) + ' KB';
const rows = [...total].sort((a, b) => b[1] - a[1]);
const all = rows.reduce((a, [, v]) => a + v, 0);
const top = rows.slice(0, 45).map(([k, v]) => `${kb(v)} ${k}`).join('\n');
const app = rows.filter(([k]) => k.startsWith('app/')).slice(0, 30).map(([k, v]) => `${kb(v)} ${k}`).join('\n');
console.log(`libraries total ${kb(all)}\n${top}\n\nsample uris: ${libs.slice(0, 5).map((l) => l.canonicalUri).join(' | ')}`);
const esc = (t) => t.replace(/%/g, '%25').replace(/\n/g, '%0A');
console.log(`::notice title=bundle by package (all units ${kb(all)})::${esc(top.slice(0, 3900))}`);
console.log(`::notice title=bundle app files::${esc(app.slice(0, 3900))}`);
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, '```\n' + top + '\n\n' + app + '\n```\n');
