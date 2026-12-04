import { expect } from '@playwright/test';
import { spawn } from 'node:child_process';
import { cp, mkdtemp, rename, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { once } from 'node:events';
import { signIn, test } from './fixtures';
import { offlineReady, replica } from './helpers';

declare global {
  interface Window {
    sgActivateUpdate?(): void;
  }
}

test.describe('Flutter staging hosting', () => {
  test.skip(!process.env.STAGING_LEGACY_WEB_ROOT || !process.env.STAGING_FLUTTER_WEB_ROOT,
    'Set both staged web roots to enable cutover tests.');

  test('serves Flutter and legacy Svelte with separate offline workers', async ({ page, context, baseURL }) => {
    test.setTimeout(120_000);
    const origin = baseURL!;
    await page.goto('/');
    await expect(page.locator('flutter-view')).toBeAttached({ timeout: 45_000 });
    await expect.poll(() => page.evaluate(() => navigator.serviceWorker.controller?.scriptURL), {
      timeout: 45_000,
    }).toBe(origin + '/sw.js');

    const legacy = await context.newPage();
    await legacy.goto('/legacy/');
    await expect(legacy.locator('[data-sync-state="synced"]')).toBeAttached();
    await expect.poll(() => legacy.evaluate(() => navigator.serviceWorker.controller?.scriptURL))
      .toBe(origin + '/legacy/sw.js');
    await legacy.goto('/legacy/history');
    await expect(legacy.getByRole('heading', { name: 'History' })).toBeVisible();
    await legacy.getByRole('link', { name: 'Back', exact: true }).click();
    await expect(legacy).toHaveURL(origin + '/legacy/');

    await context.setOffline(true);
    await legacy.reload();
    await expect(legacy.locator('[data-sync-state]')).toBeVisible();
    await page.reload();
    await expect(page.locator('flutter-view')).toBeAttached({ timeout: 45_000 });
    await context.setOffline(false);
  });

  test('preserves an offline set across a same-origin upgrade and image rollback', async ({ page, context, baseURL }) => {
    test.setTimeout(240_000);
    const directory = await mkdtemp(join(tmpdir(), 'sg-cutover-'));
    const active = join(directory, 'active');
    const svelte = join(directory, 'svelte');
    const flutter = join(directory, 'flutter');
    const origin = new URL(baseURL!);
    origin.port = String(Number(origin.port) + 2);
    const workout = origin.origin + '/?w=0&d=0';
    const snapshot = origin.origin + '/api/v1/sync';
    const waitForUpdate = async () => {
      await page.evaluate(async () => {
        await (await navigator.serviceWorker.getRegistration())?.update();
      });
      await expect.poll(() => page.evaluate(async () =>
        (await navigator.serviceWorker.getRegistration())?.waiting?.state,
      ), { timeout: 45_000 }).toBe('installed');
    };

    try {
      await Promise.all([
        cp(resolve('build'), active, { recursive: true }),
        cp(resolve(process.env.STAGING_FLUTTER_WEB_ROOT!), flutter, { recursive: true }),
      ]);
      const server = spawn(process.execPath, ['scripts/test-server.mjs'], {
        env: { ...process.env, TEST_PORT: origin.port, STAGING_FLUTTER_WEB_ROOT: active },
        stdio: 'inherit',
      });
      const stopped = once(server, 'exit');
      try {
        await expect.poll(async () => {
          const response = await fetch(origin.origin + '/api/v1/health').catch(() => null);
          return response?.ok;
        }, { timeout: 120_000 }).toBe(true);

        const session = await signIn(context.request, origin.origin);
        expect(session.ok()).toBe(true);
        const { accountId } = await session.json();
        const entries = async () => {
          const response = await context.request.get(snapshot, {
            headers: { 'x-strength-guru-account': accountId },
          });
          expect(response.ok()).toBe(true);
          return (await response.json()).snapshot.set_entries;
        };
        const initialCount = (await entries()).length;

        await page.addInitScript(() => {
          const request = window.fetch.bind(window);
          window.fetch = (input, init) => {
            const url = new URL(input instanceof Request ? input.url : input, location.href);
            if (url.pathname === '/api/v1/commands' && sessionStorage.getItem('sg-test-hold-commands')) {
              return Promise.reject(new TypeError('Command transport paused for cutover rehearsal'));
            }
            return request(input, init);
          };
        });
        await page.goto(workout);
        await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
        await offlineReady(page);
        await page.getByRole('spinbutton', { name: 'Reps', exact: true }).fill('19');
        await context.setOffline(true);
        await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
        await expect(page.locator('[data-sync-state="offline"]')).toContainText(/Offline · [1-9]/);
        await expect(page.getByRole('button', { name: 'Edit saved set 1', exact: true })).toBeVisible();
        const operationIds = (value: { outbox: { id: string }[] }) => value.outbox.map(entry => entry.id);
        const pending = operationIds(await replica(page));
        expect(pending.length).toBeGreaterThan(0);
        await page.evaluate(() => sessionStorage.setItem('sg-test-hold-commands', '1'));
        await context.setOffline(false);

        await rename(active, svelte);
        await rename(flutter, active);
        await page.goto(origin.origin + '/sync');
        await waitForUpdate();
        await expect(page.locator('p.status')).toContainText(
          new RegExp(`\\b${pending.length} changes? waiting\\b`),
        );
        await page.getByRole('button', { name: 'Apply app update' }).click();
        await page.getByRole('button', { name: 'Apply update', exact: true }).click();
        await expect(page.locator('flutter-view')).toBeAttached({ timeout: 45_000 });

        await page.goto(workout);
        await expect(page.locator('flutter-view')).toBeAttached();
        await expect(page.locator('flt-semantics-placeholder, flt-semantics').first()).toBeAttached();
        const semantics = page.locator('flt-semantics-placeholder');
        if (await semantics.count()) await semantics.evaluate(element => (element as HTMLElement).click());
        await expect(page.getByLabel(`${pending.length} changes pending sync`, { exact: true }))
          .toBeAttached({ timeout: 30_000 });
        expect(operationIds(await replica(page))).toEqual(pending);
        expect((await entries()).length).toBe(initialCount);

        await rename(active, flutter);
        await rename(svelte, active);
        await waitForUpdate();
        await page.evaluate(() => {
          if (!window.sgActivateUpdate) throw new Error('Flutter update handler unavailable.');
          window.sgActivateUpdate();
        });
        await expect(page.getByRole('button', { name: 'Edit saved set 1', exact: true })).toBeVisible({ timeout: 45_000 });
        expect(operationIds(await replica(page))).toEqual(pending);

        await page.evaluate(() => sessionStorage.removeItem('sg-test-hold-commands'));
        await page.locator('[data-sync-state]').click();
        await page.getByRole('button', { name: 'Retry now', exact: true }).click();
        await expect(page.locator('[data-sync-state="synced"]')).toBeAttached({ timeout: 30_000 });
        const saved = await entries();
        expect(saved).toHaveLength(initialCount + 1);
        expect(saved.filter((entry: { reps: number }) => entry.reps === 19)).toHaveLength(1);
      } finally {
        server.kill('SIGTERM');
        await stopped;
      }
    } finally {
      await rm(directory, { recursive: true, force: true });
    }
  });
});
