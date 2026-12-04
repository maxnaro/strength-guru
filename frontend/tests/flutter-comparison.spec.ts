import { expect, type Page } from '@playwright/test';
import { test } from './fixtures';
import { monday, reseed } from './helpers';

const flutterWebAvailable = Boolean(process.env.FLUTTER_WEB_ROOT);

async function enableFlutterSemantics(page: Page) {
  await expect(page.locator('flutter-view')).toBeAttached();
  await page.locator('flt-semantics-placeholder, flt-semantics').first().waitFor({
    state: 'attached',
    timeout: 30_000,
  });
  const placeholder = page.locator('flt-semantics-placeholder');
  if (await placeholder.count()) {
    await placeholder.evaluate(element => (element as HTMLElement).click());
  }
}

test.describe('optional Flutter browser comparison', () => {
  test.skip(!flutterWebAvailable, 'Set FLUTTER_WEB_ROOT to a Flutter web build to enable comparison.');

  test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));
  test.afterAll(async ({ request, baseURL }) => reseed(request, baseURL!));

  test('shares the signed-in account and synchronized set with Svelte', async ({ page, context, request, browserName }) => {
    test.setTimeout(120_000);
    const now = new Date();
    const mondayNoon = new Date(now.getFullYear(), now.getMonth(), now.getDate() - ((now.getDay() + 6) % 7), 12);
    await page.clock.setFixedTime(mondayNoon);
    await monday(page);

    const reps = page.getByRole('spinbutton', { name: 'Reps', exact: true });
    await reps.fill('17');
    await page.getByRole('button', { name: 'Log set 1', exact: true }).click({ timeout: 10_000 });
    await expect(page.getByRole('button', { name: 'Edit saved set 1', exact: true })).toBeVisible();
    await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();

    const session = await (await request.get('/api/v1/auth/session')).json();
    const sync = await (await request.get('/api/v1/sync')).json();
    const saved = sync.snapshot.set_entries.find((entry: any) => entry.reps === 17);
    expect(saved, 'Svelte set should be present in the shared server dataset').toBeTruthy();

    const flutter = await context.newPage();
    await flutter.clock.setFixedTime(mondayNoon);
    await flutter.goto('/flutter/');
    await enableFlutterSemantics(flutter);
    await expect(flutter.getByLabel('Synced', { exact: true })).toBeVisible({ timeout: 30_000 });

    const flutterSession = await flutter.evaluate(async () => {
      const response = await fetch('/api/v1/auth/session', { credentials: 'same-origin' });
      return response.ok ? response.json() : null;
    });
    expect(flutterSession?.accountId).toBe(session.accountId);

    await expect(flutter.getByRole('button', { name: /Set 1 saved.*REPS\s+17/s })).toBeAttached();

    await expect.poll(() => flutter.evaluate(() =>
      navigator.serviceWorker.controller?.scriptURL,
    )).toMatch(/\/flutter\/sw\.js$/);
    await context.setOffline(true);
    await flutter.getByText(/^Log set\b/).first().click({ timeout: 10_000 });
    await expect(flutter.getByLabel(/changes? pending sync/)).toBeAttached();
    await flutter.close();

    const reopened = await context.newPage();
    await reopened.clock.setFixedTime(mondayNoon);
    await reopened.goto('/flutter/', { waitUntil: 'domcontentloaded' });
    await enableFlutterSemantics(reopened);
    await expect(reopened.getByLabel(/changes? pending sync/)).toBeAttached();

    let acknowledgementLost = false;
    if (browserName === 'chromium') {
      await context.route('**/api/v1/commands', async route => {
        if (acknowledgementLost) {
          await route.continue();
          return;
        }
        const response = await route.fetch();
        expect(response.ok()).toBe(true);
        acknowledgementLost = true;
        await route.abort('failed');
      });
    }
    await context.setOffline(false);
    await expect(reopened.getByLabel('Synced', { exact: true })).toBeAttached({ timeout: 35_000 });
    if (browserName === 'chromium') expect(acknowledgementLost).toBe(true);
    await expect.poll(async () => {
      const data = await (await request.get('/api/v1/sync')).json();
      return data.snapshot.set_entries.length;
    }).toBe(sync.snapshot.set_entries.length + 1);
    await monday(page);
    await expect(page.getByRole('button', { name: 'Edit saved set 2', exact: true })).toBeVisible();
  });
  test('opens a legacy workout, preserves a draft on Back, then links to the saved session from history', async ({ page, request }) => {
    test.setTimeout(120_000);
    page.setDefaultTimeout(10_000);
    const initial = await (await request.get('/api/v1/sync')).json();
    const active = initial.snapshot.mesocycles.find((plan: any) => plan.is_active);
    await page.goto('/flutter/log?week=0&day=0');
    await enableFlutterSemantics(page);
    await expect(page.getByText('Log set 1', { exact: true }).first()).toBeVisible({ timeout: 30_000 });

    const reps = page.getByRole('textbox', { name: 'Reps', exact: true }).first();
    // Focus Flutter's platform text editor before sending input events.
    const enterReps = async (value: string) => {
      await reps.click();
      const editor = page.locator('input:focus');
      await editor.fill(value);
      await expect(editor).toHaveValue(value);
    };
    await enterReps('11.5');
    await page.getByText('Log set 1', { exact: true }).first().click();
    await expect(page.getByRole('group', {
      name: /Enter a whole number of reps between 1 and 50/,
    })).toBeAttached();
    const synced = await (await request.get('/api/v1/sync')).json();
    expect(synced.snapshot.set_entries.length).toBe(initial.snapshot.set_entries.length);

    await enterReps('11');
    await page.getByRole('textbox', { name: 'RIR', exact: true }).first().click();
    await page.getByRole('button', { name: /^Tue,/ }).click();
    await expect(page).toHaveURL(/d=1(?:&|$)/);
    await page.goBack();
    await expect(page).toHaveURL(/week=0&day=0/);
    await expect(page.getByText(/WEEK 1 · Monday/)).toBeVisible();
    await reps.click();
    await expect(page.locator('input:focus')).toHaveValue('11');

    const refreshed = page.waitForResponse(response => response.url().endsWith('/api/v1/auth/session'));
    await page.evaluate(() => window.dispatchEvent(new Event('online')));
    expect((await refreshed).ok()).toBeTruthy();
    await page.getByRole('textbox', { name: 'RIR', exact: true }).first().click();
    await page.locator('input:focus').fill('2');
    await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
    await expect.poll(async () => {
      const state = await (await request.get('/api/v1/sync')).json();
      return state.snapshot.set_entries.find((entry: any) => entry.reps === 11)?.exercise_id;
    }).toBeTruthy();
    const state = await (await request.get('/api/v1/sync')).json();
    const saved = state.snapshot.set_entries.find((entry: any) => entry.reps === 11);
    const exercise = state.snapshot.exercises.find((entry: any) => entry.id === saved.exercise_id);
    await page.getByText('HISTORY', { exact: true }).click();
    await page.getByRole('button', { name: new RegExp(exercise.name) }).click();
    await expect(page).toHaveURL(/history\//);
    await expect(page.getByText('Est. 1RM', { exact: true })).toBeVisible();
    const sessionLink = page.getByRole('button', { name: new RegExp(active.name + ' · 1 sets?') });
    await expect(sessionLink).toBeVisible();
    await sessionLink.evaluate(element => (element as HTMLElement).click());
    await expect(page).toHaveURL(/\?.*w=0&d=0/);
    await expect(page.getByRole('button', { name: /^Set 1 saved/ })).toBeAttached();
  });
  test('owners create, copy, and revoke invitations and an invited guest opens a separate account', async ({ page, browser, baseURL, browserName }) => {
    test.setTimeout(120_000);
    page.setDefaultTimeout(10_000);
    await page.goto('/flutter/settings/invitations');
    await enableFlutterSemantics(page);

    const create = async () => {
      const response = page.waitForResponse(r => r.url().endsWith('/api/v1/auth/invites') && r.request().method() === 'POST');
      await page.getByRole('button', { name: 'Create invitation', exact: true }).click();
      const created = await response;
      expect(created.status()).toBe(201);
      const url = new URL((await created.json()).url);
      url.pathname = '/flutter/invite';
      return url;
    };
    const firstLink = await create();
    await expect(page.getByRole('button', { name: 'Copy invitation link', exact: true })).toBeEnabled();
    if (browserName === 'chromium') {
      await page.context().grantPermissions(['clipboard-read', 'clipboard-write'], { origin: baseURL! });
      await page.getByRole('button', { name: 'Copy invitation link', exact: true }).click();
      await expect.poll(() => page.evaluate(() => navigator.clipboard.readText())).toBe(firstLink.toString());
    }
    await page.getByRole('button', { name: 'Revoke invitation', exact: true }).first().click();
    await page.getByRole('button', { name: 'Revoke', exact: true }).click();
    await expect(page.getByText(/^revoked ·/).or(
      page.getByRole('group', { name: /^revoked ·/ }),
    ).first()).toBeVisible();
    await expect(page.getByRole('button', { name: 'Copy invitation link' })).toHaveCount(0);

    const secondLink = await create();
    const guest = await browser.newContext({ baseURL });
    try {
      await guest.route('**/authorize?*', route => {
        const destination = new URL(route.request().url());
        destination.searchParams.set('test_subject', 'flutter-invited-guest');
        return route.continue({ url: destination.toString() });
      });
      const invite = await guest.newPage();
      await invite.goto(secondLink.toString());
      await enableFlutterSemantics(invite);
      await expect(invite.getByText('Sign in to accept your invitation.')).toBeVisible();
      await invite.getByRole('button', { name: 'Sign in', exact: true }).click();
      await expect(invite).toHaveURL(new URL('/flutter/', baseURL).toString(), { timeout: 30_000 });
      await enableFlutterSemantics(invite);
      await expect(invite.getByText('No active plan.')).toBeVisible({ timeout: 30_000 });
      const guestSession = await (await guest.request.get('/api/v1/auth/session')).json();
      expect(guestSession.owner).toBe(false);
      await invite.goto('/flutter/settings/invitations');
      await enableFlutterSemantics(invite);
      await expect(invite.getByText('Only the account owner can invite people.')).toBeVisible();
      await expect(invite.getByRole('button', { name: 'Create invitation' })).toHaveCount(0);
    } finally {
      await guest.close();
    }
  });

});
