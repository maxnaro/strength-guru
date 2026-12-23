/* Renders the #loading screen of web/index.html to web/splash. Needs ImageMagick. Run: node tool/browser/generate-splash.mjs */
import { execFileSync } from 'node:child_process';
import { mkdir, readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { chromium } from '@playwright/test';

const flutterRoot = new URL('../../', import.meta.url);
const read = path => readFile(new URL(path, flutterRoot));
const html = (await read('web/index.html')).toString().replace('$FLUTTER_BASE_HREF', '/');
const logo = await read('assets/images/logo.png');
await mkdir(new URL('web/splash/', flutterRoot), { recursive: true });

const browser = await chromium.launch();
async function openLoadingScreen(options) {
  const page = await browser.newPage({ reducedMotion: 'reduce', ...options });
  await page.route('**/*', route => {
    const { pathname } = new URL(route.request().url());
    if (pathname === '/') return route.fulfill({ contentType: 'text/html', body: html });
    if (pathname.endsWith('/logo.png')) return route.fulfill({ contentType: 'image/png', body: logo });
    return route.fulfill({ status: 204 });
  });
  await page.goto('http://splash.localhost/');
  return page;
}

for (const colorScheme of ['light', 'dark']) {
  const page = await openLoadingScreen({ colorScheme });
  const images = await page.locator('link[rel="apple-touch-startup-image"]')
    .evaluateAll(links => links.map(link => ({ media: link.media, path: new URL(link.href).pathname })));
  await page.close();
  for (const { media, path } of images) {
    const [width, height, deviceScaleFactor] = media.match(/\d+/g).map(Number);
    const screen = await openLoadingScreen({ colorScheme, viewport: { width, height }, deviceScaleFactor });
    execFileSync('convert', ['png:-', '+dither', '-colors', '32', '-strip', '-define', 'png:compression-level=9',
      fileURLToPath(new URL('web' + path, flutterRoot))], { input: await screen.screenshot() });
    await screen.close();
  }
}
await browser.close();
