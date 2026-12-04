/// <reference lib="webworker" />
import { immutable, assets } from '$app/manifest';
declare const __SG_BUILD_ID__: string;
const worker = self as unknown as ServiceWorkerGlobalScope;
const SCOPE = new URL(worker.registration.scope).pathname;
const CACHE_PREFIX = SCOPE === '/' ? 'strength-guru-dom-' : 'strength-guru-legacy-dom-';
const CACHE = `${CACHE_PREFIX}${__SG_BUILD_ID__}`;
const INDEX = SCOPE + 'index.html';
// The owner's source logo artwork stays in static/ but the app never loads it.
const UNCACHED = new Set([SCOPE + 'icon.png']);
const ASSETS = [...new Set([SCOPE, INDEX, ...immutable.map(asset => SCOPE + asset.path.replace(/^\/+/, '')), ...assets.map(asset => SCOPE + asset.path.replace(/^\/+/, ''))])].filter(path => !path.endsWith('/sw.js') && !path.endsWith('/service-worker.js') && !UNCACHED.has(path));
worker.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    // A failed asset keeps the existing installed app available.
    await cache.addAll(ASSETS.map(path => new Request(path, { cache: 'reload' })));
  })());
});
worker.addEventListener('message', event => {
  if (event.data === 'activate' || event.data?.type === 'SKIP_WAITING') worker.skipWaiting();
});
worker.addEventListener('activate', event => {
  event.waitUntil((async () => {
    // CacheStorage contains app binaries, never the browser's IndexedDB/OPFS data.
    for (const key of await caches.keys()) {
      const oldRootCache = SCOPE === '/' && key.startsWith('strength-guru-') && !key.startsWith('strength-guru-legacy-dom-');
      if ((key.startsWith(CACHE_PREFIX) || oldRootCache) && key !== CACHE) await caches.delete(key);
    }
    await worker.clients.claim();
  })());
});
worker.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.origin !== worker.location.origin ||
      !url.pathname.startsWith(SCOPE) ||
      SCOPE === '/' && (/^\/(?:api|flutter|legacy)(?:\/|$)/.test(url.pathname) || url.pathname.startsWith('/guide/'))) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    if (event.request.mode === 'navigate') {
      return await cache.match(INDEX) ?? fetch(event.request);
    }
    return await cache.match(event.request, { ignoreSearch: true }) ?? fetch(event.request);
  })());
});
