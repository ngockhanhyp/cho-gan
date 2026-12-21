#!/usr/bin/env node
// Summarises a dart2js --dump-info file: bytes per package in the first
// download (main.dart.js) and in each deferred part.
// Usage: node tool/web-speed/bundle-report.mjs build/web/main.dart.js.info.json
import { readFileSync, appendFileSync } from 'node:fs';

const info = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const units = new Map((info.outputUnits || []).map((u) => [u.id, u]));
const libs = Object.values(info.elements?.library || {});
const main = [...units.values()].find((u) => u.name === 'main' || !u.imports?.length) || {};
const group = (uri) => {
  if (!uri) return '?';
  if (uri.startsWith('package:')) return uri.split('/')[0];
  if (uri.startsWith('dart:')) return 'dart:' + uri.slice(5).split('/')[0].split('_')[0];
  const m = uri.match(/\/lib\/(.+)$/);
  return m ? 'app:' + m[1] : uri.slice(-40);
};
// Library sizes include their children; the unit of each child function/class tells where it lands.
const byGroup = new Map();
const kinds = ['function', 'class', 'field', 'constant', 'closure', 'typedef'];
const owner = new Map();
for (const l of libs) for (const c of l.children || []) owner.set(c, l);
for (const kind of kinds) {
  for (const e of Object.values(info.elements?.[kind] || {})) {
    let p = e.parent; let lib = null;
    for (let i = 0; i < 6 && p; i++) {
      const [k, id] = p.split('/');
      if (k === 'library') { lib = info.elements.library[id]; break; }
      p = info.elements[k]?.[id]?.parent;
    }
    if (!lib) continue;
    const unit = e.outputUnit ? units.get(e.outputUnit.split('/').pop())?.name ?? e.outputUnit : 'main';
    const key = `${unit === main.name ? 'main' : unit}|${group(lib.canonicalUri)}`;
    if (kind === 'function' || kind === 'field' || kind === 'constant') byGroup.set(key, (byGroup.get(key) || 0) + (e.size || 0));
  }
}
const rows = [...byGroup].sort((a, b) => b[1] - a[1]);
const kb = (b) => Math.round(b / 1024) + ' KB';
const unitLines = [...units.values()].map((u) => `${u.name} ${u.filename || ''} ${kb(u.size || 0)}`).join('\n');
const mainLines = rows.filter(([k]) => k.startsWith('main|')).slice(0, 40).map(([k, v]) => `${kb(v)} ${k.slice(5)}`).join('\n');
const text = `Output units:\n${unitLines}\n\nLargest in main.dart.js:\n${mainLines}`;
console.log(text);
const esc = (t) => t.replace(/%/g, '%25').replace(/\n/g, '%0A');
console.log(`::notice title=bundle units::${esc(unitLines.slice(0, 3800))}`);
console.log(`::notice title=bundle main by package::${esc(mainLines.slice(0, 3800))}`);
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, '```\n' + text + '\n```\n');
