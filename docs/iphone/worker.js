/* Lets Dayan open without internet: everything is loaded from the network as
   usual, and the last copy is used when there is none. */
const CACHE = 'dayan-1';
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil((async () => {
  for (const name of await caches.keys()) if (name !== CACHE) await caches.delete(name);
  await self.clients.claim();
})()));

const keep = async (request, response) => {
  if (response.ok) (await caches.open(CACHE)).put(request, response.clone());
  return response;
};

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET' || request.headers.has('range')) return;
  const url = new URL(request.url);
  // These addresses hold their version, so a copy never gets old.
  if (url.host === 'www.gstatic.com' || url.host === 'fonts.gstatic.com') {
    event.respondWith(caches.match(request).then((hit) => hit || fetch(request).then((response) => keep(request, response))));
  } else if (url.origin === location.origin) {
    event.respondWith(fetch(request).then((response) => keep(request, response)).catch(async (error) => {
      const hit = await caches.match(request, { ignoreSearch: true });
      if (hit) return hit;
      throw error;
    }));
  }
});
