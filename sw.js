/* Offline support. Pages are fetched from the internet first, so updates arrive normally;
   the saved copy is used only when the network is down or very slow.
   Database requests (supabase.co) are never touched. */
const CACHE = "bt-v5";
const FILES = ["./", "index.html", "counter.html", "config.js", "qr.js", "pwa.js", "manifest.webmanifest", "counter.webmanifest",
  "icon-192.png", "icon-512.png", "icon-180.png", "counter-192.png", "counter-512.png", "counter-180.png"];
const LIBRARY = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.49.4/dist/umd/supabase.js";

self.addEventListener("install", e => {
  e.waitUntil(caches.open(CACHE).then(async c => {
    await c.addAll(FILES);
    try { await c.add(new Request(LIBRARY, { mode: "cors" })); } catch (x) {}
  }).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => (k.startsWith("bt-") || k.startsWith("beyond-temptation-shell-")) && k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});

async function networkFirst(req) {
  const cache = await caches.open(CACHE);
  const saved = () => cache.match(req, { ignoreSearch: true });   // so index.html?table=5 also works offline
  const network = fetch(req).then(res => { if (res.ok) { const u = new URL(req.url); u.search = ""; cache.put(u.href, res.clone()); } return res; });
  const slow = new Promise(done => setTimeout(async () => done(await saved()), 4000));
  try { return (await Promise.race([network, slow])) || (await network); }
  catch (x) { const s = await saved(); if (s) return s; throw x; }
}
async function cacheFirst(req) {
  const cache = await caches.open(CACHE);
  const hit = await cache.match(req);
  if (hit) return hit;
  const res = await fetch(req);
  if (res.ok || res.type === "opaque") cache.put(req, res.clone());
  return res;
}
self.addEventListener("fetch", e => {
  const req = e.request, url = new URL(req.url);
  if (req.method !== "GET") return;
  if (url.origin === self.location.origin) e.respondWith(networkFirst(req));
  else if (["cdn.jsdelivr.net", "fonts.googleapis.com", "fonts.gstatic.com"].includes(url.hostname)) e.respondWith(cacheFirst(req));
});
