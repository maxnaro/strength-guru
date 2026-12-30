import { createHash } from 'node:crypto';
import { createServer, request as httpRequest } from 'node:http';
import type { AddressInfo } from 'node:net';
import { expect, type Page } from '@playwright/test';
import { test as signedIn } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

type Files = Record<string, string>;
type Precache = { engine: string; shell: Files; renderers: Record<string, Files> };

const sha256 = (body: string | Buffer) => createHash('sha256').update(body).digest('hex');

/** Forwards to the test server so a spec can change, fail or stop the deployment it serves. */
async function startDeployment(upstream: string) {
  const replaced = new Map<string, string>();
  const failing = new Set<string>();
  const failed: string[] = [];
  const held = new Map<string, Promise<void>>();
  let requested: string[] = [];
  const server = createServer(async (incoming, outgoing) => {
    const path = new URL(incoming.url!, upstream).pathname;
    requested.push(path);
    await held.get(path);
    if (failing.has(path)) {
      failed.push(path);
      return outgoing.writeHead(503).end();
    }
    const body = replaced.get(path);
    const headers: Record<string, any> = { ...incoming.headers, host: new URL(upstream).host };
    if (headers.origin) headers.origin = new URL(upstream).origin;
    if (body !== undefined) for (const name of ['accept-encoding', 'if-none-match', 'if-modified-since']) delete headers[name];
    const forwarded = httpRequest(new URL(incoming.url!, upstream), { method: incoming.method, headers }, response => {
      const replyHeaders = { ...response.headers };
      if (body === undefined) {
        outgoing.writeHead(response.statusCode!, replyHeaders);
        response.pipe(outgoing);
        return;
      }
      response.resume();
      delete replyHeaders.etag;
      delete replyHeaders['last-modified'];
      outgoing.writeHead(200, { ...replyHeaders, 'content-length': Buffer.byteLength(body) }).end(body);
    });
    forwarded.on('error', () => outgoing.destroy());
    outgoing.on('close', () => forwarded.destroy());
    incoming.pipe(forwarded);
  });
  await new Promise<void>(done => server.listen(0, '127.0.0.1', done));
  const origin = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const stop = () => new Promise<void>(done => {
    server.close(() => done());
    server.closeAllConnections();
  });
  const hold = (path: string) => {
    let release!: () => void;
    held.set(path, new Promise(done => { release = done; }));
    return () => { held.delete(path); release(); };
  };
  return {
    origin, replaced, failing, stop, hold,
    failures: () => failed,
    forgetRequests: () => { requested = []; },
    staticRequests: () => [...new Set(requested.filter(path => !path.startsWith('/api/')))].sort(),
    text: async (path: string) => replaced.get(path) ?? await (await fetch(upstream + path)).text(),
  };
}

type Deployment = Awaited<ReturnType<typeof startDeployment>>;

const test = signedIn.extend<{ deployment: Deployment }>({
  deployment: async ({ baseURL }, use) => {
    const deployment = await startDeployment(baseURL!);
    await use(deployment);
    await deployment.stop().catch(() => {});
  },
});

test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));

async function releaseUpdate(deployment: Deployment, changedPath: string, engine?: string) {
  const oldPrecache = await deployment.text('/precache.json');
  const changed = await deployment.text(changedPath) + '\n';
  const precache: Precache = JSON.parse(oldPrecache);
  precache.shell[changedPath] = sha256(changed);
  if (engine) precache.engine = engine;
  const newPrecache = JSON.stringify(precache);
  const worker = await deployment.text('/sw.js');
  const buildId = worker.match(/PREFIX \+ '([0-9a-f]+)'/)![1];
  deployment.replaced.set(changedPath, changed);
  deployment.replaced.set('/precache.json', newPrecache);
  deployment.replaced.set('/sw.js', worker
    .replace(buildId, sha256(newPrecache).slice(0, 16))
    .replace(sha256(oldPrecache), sha256(newPrecache)));
}

async function expectWorkout(page: Page) {
  await enableFlutterSemantics(page);
  await expect(page.getByRole('button', { name: /^(Log set 1|Next training day)$/ })).toBeAttached();
}

async function install(page: Page, deployment: Deployment) {
  await page.goto(deployment.origin + '/log?week=0&day=0');
  await expectWorkout(page);
  await page.waitForFunction(() => navigator.serviceWorker.controller !== null, null, { timeout: 90_000 });
}

async function reopenOffline(page: Page, deployment: Deployment) {
  await deployment.stop();
  await page.reload({ waitUntil: 'domcontentloaded' });
  await expectWorkout(page);
}

const appCaches = (page: Page) => page.evaluate(async () => {
  const found: Record<string, string[]> = {};
  for (const key of await caches.keys()) {
    if (!key.startsWith('sg-flutter-root-')) continue;
    const requests = await (await caches.open(key)).keys();
    found[key] = requests.map(request => new URL(request.url).pathname).sort();
  }
  return found;
});

const usedRenderer = async (page: Page, precache: Precache) => {
  const loaded = await page.evaluate(() => performance.getEntriesByType('resource').map(entry => new URL(entry.name).pathname));
  const used = Object.values(precache.renderers)
    .filter(files => Object.keys(files).some(path => path.startsWith('/canvaskit/') && loaded.includes(path)));
  expect(used).toHaveLength(1);
  return Object.keys(used[0]);
};

const allFiles = (precache: Precache) =>
  Object.keys(Object.assign({}, precache.shell, ...Object.values(precache.renderers)));

const releaseCache = async (deployment: Deployment) =>
  'sg-flutter-root-' + (await deployment.text('/sw.js')).match(/PREFIX \+ '([0-9a-f]+)'/)![1];

const checkForUpdate = (page: Page) => page.evaluate(async () => {
  const registration = (await navigator.serviceWorker.getRegistration())!;
  await registration.update();
  const worker = registration.installing ?? registration.waiting;
  if (!worker) return 'none';
  while (worker.state === 'installing') await new Promise(done => worker.addEventListener('statechange', done, { once: true }));
  return worker.state;
});

async function applyUpdate(page: Page) {
  await Promise.all([
    page.waitForEvent('load'),
    page.evaluate(() => (window as any).sgActivateUpdate()),
  ]);
  await expectWorkout(page);
}

test('caches the shell and only the renderer in use, then opens offline', async ({ page, deployment }) => {
  await install(page, deployment);
  const precache: Precache = JSON.parse(await deployment.text('/precache.json'));
  const expected = [...Object.keys(precache.shell), ...await usedRenderer(page, precache), '/precache.json'];
  expect(Object.values(await appCaches(page))).toEqual([expected.sort()]);
  for (const path of ['/assets/NOTICES', '/drift_worker.dart.js', '/flutter.js', '/favicon.ico', '/canvaskit/wimp.wasm']) {
    expect(expected).not.toContain(path);
    expect((await fetch(deployment.origin + path)).status, path).toBe(200);
  }
  await reopenOffline(page, deployment);
});

test('keeps static files on first use and leaves other responses uncached', async ({ page, deployment }) => {
  await install(page, deployment);
  const precache: Precache = JSON.parse(await deployment.text('/precache.json'));
  const used = await usedRenderer(page, precache);
  const unusedEngine = Object.values(precache.renderers).flatMap(files => Object.keys(files))
    .find(path => path.endsWith('.wasm') && path.startsWith('/canvaskit/') && !used.includes(path))!;
  const before = Object.values(await appCaches(page))[0];
  deployment.replaced.set('/canvaskit/skwasm_heavy.js', 'from another release');
  await page.evaluate(async paths => {
    for (const path of paths) await (await fetch(path)).arrayBuffer();
    await (await fetch('/licenses/LICENSE', { headers: { range: 'bytes=0-9' } })).arrayBuffer();
  }, [
    '/assets/NOTICES', unusedEngine, '/canvaskit/skwasm_heavy.js',
    '/api/v1/health', '/guide/missing', '/missing.js', '/some/app/route', '/sw.js', '/precache.json',
  ]);
  const kept = [...before, '/assets/NOTICES', unusedEngine].sort();
  await expect.poll(async () => Object.values(await appCaches(page))[0]).toEqual(kept);

  await deployment.stop();
  const offline = await page.evaluate(async path => {
    const response = await fetch(path);
    return { type: response.headers.get('content-type'), bytes: (await response.arrayBuffer()).byteLength };
  }, unusedEngine);
  expect(offline.type).toBe('application/wasm');
  expect(offline.bytes).toBeGreaterThan(1_000_000);
});

test('an update downloads only changed files and waits for the user', async ({ page, deployment }) => {
  await install(page, deployment);
  const [oldCache] = Object.keys(await appCaches(page));
  await releaseUpdate(deployment, '/manifest.json');
  deployment.forgetRequests();
  expect(await checkForUpdate(page)).toBe('installed');
  expect(deployment.staticRequests()).toEqual(['/manifest.json', '/precache.json', '/sw.js']);
  const waiting = await appCaches(page);
  expect(Object.keys(waiting)).toHaveLength(2);
  expect(waiting[await releaseCache(deployment)]).toEqual(waiting[oldCache]);

  await applyUpdate(page);
  await expect.poll(async () => Object.keys(await appCaches(page))).toEqual(
    Object.keys(waiting).filter(key => key !== oldCache));
  await reopenOffline(page, deployment);
  expect(await page.evaluate(async () => (await fetch('/manifest.json')).text())).toMatch(/\n\n$/);
});

test('applying an update that is still downloading waits for it', async ({ page, deployment }) => {
  await install(page, deployment);
  const [oldCache] = Object.keys(await appCaches(page));
  await releaseUpdate(deployment, '/manifest.json');
  const finishDownload = deployment.hold('/manifest.json');
  deployment.forgetRequests();
  const reloaded = page.waitForEvent('load');
  await page.evaluate(() => { void (window as any).sgActivateUpdate(); });
  await expect.poll(deployment.staticRequests).toContain('/manifest.json');
  finishDownload();
  await reloaded;
  await expectWorkout(page);
  await expect.poll(async () => Object.keys(await appCaches(page))).toEqual([await releaseCache(deployment)]);
  expect(await releaseCache(deployment)).not.toBe(oldCache);
});

for (const path of ['/sw.js', '/precache.json']) {
  for (const event of ['online', 'visibilitychange']) {
    test(`a first install that could not load ${path} is repeated on ${event}`, async ({ page, deployment }) => {
      deployment.failing.add(path);
      await page.goto(deployment.origin + '/log?week=0&day=0');
      await expectWorkout(page);
      const registered = () => page.evaluate(async () => !!await navigator.serviceWorker.getRegistration());
      await expect.poll(() => deployment.failures()).toContain(path);
      await expect.poll(registered).toBe(false);
      deployment.failing.clear();
      await expect.poll(() => page.evaluate(name => {
        (name === 'online' ? window : document).dispatchEvent(new Event(name));
        return navigator.serviceWorker.controller !== null;
      }, event), { timeout: 90_000 }).toBe(true);
      await reopenOffline(page, deployment);
    });
  }
}

for (const [reason, engine, record] of [
  ['the engine changed', 'f'.repeat(40), undefined],
  ['the record has no engine', undefined, (paths: string[]) => JSON.stringify(paths)],
  ['the record is unreadable', undefined, () => 'not json'],
] as const) {
  test(`an update installs every renderer when ${reason}`, async ({ page, deployment }) => {
    await install(page, deployment);
    if (record) {
      const paths = Object.values(await appCaches(page))[0];
      await page.evaluate(async body => {
        await (await caches.open('sg-flutter-loaded')).put('/loaded.json', new Response(body));
      }, record(paths));
    }
    await releaseUpdate(deployment, '/manifest.json', engine);
    expect(await checkForUpdate(page)).toBe('installed');
    const precache: Precache = JSON.parse(await deployment.text('/precache.json'));
    expect((await appCaches(page))[await releaseCache(deployment)]).toEqual([...allFiles(precache), '/precache.json'].sort());
  });
}

test('an install whose cache is removed by another update does not complete without it', async ({ page, deployment }) => {
  await install(page, deployment);
  await releaseUpdate(deployment, '/manifest.json');
  expect(await checkForUpdate(page)).toBe('installed');
  const appliedCache = await releaseCache(deployment);
  const releaseFiles = (await appCaches(page))[appliedCache];

  await releaseUpdate(deployment, '/version.json');
  const newestCache = await releaseCache(deployment);
  const finishDownload = deployment.hold('/version.json');
  deployment.forgetRequests();
  await page.evaluate(() => { void navigator.serviceWorker.getRegistration().then(registration => registration!.update()); });
  await expect.poll(deployment.staticRequests).toContain('/version.json');
  await applyUpdate(page);
  await expect.poll(async () => Object.keys(await appCaches(page))).toEqual([appliedCache]);
  finishDownload();

  expect(await checkForUpdate(page)).toBe('installed');
  expect((await appCaches(page))[newestCache]).toEqual(releaseFiles);
  await applyUpdate(page);
  await reopenOffline(page, deployment);
});

for (const [problem, breakFile] of [
  ['fails', (deployment: Deployment) => deployment.failing.add('/manifest.json')],
  ['belongs to another release', (deployment: Deployment) => deployment.replaced.set('/manifest.json', '{}')],
] as const) {
  test(`the old release stays in service when an updated file ${problem}`, async ({ page, deployment }) => {
    await install(page, deployment);
    const [oldCache] = Object.keys(await appCaches(page));
    const oldFiles = (await appCaches(page))[oldCache];
    await releaseUpdate(deployment, '/manifest.json');
    breakFile(deployment);
    expect(await checkForUpdate(page).catch(() => 'redundant')).toBe('redundant');
    expect((await appCaches(page))[oldCache]).toEqual(oldFiles);
    await reopenOffline(page, deployment);
  });
}

const releasedWorker = `
const PREFIX = 'sg-flutter-root-';
const CACHE = PREFIX + '0123456789abcdef';
self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const files = await (await fetch('/precache.json', {cache: 'no-store'})).json();
    const cache = await caches.open(CACHE);
    await cache.addAll(files);
  })());
});
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('message', event => {
  if (event.data === 'activate' || event.data?.type === 'SKIP_WAITING') self.skipWaiting();
});
self.addEventListener('fetch', event => {
  const url = new URL(event.request.url);
  if (event.request.method !== 'GET' || url.pathname.startsWith('/api/')) return;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    if (event.request.mode === 'navigate') return await cache.match('/index.html') || fetch(event.request);
    return await cache.match(event.request, {ignoreSearch: true}) || fetch(event.request);
  })());
});`;

test('upgrades from the released worker, whose cache has no hashes', async ({ page, deployment }) => {
  const precache: Precache = JSON.parse(await deployment.text('/precache.json'));
  const everything = allFiles(precache);
  deployment.replaced.set('/sw.js', releasedWorker);
  deployment.replaced.set('/precache.json', JSON.stringify(everything));
  await install(page, deployment);
  expect(Object.keys(await appCaches(page))).toEqual(['sg-flutter-root-0123456789abcdef']);

  await page.evaluate(() => caches.delete('sg-flutter-loaded'));
  deployment.replaced.clear();
  deployment.forgetRequests();
  expect(await checkForUpdate(page)).toBe('installed');
  expect(deployment.staticRequests()).toEqual([...everything, '/precache.json', '/sw.js'].sort());

  await applyUpdate(page);
  await expect.poll(async () => Object.keys(await appCaches(page))).not.toContain('sg-flutter-root-0123456789abcdef');
  await reopenOffline(page, deployment);
});

test('checks for an update when the app becomes visible, at most once an hour', async ({ page, deployment }) => {
  await install(page, deployment);
  const becomeVisible = (hoursLater: number) => page.evaluate(async hours => {
    const now = Date.now;
    Date.now = () => now() + hours * 3_600_000;
    document.dispatchEvent(new Event('visibilitychange'));
    Date.now = now;
  }, hoursLater);
  const workerRequests = () => deployment.staticRequests().filter(path => path === '/sw.js');

  deployment.forgetRequests();
  await becomeVisible(0);
  await page.waitForTimeout(1500);
  expect(workerRequests()).toEqual([]);
  await becomeVisible(1.1);
  await expect.poll(workerRequests).toEqual(['/sw.js']);
  deployment.forgetRequests();
  await becomeVisible(1.2);
  await page.waitForTimeout(1500);
  expect(workerRequests()).toEqual([]);

  deployment.failing.add('/sw.js');
  await becomeVisible(2.3);
  await expect.poll(workerRequests).toEqual(['/sw.js']);
  deployment.failing.clear();
  deployment.forgetRequests();
  await expect.poll(async () => {
    await becomeVisible(2.4);
    return workerRequests();
  }).toEqual(['/sw.js']);
});

test('offers launch images for each iPhone screen in the active theme', async ({ page, request, baseURL }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.goto('/');
  const links = page.locator('link[rel="apple-touch-startup-image"]');
  await expect(links).toHaveCount(13);
  const images = () => links.evaluateAll(all => all.map(link => ({
    media: (link as HTMLLinkElement).media, href: new URL((link as HTMLLinkElement).href).pathname,
  })));
  const checkSizes = async (theme: string) => {
    for (const { media, href } of await images()) {
      expect(href).toMatch(new RegExp(`^/splash/${theme}-`));
      const [width, height, scale] = media.match(/\d+/g)!.map(Number);
      const response = await request.get(new URL(href, baseURL).href);
      expect(response.headers()['content-type']).toBe('image/png');
      const png = await response.body();
      expect([png.readUInt32BE(16), png.readUInt32BE(20)], media).toEqual([width * scale, height * scale]);
    }
  };
  await checkSizes('dark');
  await page.evaluate(() => (window as any).sgSetTheme('light'));
  await checkSizes('light');
  await page.evaluate(() => (window as any).sgSetTheme('auto'));
  expect((await images())[0].href).toMatch(/^\/splash\/dark-/);
});
