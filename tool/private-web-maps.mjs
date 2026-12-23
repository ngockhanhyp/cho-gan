import assert from 'node:assert/strict';
import {mkdirSync, readFileSync, readdirSync, unlinkSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';

const web = 'build/web';
const out = join(process.env.RUNNER_TEMP, 'passy-maps');
mkdirSync(out);
const files = readdirSync(web);
const main = files.find(name => /^main(?:\.[a-f0-9]+)?\.dart\.js$/.test(name));
assert(main, 'Missing Flutter entry point');
const parts = files.filter(name => name === main ||
  (name.startsWith(main + '_') && name.endsWith('.part.js')));
for (const name of parts) {
  // The deploy workflow renames JS before upload, including deferred parts.
  const mapName = name + '.map';
  const original = name.replace(main, 'main.dart.js') + '.map';
  const path = join(web, files.includes(mapName) ? mapName : original);
  const map = JSON.parse(readFileSync(path, 'utf8'));
  assert(map.version === 3 && map.mappings.length && map.sources.length);
  map.file = name;
  const js = readFileSync(join(web, name), 'utf8')
    .replace(/^\/\/[#@] sourceMappingURL=.*$/gm, '');
  writeFileSync(join(out, name), js + '\n//# sourceMappingURL=' + mapName + '\n');
  writeFileSync(join(out, mapName), JSON.stringify(map));
  writeFileSync(join(web, name), js);
  unlinkSync(path);
}
assert(!readdirSync(web).some(name => /^main.*\.map$/.test(name)));
console.log('Separated private Flutter maps:', parts.length);
