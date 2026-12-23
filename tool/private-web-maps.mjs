import assert from 'node:assert/strict';
import {mkdirSync, readFileSync, readdirSync, unlinkSync, writeFileSync} from 'node:fs';
import {join, resolve, sep} from 'node:path';

const web = 'build/web';
const out = join(process.env.RUNNER_TEMP, 'passy-maps');
mkdirSync(out);
const lib = resolve('lib') + sep;
let appSources = 0;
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
  assert(map.version === 3 && Array.isArray(map.sources) && typeof map.mappings === 'string');
  const mapped = map.mappings.length > 0 && map.sources.length > 0;
  assert(mapped || name !== main, 'Missing main mappings');
  // Supply source context only for tracked application paths under lib.
  map.sourcesContent = map.sources.map((source, i) => {
    // dart2js resolves from .dart_tool/flutter_build/<hash>, not build/web.
    const relative = source.replace(/^package:cho_gan\//, 'lib/')
      .replace(/^(?:\.\.\/)+(?=lib\/)/, '');
    const path = resolve(relative);
    if (relative.startsWith('lib/') && path.startsWith(lib) && path.endsWith('.dart')) {
      appSources++;
      return readFileSync(path, 'utf8');
    }
    return map.sourcesContent?.[i] ?? null;
  });
  map.file = name;
  const js = readFileSync(join(web, name), 'utf8')
    .replace(/^\/\/[#@] sourceMappingURL=.*$/gm, '');
  if (mapped) {
    writeFileSync(join(out, name), js + '\n//# sourceMappingURL=' + mapName + '\n');
    writeFileSync(join(out, mapName), JSON.stringify(map));
  } else {
    console.log('No mapped Dart frames in deferred stub', name);
  }
  writeFileSync(join(web, name), js);
  unlinkSync(path);
}
assert(appSources > 0, 'Missing Passy source context');
assert(!readdirSync(web).some(name => /^main.*\.map$/.test(name)));
console.log('Separated private Flutter maps:', readdirSync(out).length / 2);
