import { expect } from '@playwright/test';
import { test } from './fixtures';
import { monday, reseed } from './helpers';

const flutterWebAvailable = Boolean(process.env.FLUTTER_WEB_ROOT);

test.describe('optional Flutter browser comparison', () => {
  test.skip(!flutterWebAvailable, 'Set FLUTTER_WEB_ROOT to a Flutter web build to enable comparison.');

  test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));
  test.afterAll(async ({ request, baseURL }) => reseed(request, baseURL!));

  test('shares the signed-in account and synchronized set with Svelte', async ({ page, context, request }) => {
    test.setTimeout(120_000);
    const now = new Date();
    const mondayNoon = new Date(now.getFullYear(), now.getMonth(), now.getDate() - ((now.getDay() + 6) % 7), 12);
    await page.clock.setFixedTime(mondayNoon);
    await monday(page);

    const reps = page.getByRole('spinbutton', { name: 'Reps', exact: true });
    await reps.fill('17');
    await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Edit saved set 1', exact: true })).toBeVisible();
    await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();

    const session = await (await request.get('/api/v1/auth/session')).json();
    const sync = await (await request.get('/api/v1/sync')).json();
    const saved = sync.snapshot.set_entries.find((entry: any) => entry.reps === 17);
    expect(saved, 'Svelte set should be present in the shared server dataset').toBeTruthy();

    const flutter = await context.newPage();
    await flutter.clock.setFixedTime(mondayNoon);
    await flutter.goto('/flutter/');
    await expect(flutter.locator('flutter-view')).toBeAttached();

    // Flutter exposes its canvas controls to browser automation through the
    // standard accessibility placeholder. Activate it when the engine offers it.
    const semanticsPlaceholder = flutter.locator('flt-semantics-placeholder');
    if (await semanticsPlaceholder.count()) await semanticsPlaceholder.evaluate(element => (element as HTMLElement).click());
    await expect(flutter.getByLabel('Synced', { exact: true })).toBeVisible({ timeout: 30_000 });

    const flutterSession = await flutter.evaluate(async () => {
      const response = await fetch('/api/v1/auth/session', { credentials: 'same-origin' });
      return response.ok ? response.json() : null;
    });
    expect(flutterSession?.accountId).toBe(session.accountId);

    await flutter.getByLabel('LOG', { exact: true }).click();
    await expect(flutter.locator('[aria-label="Set 1 saved"]')).toBeAttached({ timeout: 15_000 });
    await expect(flutter.getByLabel(/17/)).toBeAttached();

    await expect.poll(() => flutter.evaluate(() =>
      navigator.serviceWorker.controller?.scriptURL,
    )).toMatch(/\/flutter\/sw\.js$/);
    await context.setOffline(true);
    await flutter.getByLabel('Log set', { exact: true }).first().click();
    await expect(flutter.getByLabel(/changes? pending sync/)).toBeAttached();
    await flutter.close();

    const reopened = await context.newPage();
    await reopened.clock.setFixedTime(mondayNoon);
    await reopened.goto('/flutter/', { waitUntil: 'domcontentloaded' });
    const reopenedSemantics = reopened.locator('flt-semantics-placeholder');
    await expect(reopened.locator('flutter-view')).toBeAttached();
    if (await reopenedSemantics.count()) await reopenedSemantics.evaluate(element => (element as HTMLElement).click());
    await expect(reopened.getByLabel(/changes? pending sync/)).toBeAttached();

    await context.setOffline(false);
    await expect(reopened.getByLabel('Synced', { exact: true })).toBeAttached();
    await expect.poll(async () => {
      const data = await (await request.get('/api/v1/sync')).json();
      return data.snapshot.set_entries.length;
    }).toBe(sync.snapshot.set_entries.length + 1);
  });
});
