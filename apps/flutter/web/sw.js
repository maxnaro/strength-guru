/* The build replaces __BUILD_ID__ and __PRECACHE_HASH__ and writes precache.json from actual artifacts. */
const PREFIX = 'sg-flutter-root-';
const CACHE = PREFIX + '__BUILD_ID__';
const LOADED_CACHE = 'sg-flutter-loaded';
const PRECACHE = '/precache.json';

const readJson = async (path, cacheName) => (await caches.match(path, {cacheName}))?.json();
const allHashes = ({shell, renderers}) => Object.assign({}, shell, ...Object.values(renderers));

async function matchesHash(response, hash) {
  if (!self.crypto?.subtle) return true;
  const digest = await crypto.subtle.digest('SHA-256', await response.clone().arrayBuffer());
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('') === hash;
}
async function download(path, hash) {
  const response = await fetch(path, {cache: 'no-cache'});
  if (!response.ok || !await matchesHash(response, hash)) throw new Error('Could not download this release of ' + path);
  return response;
}
async function loadedPaths(engine) {
  const loaded = await readJson('/loaded.json', LOADED_CACHE).catch(() => null);
  return loaded?.engine === engine && Array.isArray(loaded.paths) ? loaded.paths : [];
}
async function filesToInstall(precache) {
  const loaded = await loadedPaths(precache.engine);
  const renderers = Object.values(precache.renderers);
  const used = renderers.filter(files =>
    Object.keys(files).some(path => path.startsWith('/canvaskit/') && loaded.includes(path)));
  return allHashes({shell: precache.shell, renderers: used.length ? used : renderers});
}
async function requireInstalled(paths) {
  const stored = await Promise.all(paths.map(path => caches.match(path, {cacheName: CACHE})));
  if (!stored.every(Boolean)) throw new Error('This release was removed while it was installing');
}
async function previousReleases() {
  const releases = [];
  for (const key of await caches.keys()) {
    if (!key.startsWith(PREFIX) || key === CACHE) continue;
    const precache = await readJson(PRECACHE, key);
    if (precache) releases.push({cache: await caches.open(key), hashes: allHashes(precache)});
  }
  return releases;
}
async function findUnchanged(path, hash, releases) {
  for (const {cache, hashes} of releases) {
    const response = hashes[path] === hash && await cache.match(path);
    if (response) return response;
  }
}
self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const precache = await download(PRECACHE, '__PRECACHE_HASH__');
    const cache = await caches.open(CACHE);
    await cache.put(PRECACHE, precache.clone());
    const files = await filesToInstall(await precache.json());
    const releases = await previousReleases();
    await Promise.all(Object.entries(files).map(async ([path, hash]) => {
      if (await cache.match(path)) return;
      await cache.put(path, await findUnchanged(path, hash, releases) || await download(path, hash));
    }));
    await requireInstalled([PRECACHE, ...Object.keys(files)]);
  })());
});
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      const oldAppCache = key.startsWith('strength-guru-dom-');
      if ((key.startsWith(PREFIX) || oldAppCache) && key !== CACHE) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});
self.addEventListener('message', event => {
  if (event.data === 'activate' || event.data?.type === 'SKIP_WAITING') self.skipWaiting();
});
async function keepStaticFile(cache, path, request, response) {
  const isPage = response.headers.get('content-type')?.startsWith('text/html');
  if (response.status !== 200 || request.headers.has('range') || isPage) return;
  const hash = allHashes(await readJson(PRECACHE, CACHE))[path];
  if (!hash || await matchesHash(response, hash)) await cache.put(path, response);
}
self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  const serverRoute = /^\/api(?:\/|$)/.test(url.pathname) || url.pathname.startsWith('/guide/');
  const workerFile = url.pathname === '/sw.js' || url.pathname === PRECACHE;
  if (event.request.method !== 'GET' || url.origin !== self.location.origin ||
      serverRoute || workerFile) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    if (event.request.mode === 'navigate') {
      const isAsset = url.pathname.split('/').some(part => part.includes('.'));
      if (!isAsset) return await cache.match('/index.html') || fetch(event.request);
    }
    const cached = await cache.match(event.request, {ignoreSearch: true});
    if (cached) return cached;
    const response = await fetch(event.request);
    event.waitUntil(keepStaticFile(cache, url.pathname, event.request, response.clone()));
    return response;
  })());
});
