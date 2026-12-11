/*
 * DayScript service worker — lets the planner open with no connection.
 *
 * Security rules:
 *   - Same-origin GET requests only. Anything else (Supabase, fonts, the CDN) is never
 *     touched or stored, so no account data or tokens ever land in this cache.
 *   - Network first: a fresh copy always wins when there is a connection, so a fix
 *     deployed today is what people get today. The cache is only the offline fallback.
 *   - Every request asks the server to confirm its copy is current ('no-cache'), because
 *     Cloudflare tells browsers to keep files for four hours unless told otherwise, and
 *     that left people on an old planner after an update.
 */
const CACHE = 'dayscript-shell-v3';
// The ?v= matches the addresses planner.html asks for. It only exists to step past copies that browsers
// stored before 2026-12-10, when Cloudflare was telling them to keep files for four hours.
const SHELL = ['/planner', '/planner.js?v=3', '/config.js?v=3', '/sync-ui.js?v=3', '/sync.iife.js?v=3', '/sync.js?v=3',
  '/manifest.webmanifest', '/icons/icon-192.png', '/icons/apple-touch-icon.png'];
const NETWORK_TIMEOUT_MS = 4000;

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL.map((u) => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys()
    .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
    .then(() => self.clients.claim()));
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  const key = req.mode === 'navigate' ? '/planner' : req;
  e.respondWith((async () => {
    const cache = await caches.open(CACHE);
    try {
      const fresh = await Promise.race([
        // a navigation request can't be re-issued with new options, so fetch its address instead
        req.mode === 'navigate' ? fetch(req.url, { cache: 'no-cache', credentials: 'same-origin' }) : fetch(req, { cache: 'no-cache' }),
        new Promise((_, rej) => setTimeout(() => rej(new Error('timeout')), NETWORK_TIMEOUT_MS)),
      ]);
      // Only keep plain successful same-origin answers (never redirects or errors).
      if (fresh.ok && fresh.type === 'basic' && !fresh.redirected) cache.put(key, fresh.clone()).catch(() => {});
      return fresh;
    } catch (err) {
      const hit = await cache.match(key);
      if (hit) return hit;
      throw err;
    }
  })());
});
