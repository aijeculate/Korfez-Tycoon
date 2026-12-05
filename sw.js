// Körfez Tycoon service worker: lets the installed app start offline and keeps the map you've already seen.
const APP = "korfez-app-v25", MAP = "korfez-map-v1", MAP_LIMIT = 1500;
const SHELL = ["play/", "play/index.html", "manifest.webmanifest", "js/main.js", "js/sim.js", "js/i18n.js", "js/terrain.js", "js/sound.js", "js/pad.js", "js/native.js", "data/dem.bin", "data/dem.json", "data/world.json",
  "icons/icon-192.png", "icons/icon-512.png", "icons/maskable-512.png", "icons/apple-touch-icon.png"];

self.addEventListener("install", (e) => { e.waitUntil(caches.open(APP).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting())); });
self.addEventListener("activate", (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(keys.filter((k) => k !== APP && k !== MAP).map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});

async function trim(cache) { // keep the map cache from growing without end
  const keys = await cache.keys(); for (let i = 0; i < keys.length - MAP_LIMIT; i++) await cache.delete(keys[i]);
}
self.addEventListener("fetch", (e) => {
  const req = e.request; if (req.method !== "GET") return;
  const url = new URL(req.url);
  if (url.origin === location.origin) {
    // the game itself: newest version when online, the saved copy when offline
    // ask the server every time, so an update shows up on the next reload instead of after the browser's 10-minute cache
    e.respondWith(fetch(req.url, { cache: "no-cache", credentials: "same-origin" }).then((res) => { if (res.ok) { const copy = res.clone(); caches.open(APP).then((c) => c.put(req, copy)); } return res; })
      .catch(() => caches.match(req, { ignoreSearch: true }).then((r) => r || caches.match("play/index.html"))));
    return;
  }
  // map tiles, fonts, the map library, elevation: answer from the cache at once, refresh it in the background
  e.respondWith(caches.open(MAP).then(async (c) => {
    const hit = await c.match(req);
    const fresh = fetch(req).then((res) => { if (res.ok || res.type === "opaque") { c.put(req, res.clone()); trim(c); } return res; }).catch(() => hit);
    return hit || fresh;
  }));
});
