/* The build replaces __BUILD_ID__ and writes precache.json from actual artifacts. */
const CACHE = 'sg-flutter-__BUILD_ID__';
self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const files = await (await fetch('/flutter/precache.json', {cache: 'no-store'})).json();
    const cache = await caches.open(CACHE);
    await cache.addAll(files);
  })());
});
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) if (key.startsWith('sg-flutter-') && key !== CACHE) await caches.delete(key);
    await self.clients.claim();
  })());
});
self.addEventListener('message', event => { if (event.data === 'activate') self.skipWaiting(); });
self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.origin !== self.location.origin || !url.pathname.startsWith('/flutter/')) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    if (event.request.mode === 'navigate') return await cache.match('/flutter/index.html') || fetch(event.request);
    return await cache.match(event.request, {ignoreSearch: true}) || fetch(event.request);
  })());
});
