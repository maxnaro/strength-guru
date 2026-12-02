import { expect } from '@playwright/test';
import { signIn, test } from './fixtures';
import { ready } from './helpers';

test.use({ serviceWorkers: 'block' });

const snapshot = async (request: any) => (await (await request.get('/api/v1/sync')).json()).snapshot;

test('theme auto follows system', async ({ page }) => {
  await page.addInitScript(() => localStorage.removeItem('sg-theme'));
  await page.emulateMedia({ colorScheme: 'light' });
  await ready(page, '/settings');
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'light');
  await page.emulateMedia({ colorScheme: 'dark' });
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
});

test('theme persists', async ({ page }) => {
  await page.addInitScript(() => { if (!sessionStorage.getItem('seeded')) { localStorage.removeItem('sg-theme'); sessionStorage.setItem('seeded', '1'); } });
  await page.emulateMedia({ colorScheme: 'light' });
  await ready(page, '/settings');
  await page.getByRole('button', { name: /^Theme/ }).click();
  await page.getByRole('radio', { name: 'Dark' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await page.reload();
  await expect(page.locator('html')).toHaveAttribute('data-theme', 'dark');
  await expect(page.getByRole('button', { name: /^Theme/ })).toContainText('Dark');
  await page.getByRole('button', { name: /^Theme/ }).click();
  await page.getByRole('radio', { name: 'Auto' }).click();
});

test('rows, footer and removed legacy export', async ({ page }) => {
  await ready(page, '/settings');
  await expect(page.locator('main h1')).toHaveText('Settings');
  for (const name of ['Theme', 'Sync now', 'Save backup', 'Restore from file…', 'Invitations', 'Sign out', 'Wipe all data', 'Force reseed'])
    await expect(page.getByRole('button', { name: new RegExp(`^${name}`) }).or(page.getByRole('link', { name: new RegExp(`^${name}`) }))).toBeVisible();
  await expect(page.getByText(/^StrengthGuru \d+\.\d+\.\d+ · \S+$/)).toBeVisible();
  await expect(page.getByText('Export previous app data')).toHaveCount(0);
});

test('wipe requires confirmation', async ({ page, request }) => {
  await ready(page, '/settings');
  const before = (await snapshot(request)).set_entries.length;
  const meso = (await snapshot(request)).mesocycles.length;
  await page.getByRole('button', { name: /^Wipe all data/ }).click();
  const dialog = page.getByRole('dialog', { name: 'Wipe all data?' });
  await expect(dialog).toContainText('Deletes every plan, session and logged set on the server.');
  await dialog.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  const after = await snapshot(request);
  expect(after.set_entries.length).toBe(before);
  expect(after.mesocycles.length).toBe(meso);
});

test('force reseed asks first and restores the seed', async ({ page, request }) => {
  await ready(page, '/settings');
  await page.getByRole('button', { name: /^Force reseed/ }).click();
  const dialog = page.getByRole('dialog', { name: 'Force reseed?' });
  await expect(dialog).toContainText('Replaces your exercise library and demo data with the seed.');
  await dialog.getByRole('button', { name: 'Cancel' }).click();
  await page.getByRole('button', { name: /^Force reseed/ }).click();
  await page.getByRole('dialog', { name: 'Force reseed?' }).getByRole('button', { name: 'Force reseed' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect.poll(async () => (await snapshot(request)).mesocycles.some((m: any) => m.is_active)).toBe(true);
});

test('wipe confirmed deletes data, then reseed restores it', async ({ page, request }) => {
  await ready(page, '/settings');
  try {
    await page.getByRole('button', { name: /^Wipe all data/ }).click();
    await page.getByRole('dialog', { name: 'Wipe all data?' }).getByRole('button', { name: 'Wipe all data' }).click();
    await expect(page.getByRole('dialog')).toHaveCount(0);
    await expect.poll(async () => (await snapshot(request)).mesocycles.length).toBe(0);
  } finally {
    await page.getByRole('button', { name: /^Force reseed/ }).click();
    await page.getByRole('dialog', { name: 'Force reseed?' }).getByRole('button', { name: 'Force reseed' }).click();
    await expect.poll(async () => (await snapshot(request)).mesocycles.some((m: any) => m.is_active)).toBe(true);
  }
});

test('sync now runs and a pending backup is refused', async ({ page, context }) => {
  await ready(page, '/settings');
  await page.getByRole('button', { name: /^Sync now/ }).click();
  await expect(page.getByRole('button', { name: /^Sync now/ })).toContainText('synced');
  await context.route('**/api/v1/commands', route => route.abort());
  await page.goto('/?w=0&d=0');
  await page.getByRole('button', { name: /^Log set \d+$/ }).first().click();
  await expect(page.locator('[data-sync-state="pending"], [data-sync-state="offline"]')).toBeAttached();
  await page.goto('/settings');
  await page.getByRole('button', { name: /^Save backup/ }).click();
  await expect(page.getByRole('alert')).toContainText('Sync or resolve pending changes before backing up.');
  await context.unroute('**/api/v1/commands');
  await page.getByRole('button', { name: /^Sync now/ }).click();
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached({ timeout: 30_000 });
});

test('a screen error clears when leaving that screen', async ({ page, context }) => {
  await context.route('**/api/v1/commands', route => route.abort());
  await ready(page, '/?w=0&d=1');
  await page.getByRole('button', { name: /^Log set \d+$/ }).first().click();
  await expect(page.locator('[data-sync-state="pending"], [data-sync-state="offline"]')).toBeAttached();
  await page.goto('/settings');
  await expect(page.getByRole('button', { name: /^Sync now/ })).toContainText(/\d+ pending|Offline · \d+/);
  await page.getByRole('button', { name: /^Save backup/ }).click();
  await expect(page.getByRole('alert')).toContainText('Sync or resolve pending changes before backing up.');
  await page.getByRole('link', { name: 'Back' }).click();
  await expect(page.locator('main h1').first()).toBeVisible();
  await expect(page.getByRole('alert')).toHaveCount(0);
  await context.unroute('**/api/v1/commands');
  await page.goto('/settings');
  await page.getByRole('button', { name: /^Sync now/ }).click();
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached({ timeout: 30_000 });
});

test('owner creates, copies and revokes an invitation', async ({ page, context }) => {
  await context.grantPermissions(['clipboard-read', 'clipboard-write']);
  await ready(page, '/settings');
  await page.getByRole('link', { name: /^Invitations/ }).click();
  await expect(page.locator('main h1')).toHaveText('Invitations');
  await page.getByRole('button', { name: 'Create invitation' }).click();
  const link = page.getByLabel('Invitation link');
  await expect(link).toHaveValue(/\/invite#/);
  await page.getByRole('button', { name: 'Copy invitation link' }).click();
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(await link.inputValue());
  const revoke = page.getByRole('button', { name: 'Revoke invitation' }).first();
  await revoke.click();
  await page.getByRole('dialog', { name: 'Revoke invitation?' }).getByRole('button', { name: 'Revoke' }).click();
  await expect(page.getByText(/^revoked/).first()).toBeVisible();
});

test('invitations hidden for non-owner', async ({ browser, baseURL, request }) => {
  const origin = baseURL!;
  const owner = (await (await request.get('/api/v1/auth/session')).json());
  const invitation = await request.post('/api/v1/auth/invites', { headers: { origin, 'x-strength-guru-account': owner.accountId }, data: {} });
  expect(invitation.status()).toBe(201);
  const token = new URL((await invitation.json()).url).hash.slice(1);
  const guest = await browser.newContext({ baseURL, serviceWorkers: 'block' });
  try {
    expect((await signIn(guest.request, origin, `settings-guest-${Date.now()}`, token)).ok()).toBeTruthy();
    const page = await guest.newPage();
    await ready(page, '/settings');
    await expect(page.getByRole('button', { name: /^Sign out/ })).toBeVisible();
    await expect(page.getByText(/^Invitations/)).toHaveCount(0);
  } finally {
    await guest.close();
  }
});
