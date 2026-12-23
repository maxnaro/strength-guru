/* Renders docs/brand/logo.svg to the app logo and web icons. Needs ImageMagick. Run before generate-splash.mjs: node tool/browser/generate-icons.mjs */
import { execFileSync } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { chromium } from '@playwright/test';

const flutterRoot = new URL('../../', import.meta.url);
const output = path => fileURLToPath(new URL(path, flutterRoot));
const logo = (await readFile(new URL('../../docs/brand/logo.svg', flutterRoot))).toString();
const blackLogo = logo.replace('fill="#1a1a1a"', 'fill="#000"');
const paper = '#f4f2ec';

const browser = await chromium.launch();
const page = await browser.newPage();
async function render(svg, { width, height, logoHeight = height, background = 'transparent' }) {
  await page.setViewportSize({ width, height });
  await page.setContent(`<style>body { margin: 0; height: 100vh; display: grid; place-content: center; background: ${background} }
    svg { display: block; height: ${logoHeight}px }</style>${svg}`);
  return page.screenshot({ omitBackground: true });
}
const optimize = (image, path) => execFileSync('convert',
  ['png:-', '-strip', '-define', 'png:compression-level=9', output(path)], { input: image });

optimize(await render(blackLogo, { width: 513, height: 699 }), 'assets/images/logo.png');
for (const [path, size, share] of [
  ['web/apple-touch-icon.png', 180, .8],
  ['web/android-icon-192.png', 192, .72],
  ['web/android-icon-512.png', 512, .72],
]) {
  optimize(await render(logo, { width: size, height: size, logoHeight: size * share, background: paper }), path);
}

const faviconSizes = [16, 32, 48, 64, 128, 256];
const favicons = [];
for (const size of faviconSizes) favicons.push(await render(blackLogo, { width: size, height: size }));
const directory = Buffer.alloc(6 + 16 * favicons.length);
directory.writeUInt16LE(1, 2);
directory.writeUInt16LE(favicons.length, 4);
let offset = directory.length;
favicons.forEach((image, index) => {
  const entry = 6 + 16 * index;
  directory.writeUInt8(faviconSizes[index] % 256, entry);
  directory.writeUInt8(faviconSizes[index] % 256, entry + 1);
  directory.writeUInt16LE(1, entry + 4);
  directory.writeUInt16LE(32, entry + 6);
  directory.writeUInt32LE(image.length, entry + 8);
  directory.writeUInt32LE(offset, entry + 12);
  offset += image.length;
});
await writeFile(output('web/favicon.ico'), Buffer.concat([directory, ...favicons]));
await browser.close();
