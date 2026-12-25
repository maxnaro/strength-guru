import { expect, type Page } from '@playwright/test';
import { test } from './fixtures';
import { anyDay, dayName, enableFlutterSemantics, expectSynced, firstSavedSet, reseed } from './helpers';

async function workoutField(page: Page, name: string) {
  const field = page.getByRole('textbox', { name, exact: true });
  await field.click();
  return field.and(page.locator('input[autocorrect=on]:focus'));
}

test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));

test('reopens on today while explicit session links still work', async ({ page }) => {
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: anyDay }).first().click();
  await page.getByRole('button', { name: /^Tue,/ }).click();
  await expect(page).toHaveURL(/w=0&d=1/);
  const link = page.url();

  await page.reload();
  await enableFlutterSemantics(page);
  await expect(page).toHaveURL('/');
  await page.goto('/plan');
  await page.goto(link);
  await enableFlutterSemantics(page);
  await expect(page.getByRole('button', { name: dayName('Tue', 1) })).toBeVisible();

  await page.reload();
  await enableFlutterSemantics(page);
  await expect(page).toHaveURL('/');
});

for (const opened of ['selected in the app', 'opened from a link'] as const) {
  test(`signing in again handles a day ${opened}`, async ({ page, context }) => {
    await page.goto('/log?week=0&day=0');
    await enableFlutterSemantics(page);
    await page.getByRole('button', { name: anyDay }).first().click();
    await page.getByRole('button', { name: /^Tue,/ }).click();
    await expect(page).toHaveURL(/w=0&d=1/);
    const link = page.url();
    if (opened === 'opened from a link') await page.goto('/plan');

    await context.clearCookies();
    await page.evaluate(() => localStorage.removeItem('strength-guru-account-session'));
    if (opened === 'opened from a link') await page.goto(link);
    else await page.reload();
    await enableFlutterSemantics(page);
    await Promise.all([
      page.waitForEvent('load'),
      page.getByRole('button', { name: 'Sign in', exact: true }).click(),
    ]);
    await enableFlutterSemantics(page);
    await expect(page.getByRole('button', { name: anyDay }).first()).toBeAttached();
    await expect(page).toHaveURL(opened === 'opened from a link' ? link : '/');
  });
}

test('rejects fractional reps without syncing a set', async ({ page, request }) => {
  const initial = await (await request.get('/api/v1/sync')).json();
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);

  const log = page.getByRole('button', { name: 'Log set 1', exact: true });
  await (await workoutField(page, 'Reps')).fill('11.5');
  await log.click();
  const problem = /Enter a whole number of reps between 1 and 50/;
  const validationError = page.getByText(problem).or(page.getByRole('group', { name: problem })).first();
  await expect(validationError).toBeAttached();
  const synced = await (await request.get('/api/v1/sync')).json();
  expect(synced.snapshot.set_entries.length).toBe(initial.snapshot.set_entries.length);
});

test('preserves an inline set draft across day and week navigation', async ({ page, request }) => {
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);

  const log = page.getByRole('button', { name: 'Log set 1', exact: true });
  await (await workoutField(page, 'Reps')).fill('11');
  await page.getByRole('button', { name: anyDay }).first().click();
  await page.getByRole('button', { name: /^Tue,/ }).click();
  await expect(page).toHaveURL(/w=0&d=1(?:&|$)/);
  await page.getByRole('button', { name: anyDay }).first().click();
  await page.getByRole('button', { name: 'WEEK 2', exact: true }).click();
  await expect(page).toHaveURL(/w=1&d=1(?:&|$)/);
  await expect(page.getByRole('button', { name: dayName('Tue', 2) })).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL(/w=0&d=1(?:&|$)/);
  await page.goForward();
  await expect(page).toHaveURL(/w=1&d=1(?:&|$)/);
  await page.goBack();
  await page.goBack();
  await expect(page).toHaveURL(/week=0&day=0/);
  await expect(page.getByRole('button', { name: dayName('Mon', 1) })).toBeVisible();
  await expect(await workoutField(page, 'Reps')).toHaveValue('11');

  const refreshed = page.waitForResponse(response => response.url().endsWith('/api/v1/auth/session'));
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  expect((await refreshed).ok()).toBeTruthy();
  await (await workoutField(page, 'RIR')).fill('2');
  await log.click();
  await expect(page.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
  await expect.poll(async () => {
    const state = await (await request.get('/api/v1/sync')).json();
    return state.snapshot.set_entries.some((entry: any) => entry.reps === 11 && entry.rir === 2);
  }).toBe(true);
  await page.getByRole('button', { name: firstSavedSet }).click();
  await expect(page.getByRole('button', { name: /^Save (changes|set 1)$/ })).toBeVisible();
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
    await guest.route('**/authorize?*', async route => {
      await expect.poll(async () => (await guest.cookies(baseURL)).map(({ name }) => name)).toContain('sg_oidc');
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
    await expect(invite.getByText('Set up your first plan')).toBeVisible({ timeout: 30_000 });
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
  const entries = async (): Promise<{ id: string }[]> => {
    const response = await request.get('/api/v1/sync');
    expect(response.ok()).toBe(true);
    return (await response.json()).snapshot.set_entries;
  };
  const initialIds = new Set((await entries()).map(entry => entry.id));
  const savedSet = /^Set 1 saved.*27\.5 kg × 9 · 1 RIR|^Set 1, 27\.5 kilograms, 9 reps, 1 RIR/;

  await page.goto(workout);
  await enableFlutterSemantics(page);
  await expectSynced(page);
  await expect.poll(() => page.evaluate(() =>
    navigator.serviceWorker.controller?.scriptURL,
  )).toBe(new URL('/sw.js', baseURL).href);

  await context.setOffline(true);
  await (await workoutField(page, 'Weight (kg)')).fill('27.5');
  await (await workoutField(page, 'Reps')).fill('9');
  await (await workoutField(page, 'RIR')).fill('1');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(page.getByRole('button', { name: /^\d+ pending$/ })).toBeAttached();
  await page.getByRole('button', { name: savedSet }).click();
  await (await workoutField(page, 'Reps')).fill('12');
  await page.getByRole('button', { name: 'Cancel', exact: true }).click();
  await expect(page.getByRole('button', { name: savedSet })).toBeAttached();
  await page.close();

  const reopened = await context.newPage();
  await reopened.goto(workout, { waitUntil: 'domcontentloaded' });
  await enableFlutterSemantics(reopened);
  await expect(reopened.getByRole('button', { name: /^\d+ pending$/ })).toBeAttached();
  await expect(reopened.getByRole('button', { name: savedSet })).toHaveAccessibleName(/Queued|pending/);
  expect(await entries()).toHaveLength(initialIds.size);

  const setAttempts: string[] = [];
  if (browserName === 'chromium') {
    await context.route('**/api/v1/commands', async route => {
      const command = route.request().postDataJSON();
      if (command.type !== 'upsertSetEntry') return route.continue();
      setAttempts.push(command.operationId);
      if (setAttempts.length > 1) return route.continue();
      const response = await route.fetch();
      expect(response.ok()).toBe(true);
      await route.abort('failed');
    });
  }
  await context.setOffline(false);
  await expectSynced(reopened);
  if (browserName === 'chromium') {
    expect(setAttempts.length).toBeGreaterThanOrEqual(2);
    expect(setAttempts[0]).toBeTruthy();
    expect(new Set(setAttempts).size).toBe(1);
  }
  await expect(reopened.getByRole('button', { name: savedSet })).toHaveCount(1);
  const synced = await entries();
  expect(synced).toHaveLength(initialIds.size + 1);
  expect(synced.filter(entry => !initialIds.has(entry.id))).toEqual([
    expect.objectContaining({ set_index: 0, weight: 27.5, reps: 9, rir: 1 }),
  ]);
});

test('keeps a running rest through an offline reload and syncs the set once', async ({ page, context, request, baseURL }) => {
  const entries = async (): Promise<{ id: string }[]> =>
    (await (await request.get('/api/v1/sync')).json()).snapshot.set_entries;
  const initialIds = new Set((await entries()).map(entry => entry.id));
  const savedSet = page.getByRole('button', { name: /^Set 1 saved.*27\.5 kg × 9 · 1 RIR|^Set 1, 27\.5 kilograms, 9 reps, 1 RIR/ });
  const timeLeft = page.getByText(/^Rest time left/)
    .or(page.getByRole('group', { name: /^Rest time left/ })).first();
  const secondsLeft = async () => {
    const label = await timeLeft.getAttribute('aria-label') ?? await timeLeft.textContent();
    const [, minutes, seconds] = label!.match(/(\d+):(\d\d)/)!;
    return Number(minutes) * 60 + Number(seconds);
  };

  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  await expectSynced(page);
  await expect.poll(() => page.evaluate(() =>
    navigator.serviceWorker.controller?.scriptURL,
  )).toBe(new URL('/sw.js', baseURL).href);
  await context.setOffline(true);
  await (await workoutField(page, 'Weight (kg)')).fill('27.5');
  await (await workoutField(page, 'Reps')).fill('9');
  await (await workoutField(page, 'RIR')).fill('1');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(timeLeft).toBeAttached();
  const before = await secondsLeft();

  await page.reload({ waitUntil: 'domcontentloaded' });
  await enableFlutterSemantics(page);
  await page.goto('/?w=0&d=0', { waitUntil: 'domcontentloaded' });
  await enableFlutterSemantics(page);
  await expect(timeLeft).toBeAttached();
  const restored = await secondsLeft();
  expect(restored).toBeGreaterThan(0);
  expect(restored).toBeLessThanOrEqual(before);
  await expect(savedSet).toHaveCount(1);

  await context.setOffline(false);
  await expectSynced(page);
  await expect(savedSet).toHaveCount(1);
  const added = (await entries()).filter(entry => !initialIds.has(entry.id));
  expect(added).toEqual([
    expect.objectContaining({ set_index: 0, weight: 27.5, reps: 9, rir: 1 }),
  ]);
});

test('holds one screen wake request while resting on the visible workout', async ({ page }) => {
  await page.addInitScript(() => {
    type Lock = { onrelease?: (event: Event) => void; release: () => Promise<void> };
    const held = new Set<Lock>();
    let newest: Lock | undefined;
    Object.assign(window, {
      heldWakeLocks: () => held.size,
      loseWakeLock: () => {
        held.clear();
        newest?.onrelease?.(new Event('release'));
      },
    });
    Object.defineProperty(navigator, 'wakeLock', {
      value: {
        request: async () => {
          const lock: Lock = { release: async () => { held.delete(lock); } };
          held.add(lock);
          newest = lock;
          return lock;
        },
      },
    });
  });
  const held = () => page.evaluate(() => (window as any).heldWakeLocks());
  const setVisibility = (state: DocumentVisibilityState) => page.evaluate(state => {
    Object.defineProperty(document, 'visibilityState', { configurable: true, value: state });
    document.dispatchEvent(new Event('visibilitychange'));
  }, state);

  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  await expectSynced(page);
  expect(await held()).toBe(0);
  await (await workoutField(page, 'Weight (kg)')).fill('27.5');
  await (await workoutField(page, 'Reps')).fill('9');
  await (await workoutField(page, 'RIR')).fill('1');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect.poll(held).toBe(1);
  await page.getByRole('button', { name: 'Add 15 seconds of rest', exact: true }).click();
  await expect.poll(held).toBe(1);
  await page.evaluate(() => (window as any).loseWakeLock());
  await expect.poll(held).toBe(1);

  await setVisibility('hidden');
  await expect.poll(held).toBe(0);
  await setVisibility('visible');
  await expect.poll(held).toBe(1);
  await page.getByRole('button', { name: 'Skip rest', exact: true }).click();
  await expect.poll(held).toBe(0);
});

test.describe('on a phone', () => {
  test.use({ viewport: { width: 393, height: 852 } });

  test('logs a set offline without moving the button and syncs it once', async ({ page, context, request }) => {
    const entries = async (): Promise<{ id: string }[]> =>
      (await (await request.get('/api/v1/sync')).json()).snapshot.set_entries;
    const initialIds = new Set((await entries()).map(entry => entry.id));
    const log = (set: number) => page.getByRole('button', { name: `Log set ${set}`, exact: true });

    await page.goto('/?w=0&d=0');
    await enableFlutterSemantics(page);
    await expectSynced(page);
    await context.setOffline(true);
    await (await workoutField(page, 'Weight (kg)')).fill('27.5');
    await (await workoutField(page, 'Reps')).fill('9');
    await (await workoutField(page, 'RIR')).fill('1');
    const before = await log(1).boundingBox();
    expect(before).not.toBeNull();
    await log(1).click();
    await expect.poll(() => log(2).boundingBox()).toEqual(before);
    await expect(page.getByRole('button', { name: 'Skip rest', exact: true })).toBeAttached();
    await expect(page.getByRole('button', { name: firstSavedSet })).toHaveCount(1);
    expect(await entries()).toHaveLength(initialIds.size);

    await context.setOffline(false);
    await expectSynced(page);
    await expect(page.getByRole('button', { name: firstSavedSet })).toHaveCount(1);
    expect((await entries()).filter(entry => !initialIds.has(entry.id))).toEqual([
      expect.objectContaining({ set_index: 0, weight: 27.5, reps: 9, rir: 1 }),
    ]);
  });

  test('changes the day with the arrows above the tabs', async ({ page }) => {
    await page.goto('/?w=0&d=0');
    await enableFlutterSemantics(page);
    const previous = page.getByRole('button', { name: 'Previous day', exact: true });
    const next = page.getByRole('button', { name: 'Next day', exact: true });
    await expect(page.getByRole('button', { name: dayName('Mon', 1) })).toBeVisible();
    await expect(previous).toBeDisabled();
    const day = await next.boundingBox();
    const tabs = await page.getByRole('button', { name: 'Workout', exact: true }).boundingBox();
    expect(day!.y + day!.height).toBeLessThanOrEqual(tabs!.y + 1);

    await next.click();
    await expect(page).toHaveURL(/w=0&d=1(?:&|$)/);
    await expect(page.getByRole('button', { name: dayName('Tue', 1) })).toBeVisible();
    await previous.click();
    await expect(page).toHaveURL(/w=0&d=0(?:&|$)/);
    await expect(page.getByRole('button', { name: dayName('Mon', 1) })).toBeVisible();
  });
});

test('compares the matching set from the previous session while prefilling the prescription', async ({ page }) => {
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  const log = (set: number) => page.getByRole('button', { name: 'Log set ' + set, exact: true });
  const labelled = (name: RegExp) => page.getByText(name)
    .or(page.getByRole('group', { name }))
    .or(page.getByRole('button', { name })).first();
  const duplicateSaveGuardMs = 400;
  for (const [set, reps] of [[1, '6'], [2, '11']] as const) {
    await (await workoutField(page, 'Reps')).fill(reps);
    await log(set).click();
    await expect(log(set + 1)).toBeVisible();
    if (set === 1) {
      await expect(page.getByRole('button', { name: 'Skip rest', exact: true })).toBeAttached();
      await page.waitForTimeout(duplicateSaveGuardMs);
    }
  }

  await page.getByRole('button', { name: anyDay }).first().click();
  await page.getByRole('button', { name: 'WEEK 2', exact: true }).click();
  await expect(labelled(/Last: — x 6 · RIR/)).toBeVisible();
  await log(1).click();
  await expect(log(2)).toBeVisible();
  await expect(labelled(/TARGET 12 reps · 2 RIR/)).toBeVisible();
  await expect(labelled(/Last: — x 11 · RIR/)).toBeVisible();
  await expect(await workoutField(page, 'Reps')).toHaveValue('12');
});

test('restores an inline set after switching exercises and cancels an edit without a second sync record', async ({ page, request }) => {
  const entries = async () => (await (await request.get('/api/v1/sync')).json()).snapshot.set_entries;
  const initial = await entries();
  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  const values = [['Weight (kg)', '27.5'], ['Reps', '9'], ['RIR', '1']];
  for (const [name, value] of values) await (await workoutField(page, name)).fill(value);
  await page.getByRole('button', { name: /^Barbell Shoulder Press/ }).click();
  await page.getByRole('button', { name: /^Dips/ }).click();
  for (const [name, value] of values) await expect(await workoutField(page, name)).toHaveValue(value);
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  const saved = page.getByRole('button', { name: /^Set 1 saved.*27\.5 kg × 9 · 1 RIR|^Set 1, 27\.5 kilograms, 9 reps, 1 RIR/ });
  await saved.click();
  await (await workoutField(page, 'Reps')).fill('12');
  await page.getByRole('button', { name: 'Cancel', exact: true }).click();
  await expect(saved).toBeVisible();
  await expect.poll(async () => (await entries()).length).toBe(initial.length + 1);
  expect(await entries()).toContainEqual(expect.objectContaining({ weight: 27.5, reps: 9, rir: 1 }));
});

test('switching exercises preserves empty and incomplete fields', async ({ page }) => {
  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  await (await workoutField(page, 'Reps')).fill('');
  await (await workoutField(page, 'RIR')).fill('1.');
  await page.getByRole('button', { name: /^Barbell Shoulder Press/ }).click();
  await page.getByRole('button', { name: /^Dips/ }).click();
  await expect(await workoutField(page, 'Reps')).toHaveValue('');
  await expect(await workoutField(page, 'RIR')).toHaveValue('1.');
});

test('types spaces into a text field after buttons were tapped', async ({ page }) => {
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await page.getByRole('button', { name: 'Progress', exact: true }).click();
  const search = page.getByRole('textbox', { name: 'Search exercises' });
  await search.click();
  await page.keyboard.type('press shoulder');
  await expect(search).toHaveValue('press shoulder');
});
