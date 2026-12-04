/* The build replaces __BUILD_ID__ and writes precache.json from actual artifacts. */
const SCOPE = new URL(self.registration.scope).pathname;
const PREFIX = SCOPE === '/' ? 'sg-flutter-root-' : 'sg-flutter-comparison-';
const CACHE = PREFIX + '__BUILD_ID__';
self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const files = await (await fetch(SCOPE + 'precache.json', {cache: 'no-store'})).json();
    const cache = await caches.open(CACHE);
    await cache.addAll(files);
  })());
});
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      const oldComparison = SCOPE === '/flutter/' && /^sg-flutter-[a-f0-9]{16}$/.test(key);
      if ((key.startsWith(PREFIX) || oldComparison) && key !== CACHE) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});
self.addEventListener('message', event => {
  if (event.data === 'activate' || event.data?.type === 'SKIP_WAITING') self.skipWaiting();
});
self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  const otherRootRoute = SCOPE === '/' &&
    (/^\/(?:api|flutter|legacy)(?:\/|$)/.test(url.pathname) ||
      url.pathname.startsWith('/guide/'));
  if (event.request.method !== 'GET' || url.origin !== self.location.origin ||
      !url.pathname.startsWith(SCOPE) || otherRootRoute) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    if (event.request.mode === 'navigate') {
      const pathname = url.pathname.slice(SCOPE.length);
      const isAsset = pathname.split('/').some(part => part.includes('.'));
      if (!isAsset) return await cache.match(SCOPE + 'index.html') || fetch(event.request);
    }
    return await cache.match(event.request, {ignoreSearch: true}) || fetch(event.request);
  })());
});
