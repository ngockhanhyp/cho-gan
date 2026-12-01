#!/usr/bin/env node
// Builds plain HTML pages that search engines can read, next to the Flutter web build.
// The Flutter app draws its content with JavaScript, so crawlers see almost nothing in it.
// These pages show the same public listings as text and link into the app.
//
// Usage: node tool/seo/build-seo-pages.mjs --out build/web --site https://passy.id.vn/ [--noindex]
//   --noindex  for the /test/ preview: every page gets noindex and no sitemap is written.
//   --fixture <file.json>  use saved listings instead of calling Supabase (for offline checks).

import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = join(HERE, '..', '..');

function arg(name, fallback) {
  const i = process.argv.indexOf(name);
  return i > 0 ? process.argv[i + 1] : fallback;
}
const OUT = arg('--out', 'build/web');
const SITE = arg('--site', 'https://passy.id.vn/').replace(/\/?$/, '/');
const NOINDEX = process.argv.includes('--noindex');
const FIXTURE = arg('--fixture', null);

// Public project configuration from lib/supabase_config.dart (not a server credential).
const config = readFileSync(join(REPO, 'lib', 'supabase_config.dart'), 'utf8');
const SUPABASE_URL = config.match(/passySupabaseUrl\s*=\s*'([^']+)'/)[1];
const SUPABASE_KEY = config.match(/passySupabasePublishableKey\s*=\s*'([^']+)'/)[1];

// ---------- helpers ----------
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const slug = (s) => String(s).normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[đĐ]/g, 'd')
  .toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 70) || 'mon-do';
const vnd = (n) => new Intl.NumberFormat('vi-VN').format(n) + ' ₫';
const priceText = (n) => (Number(n) === 0 ? 'Cho tặng' : vnd(n));
const clip = (s, n) => { s = String(s).replace(/\s+/g, ' ').trim(); return s.length <= n ? s : s.slice(0, n - 1).replace(/\s\S*$/, '') + '…'; };
const imageUrl = (p) => (!p ? null : /^https?:/.test(p) ? p : `${SUPABASE_URL}/storage/v1/object/public/listing-images/${p.split('/').map(encodeURIComponent).join('/')}`);
const appLink = (id) => `${SITE}#/listing/${id}`;
const write = (rel, html) => { const f = join(OUT, rel); mkdirSync(dirname(f), { recursive: true }); writeFileSync(f, html); };

// Ward name -> province, from lib/vietnam_areas.dart, for areas saved without a province ("Cầu Giấy").
const provinceOfWard = new Map();
{
  const src = readFileSync(join(REPO, 'lib', 'vietnam_areas.dart'), 'utf8');
  let current = null;
  for (const line of src.split('\n')) {
    const p = line.match(/^\s*"([^"]+)":\s*\{/);
    if (p) { current = p[1]; continue; }
    const w = line.match(/^\s*\d+:\s*"([^"]+)"/);
    if (w && current) {
      const bare = w[1].replace(/^(Phường|Xã|Đặc khu|Thị trấn)\s+/, '');
      if (!provinceOfWard.has(bare)) provinceOfWard.set(bare, current);
    }
  }
}
const shortProvince = (p) => p.replace(/^(Thành phố|Tỉnh)\s+/, '');
function provinceOf(area) {
  const m = String(area).match(/·\s*((?:Thành phố|Tỉnh)\s+.+)$/);
  if (m) return shortProvince(m[1].trim());
  const ward = String(area).split('·')[0].trim().replace(/^(Phường|Xã|Đặc khu|Thị trấn)\s+/, '');
  const p = provinceOfWard.get(ward);
  return p ? shortProvince(p) : null;
}
const wardOf = (area) => String(area).split('·')[0].trim();

// A listing is worth indexing when it reads like a real item, not a test post.
const looksReal = (l) => !/\b(test|thử nghiệm|demo)\b/i.test(`${l.title} ${l.description}`) && String(l.description).trim().length >= 15;

// ---------- data ----------
async function loadListings() {
  if (FIXTURE) return JSON.parse(readFileSync(FIXTURE, 'utf8'));
  const rows = [];
  const page = 500;
  for (let from = 0; ; from += page) {
    const url = `${SUPABASE_URL}/rest/v1/listings?select=id,title,description,price,category,area,image_path,additional_image_paths,status,created_at,handled_by_passy&status=in.(available,reserved)&order=created_at.desc`;
    const res = await fetch(url, { headers: { apikey: SUPABASE_KEY, Range: `${from}-${from + page - 1}` } });
    if (!res.ok) throw new Error(`Supabase ${res.status}: ${await res.text()}`);
    const batch = await res.json();
    rows.push(...batch);
    if (batch.length < page) break;
  }
  return rows;
}

// ---------- page shell ----------
const CSS_HREF = `${SITE}seo/passy-seo.css`;
function page({ path, title, description, image, body, jsonld = [], type = 'website' }) {
  const url = SITE + path;
  const ld = jsonld.map((o) => `<script type="application/ld+json">${JSON.stringify(o).replace(/</g, '\\u003c')}</script>`).join('\n  ');
  return `<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${esc(title)}</title>
  <meta name="description" content="${esc(description)}">
  <meta name="robots" content="${NOINDEX ? 'noindex, nofollow' : 'index, follow, max-image-preview:large'}">
  <link rel="canonical" href="${esc(url)}">
  <meta name="theme-color" content="#ff6f32">
  <link rel="icon" type="image/png" href="${SITE}favicon.png">
  <meta property="og:type" content="${type}">
  <meta property="og:site_name" content="Passy">
  <meta property="og:locale" content="vi_VN">
  <meta property="og:title" content="${esc(title)}">
  <meta property="og:description" content="${esc(description)}">
  <meta property="og:url" content="${esc(url)}">
  <meta property="og:image" content="${esc(image || SITE + 'icons/Icon-512.png')}">
  <meta name="twitter:card" content="${image ? 'summary_large_image' : 'summary'}">
  <link rel="stylesheet" href="${CSS_HREF}">
  ${ld}
</head>
<body>
  <header class="top">
    <a class="brand" href="${SITE}"><img src="${SITE}icons/Icon-192.png" alt="" width="32" height="32">Passy</a>
    <nav><a href="${SITE}do-cu/">Đồ cũ</a><a href="${SITE}ky-gui-do-cu/">Ký gửi</a><a class="cta" href="${SITE}">Mở Passy</a></nav>
  </header>
  <main>
${body}
  </main>
  <footer>
    <p><strong>Passy</strong> · Mua bán đồ cũ gần bạn, miễn phí.</p>
    <p><a href="${SITE}story.html">Câu chuyện Passy</a> · <a href="${SITE}privacy.html">Chính sách riêng tư</a> · <a href="${SITE}terms.html">Điều khoản</a></p>
  </footer>
</body>
</html>
`;
}
const crumbs = (items) => `<nav class="crumbs" aria-label="Đường dẫn">${items.map(([href, label], i) => (i < items.length - 1 ? `<a href="${SITE}${href}">${esc(label)}</a> › ` : `<span>${esc(label)}</span>`)).join('')}</nav>`;
const crumbsLd = (items) => ({ '@context': 'https://schema.org', '@type': 'BreadcrumbList', itemListElement: items.map(([href, label], i) => ({ '@type': 'ListItem', position: i + 1, name: label, item: SITE + href })) });

function card(l) {
  const img = imageUrl(l.image_path);
  return `<li class="card"><a href="${SITE}${l.path}">
      ${img ? `<img src="${esc(img)}" alt="${esc(l.title)}" loading="lazy" width="300" height="300">` : '<div class="noimg"></div>'}
      <span class="t">${esc(l.title)}</span>
      <span class="p">${esc(priceText(l.price))}${l.status === 'reserved' ? ' <em>· Đang giữ</em>' : ''}</span>
      <span class="a">${esc(wardOf(l.area))}</span>
    </a></li>`;
}
const grid = (list) => `<ul class="grid">\n    ${list.map(card).join('\n    ')}\n  </ul>`;

// ---------- pages ----------
function itemPage(l) {
  const imgs = [l.image_path, ...(l.additional_image_paths || [])].filter(Boolean).map(imageUrl);
  const prov = l.province;
  const trail = [['', 'Passy'], ['do-cu/', 'Đồ cũ']];
  if (prov) trail.push([`khu-vuc/${slug(prov)}/`, prov]);
  trail.push([`danh-muc/${slug(l.category)}/`, l.category], [l.path, l.title]);
  const place = prov ? `${wardOf(l.area)}, ${prov}` : wardOf(l.area);
  const desc = clip(`${l.title} – ${priceText(l.price)}, ${place}. ${l.description}`, 158);
  const product = {
    '@context': 'https://schema.org', '@type': 'Product', name: l.title, description: clip(l.description, 500),
    image: imgs, category: l.category, sku: l.id,
    offers: {
      '@type': 'Offer', url: SITE + l.path, priceCurrency: 'VND', price: Number(l.price),
      availability: l.status === 'available' ? 'https://schema.org/InStock' : 'https://schema.org/LimitedAvailability',
      itemCondition: 'https://schema.org/UsedCondition',
      areaServed: place,
    },
  };
  const body = `  ${crumbs(trail)}
  <article class="item">
    <div class="gallery">${imgs.map((u, i) => `<img src="${esc(u)}" alt="${esc(l.title)}${i ? ` – ảnh ${i + 1}` : ''}" ${i ? 'loading="lazy"' : ''}>`).join('')}</div>
    <div class="info">
      <p class="cat">${esc(l.category)}${l.handled_by_passy ? ' · <span class="badge">Passy bán hộ</span>' : ''}</p>
      <h1>${esc(l.title)}</h1>
      <p class="price">${esc(priceText(l.price))}${l.status === 'reserved' ? ' <em>· Đang có người giữ</em>' : ''}</p>
      <p class="where">📍 ${esc(place)}</p>
      <a class="btn" href="${esc(appLink(l.id))}">Nhắn người bán trên Passy</a>
      <div class="desc">${esc(l.description).replace(/\n/g, '<br>')}</div>
      <p class="muted">Đăng ngày ${new Date(l.created_at).toLocaleDateString('vi-VN', { timeZone: 'Asia/Ho_Chi_Minh' })}</p>
    </div>
  </article>
  ${l.related.length ? `<h2>Món khác cùng loại</h2>\n  ${grid(l.related)}` : ''}`;
  return page({ path: l.path, title: `${l.title} – ${priceText(l.price)} | Passy ${prov || ''}`.trim(), description: desc, image: imgs[0], body, jsonld: [product, crumbsLd(trail)], type: 'product' });
}

function listPage({ path, h1, intro, title, description, list, trail, links = '' }) {
  const body = `  ${crumbs(trail)}
  <h1>${esc(h1)}</h1>
  <p class="lead">${intro}</p>
  ${links}
  ${list.length ? grid(list) : '<p class="muted">Chưa có món nào. Hãy là người đầu tiên đăng đồ trên Passy.</p>'}
  <section class="cta-box"><h2>Có đồ không dùng nữa?</h2><p>Đăng bán miễn phí trên Passy, hoặc gửi để Passy bán hộ.</p><a class="btn" href="${SITE}">Đăng đồ miễn phí</a> <a class="btn ghost" href="${SITE}ky-gui-do-cu/">Gửi Passy bán hộ</a></section>`;
  const itemList = { '@context': 'https://schema.org', '@type': 'ItemList', itemListElement: list.slice(0, 50).map((l, i) => ({ '@type': 'ListItem', position: i + 1, url: SITE + l.path, name: l.title })) };
  return page({ path, title, description, image: imageUrl(list[0]?.image_path), body, jsonld: [itemList, crumbsLd(trail)] });
}

function consignPage() {
  const path = 'ky-gui-do-cu/';
  const trail = [['', 'Passy'], [path, 'Ký gửi đồ cũ']];
  const faq = [
    ['Passy nhận ký gửi những món gì?', 'Ưu tiên quần áo nữ, túi, giày, phụ kiện còn tốt. Các món khác như đồ gia dụng, đồ em bé, sách cũng được xem xét. Bạn nên giặt sạch và chụp rõ cả vết lỗi nếu có.'],
    ['Phí ký gửi tính thế nào?', 'Passy chỉ thu hoa hồng khi món đồ bán được. Món chưa bán được trả lại cho bạn, không mất phí ký gửi. Passy báo mức phí cụ thể để bạn đồng ý trước khi bàn giao.'],
    ['Tôi gửi đồ bằng cách nào?', 'Đăng ký trên trang ký gửi, gửi ảnh và giá mong muốn. Passy xem ảnh, chốt giá với bạn, rồi hẹn bạn mang đồ đến điểm tiếp nhận hoặc đến lấy tận nơi.'],
    ['Khi nào tôi nhận được tiền?', 'Passy đối soát từng món đã bán và chuyển tiền theo lịch đã thống nhất khi nhận đồ.'],
    ['Đồ của tôi được bán ở đâu?', 'Trưng bày tại điểm Passy và đăng bán online trên passy.id.vn, các nhóm Zalo và Facebook của Passy.'],
  ];
  const body = `  ${crumbs(trail)}
  <h1>Ký gửi đồ cũ tại Bắc Ninh – Passy bán hộ bạn</h1>
  <p class="lead">Tủ đồ còn nhiều món đẹp nhưng không còn mặc? Gửi cho Passy. Passy chụp ảnh, định giá cùng bạn, trưng bày và đăng bán online. Bạn chỉ trả hoa hồng khi món đồ đã bán được.</p>
  <a class="btn" href="${SITE}ky-gui-dem-mua/">Đăng ký ký gửi</a>
  <ol class="steps">
    <li><strong>Gửi ảnh và giá</strong><span>Chụp món đồ, ghi giá mong muốn. Không cần đến tận nơi.</span></li>
    <li><strong>Chốt giá cùng Passy</strong><span>Passy xem tình trạng và báo giá, phí để bạn đồng ý.</span></li>
    <li><strong>Passy trưng bày và đăng bán</strong><span>Tại điểm Passy và online, đến đúng người đang cần.</span></li>
    <li><strong>Nhận tiền khi bán được</strong><span>Món chưa bán được trả lại, không mất phí ký gửi.</span></li>
  </ol>
  <h2>Câu hỏi thường gặp</h2>
  <dl class="faq">${faq.map(([q, a]) => `<dt>${esc(q)}</dt><dd>${esc(a)}</dd>`).join('')}</dl>
  <section class="cta-box"><h2>Muốn tự bán?</h2><p>Đăng đồ miễn phí trên Passy, người mua gần bạn sẽ nhắn trực tiếp.</p><a class="btn" href="${SITE}">Đăng đồ miễn phí</a> <a class="btn ghost" href="${SITE}do-cu/">Xem đồ đang bán</a></section>`;
  const ld = [
    { '@context': 'https://schema.org', '@type': 'Service', name: 'Ký gửi đồ cũ Passy', serviceType: 'Ký gửi, bán hộ đồ cũ', areaServed: ['Bắc Ninh', 'Hà Nội'], provider: { '@type': 'Organization', name: 'Passy', url: SITE }, url: SITE + path },
    { '@context': 'https://schema.org', '@type': 'FAQPage', mainEntity: faq.map(([q, a]) => ({ '@type': 'Question', name: q, acceptedAnswer: { '@type': 'Answer', text: a } })) },
    crumbsLd(trail),
  ];
  return page({ path, title: 'Ký gửi đồ cũ Bắc Ninh – Passy bán hộ, chỉ trả phí khi bán được', description: 'Ký gửi quần áo, túi, giày, đồ cũ tại Bắc Ninh. Passy định giá, trưng bày và bán online giúp bạn. Chưa bán được trả lại, không mất phí.', body, jsonld: ld });
}

// ---------- main ----------
const all = (await loadListings()).filter(looksReal);
for (const l of all) { l.province = provinceOf(l.area); l.path = `do/${slug(l.title)}-${l.id.slice(0, 8)}/`; }
const byCat = Map.groupBy ? Map.groupBy(all, (l) => l.category) : all.reduce((m, l) => m.set(l.category, [...(m.get(l.category) || []), l]), new Map());
const byProv = all.reduce((m, l) => (l.province ? m.set(l.province, [...(m.get(l.province) || []), l]) : m), new Map());
for (const l of all) l.related = (byCat.get(l.category) || []).filter((o) => o !== l).slice(0, 8);

const urls = [{ path: '', priority: '1.0' }];
for (const l of all) { write(join(l.path, 'index.html'), itemPage(l)); urls.push({ path: l.path, lastmod: l.created_at, priority: '0.6' }); }

const provLinks = (base = '') => `<p class="chips">${[...byProv.keys()].sort().map((p) => `<a href="${SITE}khu-vuc/${slug(p)}/${base}">${esc(p)}</a>`).join('')}</p>`;
const catLinks = (prefix) => `<p class="chips">${[...byCat.keys()].sort((a, b) => a.localeCompare(b, 'vi')).map((c) => `<a href="${SITE}${prefix}${slug(c)}/">${esc(c)}</a>`).join('')}</p>`;

write('do-cu/index.html', listPage({
  path: 'do-cu/', trail: [['', 'Passy'], ['do-cu/', 'Đồ cũ']], list: all,
  h1: 'Đồ cũ đang bán trên Passy', title: 'Mua bán đồ cũ gần bạn – Bắc Ninh, Hà Nội | Passy',
  description: `${all.length} món đồ cũ đang bán: thời trang, gia dụng, nội thất, đồ em bé… Gặp người bán gần bạn, miễn phí trên Passy.`,
  intro: 'Đồ cũ còn tốt từ hàng xóm quanh bạn. Xem món, nhắn người bán, hẹn gặp trực tiếp. Hoàn toàn miễn phí.',
  links: provLinks() + catLinks('danh-muc/'),
}));
urls.push({ path: 'do-cu/', priority: '0.9' });

for (const [cat, list] of byCat) {
  const p = `danh-muc/${slug(cat)}/`;
  write(p + 'index.html', listPage({
    path: p, trail: [['', 'Passy'], ['do-cu/', 'Đồ cũ'], [p, cat]], list,
    h1: `${cat} cũ đang bán`, title: `${cat} cũ giá rẻ, gần bạn | Passy`,
    description: `${list.length} món ${cat.toLowerCase()} cũ đang bán trên Passy ở Bắc Ninh, Hà Nội. Nhắn người bán, hẹn gặp trực tiếp, miễn phí.`,
    intro: `Món ${esc(cat.toLowerCase())} đã qua sử dụng, còn tốt, đăng bởi người bán quanh bạn.`,
  }));
  urls.push({ path: p, priority: '0.7' });
}

for (const [prov, list] of byProv) {
  const p = `khu-vuc/${slug(prov)}/`;
  const cats = list.reduce((m, l) => m.set(l.category, [...(m.get(l.category) || []), l]), new Map());
  const sub = [...cats].filter(([, ls]) => ls.length >= 2);
  write(p + 'index.html', listPage({
    path: p, trail: [['', 'Passy'], ['do-cu/', 'Đồ cũ'], [p, prov]], list,
    h1: `Đồ cũ ${prov}`, title: `Mua bán đồ cũ ${prov} – thanh lý, pass đồ gần bạn | Passy`,
    description: `${list.length} món đồ cũ đang bán ở ${prov}: thời trang, gia dụng, nội thất… Gặp người bán gần bạn, miễn phí trên Passy.`,
    intro: `Đồ thanh lý, pass lại từ người dùng Passy ở ${esc(prov)}.`,
    links: sub.length ? `<p class="chips">${sub.map(([c]) => `<a href="${SITE}${p}${slug(c)}/">${esc(c)}</a>`).join('')}</p>` : '',
  }));
  urls.push({ path: p, priority: '0.8' });
  for (const [cat, ls] of sub) {
    const cp = `${p}${slug(cat)}/`;
    write(cp + 'index.html', listPage({
      path: cp, trail: [['', 'Passy'], ['do-cu/', 'Đồ cũ'], [p, prov], [cp, cat]], list: ls,
      h1: `${cat} cũ ${prov}`, title: `${cat} cũ ${prov} | Passy`,
      description: `${ls.length} món ${cat.toLowerCase()} cũ đang bán ở ${prov}. Nhắn người bán gần bạn trên Passy, miễn phí.`,
      intro: `Món ${esc(cat.toLowerCase())} đã qua sử dụng ở ${esc(prov)}.`,
    }));
    urls.push({ path: cp, priority: '0.6' });
  }
}

write('ky-gui-do-cu/index.html', consignPage());
urls.push({ path: 'ky-gui-do-cu/', priority: '0.9' }, { path: 'story.html', priority: '0.5' }, { path: 'privacy.html', priority: '0.2' }, { path: 'terms.html', priority: '0.2' });

mkdirSync(join(OUT, 'seo'), { recursive: true });
writeFileSync(join(OUT, 'seo', 'passy-seo.css'), readFileSync(join(HERE, 'passy-seo.css')));

// Home page: structured data plus plain links, so crawlers find the pages above.
const indexFile = join(OUT, 'index.html');
if (existsSync(indexFile)) {
  let html = readFileSync(indexFile, 'utf8');
  if (!html.includes('data-passy-seo')) {
    const ld = [
      { '@context': 'https://schema.org', '@type': 'WebSite', name: 'Passy', alternateName: ['Passy Bắc Ninh', 'passy.id.vn'], url: SITE, inLanguage: 'vi' },
      { '@context': 'https://schema.org', '@type': 'Organization', name: 'Passy', url: SITE, logo: SITE + 'icons/Icon-512.png', description: 'Chợ đồ cũ gần bạn, miễn phí, và dịch vụ ký gửi bán hộ tại Bắc Ninh.' },
    ];
    const head = `  <script type="application/ld+json" data-passy-seo>${JSON.stringify(ld).replace(/</g, '\\u003c')}</script>\n</head>`;
    const links = [['do-cu/', 'Đồ cũ đang bán'], ['ky-gui-do-cu/', 'Ký gửi đồ cũ'], ...[...byProv.keys()].map((p) => [`khu-vuc/${slug(p)}/`, `Đồ cũ ${p}`]), ...[...byCat.keys()].map((c) => [`danh-muc/${slug(c)}/`, c])];
    const nav = `  <nav class="passy-seo-links" aria-label="Danh mục Passy" style="position:absolute;left:-9999px;top:auto;width:1px;height:1px;overflow:hidden">${links.map(([h, t]) => `<a href="${SITE}${h}">${esc(t)}</a>`).join(' ')}</nav>\n</body>`;
    html = html.replace('</head>', head).replace('</body>', nav);
    writeFileSync(indexFile, html);
  }
}

if (!NOINDEX) {
  const today = new Date().toISOString().slice(0, 10);
  const xml = `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${urls.map((u) => `  <url><loc>${esc(SITE + u.path)}</loc><lastmod>${(u.lastmod || today).slice(0, 10)}</lastmod><priority>${u.priority}</priority></url>`).join('\n')}
</urlset>
`;
  writeFileSync(join(OUT, 'sitemap.xml'), xml);
}

console.log(`SEO pages: ${all.length} listings, ${byCat.size} categories, ${byProv.size} provinces, ${urls.length} sitemap URLs${NOINDEX ? ' (noindex, no sitemap)' : ''} -> ${OUT}`);
