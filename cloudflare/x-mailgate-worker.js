// Cloudflare Worker "mailgate-x" v1.8 - salinan mailgate-worker.js v1.8 untuk n8n di Hostinger
// <domain Worker mailgate-x>  ->  https://warm-lilac-999036.hostingersite.com/webhook/mailgate-dashboard*
// Satu-satunya perbedaan dari mailgate-worker.js: alamat n8n (konstanta N8N). Logika, PWA, dan logo sama.
// - Hanya halaman dashboard dan 3 API-nya yang diteruskan; path lain (editor n8n, form, webhook lain) -> 404.
// - v1.1 PWA: Worker melayani manifest, service worker, dan ikon "MG.", lalu melepas directive CSP `sandbox`
//   dari halaman dashboard. Aman karena halaman tampil di origin terpisah (mailgate.dikodeworks.my.id),
//   bukan di origin editor n8n (auto.dikodeworks.my.id); server n8n tetap memakai sandbox bawaan.
// - v1.2 OPEN TICKET publik (tanpa login):
//     GET  /open-ticket         -> halaman HTML5 responsif (disajikan langsung dari Worker, sumber: web/open-ticket.html)
//     POST /open-ticket/submit  -> diteruskan ke webhook form MailGate Core (mailgate-form-submit)
//   CORS terbuka untuk /open-ticket/submit agar halaman yang sama bisa dipasang di website perusahaan.
//   Hanya POST JSON yang diteruskan; validasi, cek customer & masa layanan tetap di MailGate Core.
// - v1.3 lampiran: batas kiriman /open-ticket/submit dinaikkan ke 15 MB (5 file x 5 MB, total 10 MB + base64);
//   halaman Open Ticket v1.1 (pilih / tarik file).
// - v1.4: halaman Open Ticket v1.2 (isian Customer ID wajib, dicek MailGate Core v2.8+). Logika Worker tidak berubah.
// - v1.5: halaman Open Ticket v1.3 + GET /open-ticket/departments -> webhook mailgate-form-departments (Core v2.10):
//   daftar Departement tujuan (nama saja), CORS terbuka, cache 60 detik.
// - v1.6: halaman Open Ticket v1.4 (istilah Partner) + GET /logo/<key> -> webhook mailgate-logo (Core v2.12):
//   logo Partner untuk signature HTML di email balasan partner (gambar publik, cache 1 hari; key acak 32 hex).
// - v1.7: halaman Open Ticket v1.5 (ID Pelanggan opsional; email customer terdaftar cukup). Logika Worker tidak berubah.
// - v1.8: halaman publik OPEN TICKET DIHAPUS: /open-ticket, /open-ticket/submit, /open-ticket/departments -> 404
//   (salinan halaman di Worker dihapus). Tiket customer dibuat lewat portal dashboard. Logo /logo/<key> tetap.
const N8N = 'https://warm-lilac-999036.hostingersite.com/webhook/';   // mailgate-x: n8n Hostinger
const ALLOWED = /^mailgate-dashboard(-api|-admin|-sim)?$/;
const VERSION = '1.8';
const LOGO = 'mailgate-logo';   // v1.6

const ICON_192 = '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';
const ICON_512 = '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Yui7h5KhGAO+fXHot0CKwEQgXwk0vHcogzS9FArVzcazf757efi30qCZisJuHUq9uemf44AIOCYIgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAPD9+A+/VJrd4ifB3wAAAABJRU5ErkJggg==';


const MANIFEST = {
  id: '/', name: 'MailGate by DikodeWorks', short_name: 'MailGate',
  description: 'MailGate Ticketing System - monitoring & management',
  start_url: '/', scope: '/', display: 'standalone', orientation: 'any',
  background_color: '#FAFAFA', theme_color: '#141414', lang: 'en',
  icons: [
    { src: '/pwa/icon-192.png', sizes: '192x192', type: 'image/png', purpose: 'any' },
    { src: '/pwa/icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'any' },
    { src: '/pwa/icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
  ],
};

// Service worker: hanya halaman dashboard (GET navigasi) yang disimpan untuk fallback offline.
// API (POST) tidak pernah di-cache; data selalu diambil langsung dari server.
const SW = `const CACHE = 'mailgate-pwa-v${VERSION}';
self.addEventListener('install', (e) => { self.skipWaiting(); e.waitUntil(caches.open(CACHE).then((c) => c.addAll(['/', '/pwa/icon-192.png', '/pwa/icon-512.png'])).catch(() => {})); });
self.addEventListener('activate', (e) => { e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== CACHE).map((k) => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== location.origin) return;
  if (req.mode === 'navigate') {
    e.respondWith(fetch(req).then((res) => { const cp = res.clone(); caches.open(CACHE).then((c) => c.put('/', cp)); return res; }).catch(() => caches.match('/')));
  } else if (url.pathname.startsWith('/pwa/')) {
    e.respondWith(caches.match(req).then((r) => r || fetch(req)));
  }
});`;

const png = (b64) => new Response(Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)), {
  headers: { 'Content-Type': 'image/png', 'Cache-Control': 'public, max-age=86400' } });

// buang hanya directive `sandbox` dari Content-Security-Policy n8n; directive lain dipertahankan
function withoutSandbox(res) {
  const h = new Headers(res.headers);
  for (const name of ['content-security-policy', 'content-security-policy-report-only']) {
    const v = h.get(name); if (!v) continue;
    const kept = v.split(';').map((d) => d.trim()).filter((d) => d && !/^sandbox(\s|$)/i.test(d));
    if (kept.length) h.set(name, kept.join('; ')); else h.delete(name);
  }
  return new Response(res.body, { status: res.status, statusText: res.statusText, headers: h });
}

export default {
  async fetch(req) {
    const url = new URL(req.url);
    const p = url.pathname;
    if (p === '/sw.js') return new Response(SW, { headers: { 'Content-Type': 'application/javascript; charset=utf-8', 'Cache-Control': 'no-cache' } });
    if (p === '/pwa/manifest.webmanifest') return new Response(JSON.stringify(MANIFEST), { headers: { 'Content-Type': 'application/manifest+json; charset=utf-8', 'Cache-Control': 'public, max-age=3600' } });
    if (p === '/pwa/icon-192.png' || p === '/favicon.ico') return png(ICON_192);
    if (p === '/pwa/icon-512.png') return png(ICON_512);

    // v1.8: halaman Open Ticket dihapus (/open-ticket* -> 404 di bawah)
    const pp = p.replace(/\/+$/, '');
    // v1.6: logo Partner (signature HTML email) -> MailGate Core mailgate-logo
    const lm = /^\/logo\/([a-f0-9]{32})(\.(png|jpe?g|gif|webp))?$/.exec(pp);
    if (lm) {
      if (req.method !== 'GET' && req.method !== 'HEAD') return new Response('Method not allowed', { status: 405 });
      let r;
      try { r = await fetch(N8N + LOGO + '?key=' + lm[1]); } catch (e) { return new Response('Not found', { status: 404 }); }
      const type = r.headers.get('content-type') || '';
      if (!r.ok || !/^image\/(png|jpeg|gif|webp)/.test(type)) return new Response('Not found', { status: 404, headers: { 'Cache-Control': 'no-store' } });
      return new Response(r.body, { headers: { 'Content-Type': type, 'Cache-Control': 'public, max-age=86400', 'X-Content-Type-Options': 'nosniff', 'Access-Control-Allow-Origin': '*' } });
    }

    let path = p.replace(/^\/+|\/+$/g, '');
    if (path === '') path = 'mailgate-dashboard';               // halaman utama dashboard
    if (!ALLOWED.test(path)) return new Response('Not found', { status: 404 });
    const res = await fetch(N8N + path + url.search, {
      method: req.method,
      headers: req.headers,
      body: ['GET', 'HEAD'].includes(req.method) ? undefined : req.body,
      redirect: 'manual',
    });
    return path === 'mailgate-dashboard' ? withoutSandbox(res) : res;
  },
};
