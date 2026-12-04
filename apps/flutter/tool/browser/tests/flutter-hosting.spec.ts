import { expect, test } from '@playwright/test';
import { enableFlutterSemantics } from './helpers';

test('serves the Flutter sign-in artwork and install icons at the root', async ({ page, request, baseURL }) => {
  const logo = page.waitForResponse(response => new URL(response.url()).pathname === '/assets/assets/images/logo.png');
  await page.goto('/');
  await enableFlutterSemantics(page);
  await expect(page.getByText('Strength Guru', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Sign in', exact: true })).toBeVisible();
  const artwork = await logo;
  expect(artwork.ok()).toBe(true);
  expect(artwork.headers()['content-type']).toContain('image/png');

  await expect(page.locator('link[rel="icon"]')).toHaveAttribute('href', 'favicon.ico');
  await expect(page.locator('link[rel="apple-touch-icon"]')).toHaveAttribute('href', 'apple-touch-icon.png');
  await expect(page.locator('link[rel="manifest"]')).toHaveAttribute('href', 'manifest.json');

  const favicon = await request.get('/favicon.ico');
  expect(favicon.ok()).toBe(true);
  expect(Array.from((await favicon.body()).subarray(0, 4))).toEqual([0, 0, 1, 0]);
  const touchIcon = await request.get('/apple-touch-icon.png');
  expect(touchIcon.ok()).toBe(true);
  expect(touchIcon.headers()['content-type']).toContain('image/png');

  const manifestResponse = await request.get('/manifest.json');
  expect(manifestResponse.ok()).toBe(true);
  const manifest = await manifestResponse.json();
  expect(manifest).toMatchObject({
    id: '/',
    name: 'Strength Guru',
    short_name: 'Strength Guru',
    start_url: '/',
    scope: '/',
    display: 'standalone',
    icons: expect.arrayContaining([
      expect.objectContaining({ src: 'app-icon.svg', purpose: 'maskable', type: 'image/svg+xml' }),
      expect.objectContaining({ src: 'android-icon-192.png', sizes: '192x192', type: 'image/png' }),
      expect.objectContaining({ src: 'android-icon-512.png', sizes: '512x512', type: 'image/png' }),
    ]),
  });
  for (const icon of manifest.icons) {
    const response = await request.get(new URL(icon.src, baseURL).href);
    expect(response.ok()).toBe(true);
    expect(response.headers()['content-type']).toContain(icon.type);
  }

  expect((await request.get('/unavailable.js')).status()).toBe(404);
});
