#!/usr/bin/env node
// Measures a cold first visit to a Passy web page on a throttled phone profile
// (150 ms latency, 1.6 Mbit/s down, CPU 4x slower), several runs, median kept.
// Usage: node tool/web-speed/measure.mjs <label> <url> [runs]
// Needs PUPPETEER_DIR (a folder with puppeteer-core installed) and CHROME_PATH.
import { createRequire } from 'node:module';
import { appendFileSync } from 'node:fs';
import { join } from 'node:path';

const [label, url, runsArg = '3'] = process.argv.slice(2);
const require = createRequire(join(process.env.PUPPETEER_DIR, 'package.json'));
const puppeteer = require('puppeteer-core');
const runs = Number(runsArg);

const median = (xs) => {
  const v = xs.filter((x) => Number.isFinite(x)).sort((a, b) => a - b);
  return v.length ? v[Math.floor((v.length - 1) / 2)] : NaN;
};
const s = (ms) => (Number.isFinite(ms) ? (ms / 1000).toFixed(2) + ' s' : '—');
const kb = (b) => Math.round(b / 1024) + ' KB';

async function once() {
  const browser = await puppeteer.launch({
    executablePath: process.env.CHROME_PATH, headless: 'new',
    args: ['--no-sandbox', '--disable-dev-shm-usage'],
  });
  try {
    const page = await browser.newPage();
    await page.setViewport({ width: 412, height: 823, deviceScaleFactor: 2, isMobile: true, hasTouch: true });
    await page.setUserAgent('Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36');
    const cdp = await page.createCDPSession();
    await cdp.send('Network.enable');
    await cdp.send('Network.emulateNetworkConditions', {
      offline: false, latency: 150, downloadThroughput: 1.6e6 / 8, uploadThroughput: 750e3 / 8,
    });
    await cdp.send('Emulation.setCPUThrottlingRate', { rate: 4 });
    const reqs = new Map();
    let t0;
    cdp.on('Network.requestWillBeSent', (e) => {
      if (t0 === undefined) t0 = e.timestamp;
      if (!reqs.has(e.requestId)) reqs.set(e.requestId, { url: e.request.url, start: e.timestamp });
    });
    cdp.on('Network.loadingFinished', (e) => {
      const r = reqs.get(e.requestId);
      if (r) { r.end = e.timestamp; r.bytes = e.encodedDataLength; }
    });
    cdp.on('Network.loadingFailed', (e) => {
      const r = reqs.get(e.requestId);
      if (r) { r.end = e.timestamp; r.bytes = 0; r.failed = true; }
    });
    await page.evaluateOnNewDocument(() => {
      try { localStorage.setItem('passy.story.seen.v1', '1'); } catch (_) {}
      window.__speed = {};
      addEventListener('flutter-first-frame', () => { window.__speed.frame = performance.now(); }, { once: true });
      addEventListener('passy-feed-shown', () => { window.__speed.feed = performance.now(); }, { once: true });
      new PerformanceObserver((list) => {
        for (const e of list.getEntries()) window.__speed.lcp = e.startTime;
      }).observe({ type: 'largest-contentful-paint', buffered: true });
    });
    await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 90000 });
    const deadline = Date.now() + 90000;
    let frameSeenAt = 0;
    for (;;) {
      const st = await page.evaluate(() => window.__speed);
      if (st.frame && !frameSeenAt) frameSeenAt = Date.now();
      if (st.frame && (st.feed || Date.now() - frameSeenAt > 8000)) break;
      if (Date.now() > deadline) break;
      await new Promise((r) => setTimeout(r, 250));
    }
    const st = await page.evaluate(() => ({
      ...window.__speed,
      fcp: performance.getEntriesByName('first-contentful-paint')[0]?.startTime,
      cards: document.querySelectorAll('#passy-home-shell .card, #passy-seo-content .card, #passy-seo-content .item').length,
    }));
    const until = st.feed ?? st.frame ?? Infinity;
    const list = [...reqs.values()].map((r) => ({
      ...r, s: (r.start - t0) * 1000, e: r.end ? (r.end - t0) * 1000 : NaN,
    }));
    const before = list.filter((r) => Number.isFinite(r.e) && r.e <= until + 50);
    return {
      ...st,
      bytes: before.reduce((a, r) => a + (r.bytes || 0), 0),
      count: before.length,
      waterfall: list.sort((a, b) => a.s - b.s),
    };
  } finally {
    await browser.close();
  }
}

const results = [];
for (let i = 0; i < runs; i++) results.push(await once());
const m = (k) => median(results.map((r) => r[k]));
const summary = `FCP ${s(m('fcp'))} · LCP ${s(m('lcp'))} · Flutter frame ${s(m('frame'))} · feed ${s(m('feed'))} · ${kb(m('bytes'))} in ${m('count')} requests before ready · static cards ${m('cards')}`;
const last = results.at(-1);
const short = (u) => {
  try { const x = new URL(u); return (x.host.includes('127.0.0.1') || x.host === 'passy.id.vn' ? '' : x.host) + x.pathname.replace(/^\/test\//, '/').slice(-48); } catch (_) { return u.slice(0, 48); }
};
const fall = last.waterfall
  .filter((r) => !r.url.startsWith('data:'))
  .slice(0, 40)
  .map((r) => `${Math.round(r.s)}-${Number.isFinite(r.e) ? Math.round(r.e) : '?'}ms ${kb(r.bytes || 0)} ${short(r.url)}${r.failed ? ' FAILED' : ''}`)
  .join('\n');
console.log(`== ${label} ${url}\n${summary}\nruns: ${results.map((r) => `frame ${s(r.frame)} lcp ${s(r.lcp)}`).join(' | ')}\n${fall}`);
const esc = (t) => t.replace(/%/g, '%25').replace(/\r/g, '').replace(/\n/g, '%0A');
console.log(`::notice title=${label}::${esc(summary)}`);
console.log(`::notice title=${label} requests::${esc(fall.slice(0, 3800))}`);
if (process.env.GITHUB_STEP_SUMMARY) {
  appendFileSync(process.env.GITHUB_STEP_SUMMARY, `### ${label}\n${summary}\n\n\`\`\`\n${fall}\n\`\`\`\n`);
}
