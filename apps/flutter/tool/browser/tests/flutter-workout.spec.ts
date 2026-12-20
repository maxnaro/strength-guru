import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));

test('reopens on today while explicit session links still work', async ({ page }) => {
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: /^Tue,/ }).click();
  await expect(page).toHaveURL(/w=0&d=1/);
  const link = page.url();

  await page.reload();
  await enableFlutterSemantics(page);
  await expect(page).toHaveURL('/');
  await page.goto('/plan');
  await page.goto(link);
  await enableFlutterSemantics(page);
  await expect(page.getByText(/WEEK 1 · Tuesday/)).toBeVisible();
});

test('preserves a stepper draft across day and week navigation', async ({ page, request }) => {
  const initial = await (await request.get('/api/v1/sync')).json();
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);

  const editReps = page.getByRole('button', { name: /^Edit REPS/ }).first();
  const editor = page.locator('input:focus');
  const accept = page.getByRole('button', { name: 'OK', exact: true });
  await editReps.click();
  await editor.fill('11.5');
  await accept.click();
  await expect(page.getByText('Enter a whole number of reps between 1 and 50.')).toBeAttached();
  const synced = await (await request.get('/api/v1/sync')).json();
  expect(synced.snapshot.set_entries.length).toBe(initial.snapshot.set_entries.length);

  const dialog = page.getByRole('alertdialog');
  const cancel = dialog.getByRole('button', { name: 'Cancel', exact: true });
  await cancel.click();
  await expect(dialog).toBeHidden();
  await editReps.click();
  await editor.fill('11');
  await accept.click();
  await expect(dialog).toBeHidden();
  await page.getByRole('button', { name: /^Tue,/ }).click();
  await expect(page).toHaveURL(/w=0&d=1(?:&|$)/);
  await page.getByRole('button', { name: 'WEEK 2', exact: true }).click();
  await expect(page).toHaveURL(/w=1&d=1(?:&|$)/);
  await expect(page.getByText(/WEEK 2 · Tuesday/)).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL(/w=0&d=1(?:&|$)/);
  await page.goForward();
  await expect(page).toHaveURL(/w=1&d=1(?:&|$)/);
  await page.goBack();
  await page.goBack();
  await expect(page).toHaveURL(/week=0&day=0/);
  await expect(page.getByText(/WEEK 1 · Monday/)).toBeVisible();
  await editReps.click();
  await expect(editor).toHaveValue('11');
  await cancel.click();

  const refreshed = page.waitForResponse(response => response.url().endsWith('/api/v1/auth/session'));
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  expect((await refreshed).ok()).toBeTruthy();
  await page.getByRole('button', { name: 'Adjust RIR 2', exact: true }).click();
  await page.getByRole('button', { name: 'RIR 2', exact: true }).click();
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
  await expect.poll(async () => {
    const state = await (await request.get('/api/v1/sync')).json();
    return state.snapshot.set_entries.some((entry: any) => entry.reps === 11 && entry.rir === 2);
  }).toBe(true);
  await page.getByRole('button', { name: /^Set 1 saved/ }).click();
  await expect(page.getByRole('button', { name: 'Save set 1', exact: true })).toBeVisible();
});

test('redirects retired workout routes to the workout log', async ({ page, baseURL }) => {
  for (const retired of ['today', 'overview', 'history/exercise']) {
    await page.goto(`/${retired}?week=0&day=0`);
    await enableFlutterSemantics(page);
    await expect(page).toHaveURL(new URL('/?week=0&day=0', baseURL).toString());
    await expect(page.getByRole('button', { name: 'Workout', exact: true })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Plan', exact: true })).toBeVisible();
    await expect(page.getByRole('button', { name: /^(TODAY|HISTORY)$/ })).toHaveCount(0);
  }
});

test('owners create, copy, and revoke invitations and an invited guest opens a separate account', async ({ page, browser, baseURL, browserName }) => {
  await page.goto('/settings/invitations');
  await enableFlutterSemantics(page);

  const create = async () => {
    const response = page.waitForResponse(r => r.url().endsWith('/api/v1/auth/invites') && r.request().method() === 'POST');
    await page.getByRole('button', { name: 'Create invitation', exact: true }).click();
    const created = await response;
    expect(created.status()).toBe(201);
    const url = new URL((await created.json()).url);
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
  await expect(page.getByText(/Revoked/).or(
    page.getByRole('group', { name: /Revoked/ }),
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
    await expect(invite).toHaveURL(new URL('/', baseURL).toString(), { timeout: 30_000 });
    await enableFlutterSemantics(invite);
    await expect(invite.getByText('No active plan.')).toBeVisible({ timeout: 30_000 });
    const guestSession = await (await guest.request.get('/api/v1/auth/session')).json();
    expect(guestSession.owner).toBe(false);
    await invite.goto('/settings/invitations');
    await enableFlutterSemantics(invite);
    await expect(invite.getByText('Only the account owner can invite people.')).toBeVisible();
    await expect(invite.getByRole('button', { name: 'Create invitation' })).toHaveCount(0);
  } finally {
    await guest.close();
  }
});

test('syncs an offline set once after the workout closes and reopens', async ({ page, context, request, browserName, baseURL }) => {
  const workout = '/?w=0&d=0';
  const entries = async () => {
    const response = await request.get('/api/v1/sync');
    expect(response.ok()).toBe(true);
    return (await response.json()).snapshot.set_entries;
  };
  const initialCount = (await entries()).length;

  await page.goto(workout);
  await enableFlutterSemantics(page);
  await expect(page.getByRole('button', { name: 'Synced', exact: true })).toBeAttached();
  await expect.poll(() => page.evaluate(() =>
    navigator.serviceWorker.controller?.scriptURL,
  )).toBe(new URL('/sw.js', baseURL).href);

  await context.setOffline(true);
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(page.getByRole('button', { name: /changes? pending sync/ })).toBeAttached();
  await expect(page.getByRole('button', { name: /^Set 1 saved/ })).toBeAttached();
  await page.close();

  const reopened = await context.newPage();
  await reopened.goto(workout, { waitUntil: 'domcontentloaded' });
  await enableFlutterSemantics(reopened);
  await expect(reopened.getByRole('button', { name: /changes? pending sync/ })).toBeAttached();
  await expect(reopened.getByRole('button', { name: /^Set 1 saved/ })).toBeAttached();
  expect(await entries()).toHaveLength(initialCount);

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
  await expect(reopened.getByRole('button', { name: 'Synced', exact: true })).toBeAttached();
  if (browserName === 'chromium') expect(acknowledgementLost).toBe(true);
  await expect.poll(async () => (await entries()).length).toBe(initialCount + 1);
});

test('prefills each set from its own previous completion', async ({ page }) => {
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  const edit = page.getByRole('button', { name: /^Edit REPS/ }).first();
  const input = page.locator('input:focus');
  const log = (set: number) => page.getByRole('button', { name: 'Log set ' + set, exact: true });
  for (const [set, reps] of [[1, '6'], [2, '11']]) {
    await edit.click();
    await input.fill(reps);
    await page.getByRole('button', { name: 'OK', exact: true }).click();
    await log(set).click();
    await expect(log(set + 1)).toBeVisible();
  }

  await page.getByRole('button', { name: 'WEEK 2', exact: true }).click();
  await expect(page.getByRole('group', { name: /Last: — x 6 · RIR/ })).toBeVisible();
  await log(1).click();
  await expect(log(2)).toBeVisible();
  await expect(page.getByRole('group', { name: /Last: — x 11 · RIR/ })).toBeVisible();
  await edit.click();
  await expect(input).toHaveValue('11');
});
