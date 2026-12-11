const CACHE_NAME = "beyond-temptation-shell-v2";
const SHELL_FILES = [
  "./index.html",
  "./counter.html",
  "./config.js",
  "./qr.js",
  "./manifest.webmanifest",
  "./cafe.svg",
  "./cafe-192.png",
  "./cafe-512.png"
];

self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE_NAME)
    .then(cache => cache.addAll(SHELL_FILES))
    .then(() => self.skipWaiting()));
});

self.addEventListener("activate", event => {
  event.waitUntil(caches.keys()
    .then(keys => Promise.all(keys
      .filter(key => key.startsWith("beyond-temptation-shell-") && key !== CACHE_NAME)
      .map(key => caches.delete(key))))
    .then(() => self.clients.claim()));
});

self.addEventListener("fetch", event => {
  const request = event.request;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  const isStatic = ["script", "style", "font", "image"].includes(request.destination);

  if (request.mode === "navigate") {
    event.respondWith(fetch(request).then(response => {
      if (response.ok && url.origin === self.location.origin) {
        return caches.open(CACHE_NAME).then(cache => cache.put(request, response.clone())).then(() => response);
      }
      return response;
    }).catch(async () => {
      const cached = await caches.match(request, { ignoreSearch: true });
      if (cached) return cached;
      return url.pathname.endsWith("/counter.html")
        ? caches.match("./counter.html")
        : caches.match("./index.html");
    }));
    return;
  }

  if (url.origin !== self.location.origin && !isStatic) return;
  const update = fetch(request).then(response => {
    if (response.ok || response.type === "opaque") {
      return caches.open(CACHE_NAME).then(cache => cache.put(request, response.clone())).then(() => response);
    }
    return response;
  });
  event.waitUntil(update.then(() => undefined).catch(error => console.warn("Offline asset update failed:", request.url, error)));
  event.respondWith(caches.match(request).then(cached => {
    if (cached) return cached;
    return update;
  }));
});
