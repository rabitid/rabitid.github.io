// RABit: service worker agar aplikasi tetap bisa dibuka walau sinyal hilang.
// Halaman dan config.js selalu diambil dari server lebih dulu, jadi pembaruan langsung masuk.
// Salinan di HP hanya dipakai saat offline. Data dari Supabase tidak pernah disimpan di sini.
const V = 'rabit-v1';
const LIB = 'rabit-lib';
const KEY = new URL('./', self.location).href;
const STATIC = ['manifest.webmanifest', 'icon-192.png', 'icon-512.png', 'icon-maskable-192.png', 'icon-maskable-512.png', 'apple-touch-icon.png', 'favicon.png'];
const STATIC_PATHS = new Set(STATIC.map(f => new URL(f, self.location).pathname));
const CONFIG_PATH = new URL('config.js', self.location).pathname;
const SUPABASE_JS = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.119.2/dist/umd/supabase.js';
const CDN = /^https:\/\/(cdn\.jsdelivr\.net|cdnjs\.cloudflare\.com|fonts\.googleapis\.com|fonts\.gstatic\.com)\//;
const WAIT_MS = 6000;

self.addEventListener('install', e => {
  e.waitUntil((async () => {
    const c = await caches.open(V);
    await c.addAll(['./', 'config.js', ...STATIC].map(u => new Request(u, { cache: 'reload' })));
    await Promise.allSettled([saveLib(SUPABASE_JS)]);
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', e => {
  e.waitUntil((async () => {
    for (const k of await caches.keys()) {
      if (k.startsWith('rabit-') && k !== V && k !== LIB) await caches.delete(k);
    }
    if (self.registration.navigationPreload) {
      try { await self.registration.navigationPreload.enable(); } catch (err) {}
    }
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET') return;
  const u = new URL(r.url);
  if (u.origin === self.location.origin) {
    const isApp = u.pathname === new URL(KEY).pathname || u.pathname === new URL('index.html', KEY).pathname;
    if (r.mode === 'navigate') {
      if (isApp) e.respondWith(page(e));
      return;
    }
    if (isApp) { e.respondWith(fresh(e, KEY)); return; }
    if (u.pathname === CONFIG_PATH) { e.respondWith(fresh(e, new URL('config.js', KEY).href)); return; }
    if (STATIC_PATHS.has(u.pathname)) e.respondWith(stale(e));
    return;
  }
  if (CDN.test(r.url)) e.respondWith(lib(e));
  // Selain itu (Supabase: data, login, foto, realtime) langsung ke internet tanpa disimpan.
});

function within(p, ms) {
  return new Promise((ok, no) => {
    const t = setTimeout(() => no(new Error('timeout')), ms);
    p.then(v => { clearTimeout(t); ok(v); }, err => { clearTimeout(t); no(err); });
  });
}

async function page(e) {
  const c = await caches.open(V);
  const net = (async () => {
    const res = (await e.preloadResponse) || (await fetch(e.request));
    if (res.ok && res.type === 'basic' && !res.redirected) await c.put(KEY, res.clone());
    return res;
  })();
  e.waitUntil(net.catch(() => {}));
  try {
    return await within(net, WAIT_MS);
  } catch (err) {
    return (await c.match(KEY)) || net;
  }
}

async function fresh(e, key) {
  const c = await caches.open(V);
  const net = fetch(e.request.url, { cache: 'no-cache', credentials: 'same-origin' }).then(async res => {
    if (res.ok && res.type === 'basic') await c.put(key, res.clone());
    return res;
  });
  e.waitUntil(net.catch(() => {}));
  try {
    return await within(net, WAIT_MS);
  } catch (err) {
    return (await c.match(key)) || net;
  }
}

async function stale(e) {
  const c = await caches.open(V);
  const hit = await c.match(e.request, { ignoreSearch: true });
  const net = fetch(e.request).then(async res => {
    if (res.ok && res.type === 'basic') await c.put(e.request, res.clone());
    return res;
  });
  e.waitUntil(net.catch(() => {}));
  return hit || net;
}

async function saveLib(url) {
  const res = await fetch(url, { mode: 'cors', credentials: 'omit' });
  if (res.ok) await (await caches.open(LIB)).put(url, res.clone());
  return res;
}

// Pustaka dari CDN memakai alamat bernomor versi, jadi salinannya tidak perlu diperbarui.
async function lib(e) {
  const hit = await (await caches.open(LIB)).match(e.request.url, { ignoreVary: true });
  if (hit) return hit;
  try {
    return await saveLib(e.request.url);
  } catch (err) {
    return fetch(e.request);
  }
}
