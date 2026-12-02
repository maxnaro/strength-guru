import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { signIn } from './fixtures';

const accountHeaders = (accountId: string, origin: string) => ({
  'x-strength-guru-account': accountId,
  origin,
});

test('sign-in isolates training and backups across accounts', async ({ browser, baseURL }) => {
  const origin = baseURL!;
  const owner = await browser.newContext({ baseURL });
  const guest = await browser.newContext({ baseURL });
  try {
    expect((await guest.request.get('/api/v1/sync')).status()).toBe(401);

    const ownerSession = await signIn(owner.request, origin);
    expect(ownerSession.ok()).toBeTruthy();
    const a = await ownerSession.json();
    expect(a).toMatchObject({ owner: true, legacyOwner: true });
    const ownerHeaders = accountHeaders(a.accountId, origin);
    const created = await owner.request.post('/api/v1/auth/invites', { headers: ownerHeaders, data: {} });
    expect(created.status()).toBe(201);
    const link = new URL((await created.json()).url);
    expect(link.pathname).toBe('/invite');

    await guest.route('**/authorize?*', route => {
      const destination = new URL(route.request().url());
      destination.searchParams.set('test_subject', 'invited-guest');
      return route.continue({ url: destination.toString() });
    });
    const page = await guest.newPage();
    await page.goto(link.toString());
    await expect(page.getByText('Sign in to accept your invitation.')).toBeVisible();
    await page.getByRole('button', { name: 'Sign in', exact: true }).click();
    await expect(page.locator('[data-sync-state]')).toBeAttached();
    const guestSession = await guest.request.get('/api/v1/auth/session');
    expect(guestSession.ok()).toBeTruthy();
    const b = await guestSession.json();
    expect(b).toMatchObject({ owner: false, legacyOwner: false });
    expect(b.accountId).not.toBe(a.accountId);

    const guestHeaders = accountHeaders(b.accountId, origin);
    const guestSync = await guest.request.get('/api/v1/sync', { headers: guestHeaders });
    expect((await guestSync.json()).snapshot.mesocycles).toEqual([]);
    const ownerSync = await owner.request.get('/api/v1/sync', { headers: ownerHeaders });
    expect((await ownerSync.json()).snapshot.mesocycles.length).toBeGreaterThan(0);
    expect((await guest.request.get('/api/v1/backups', { headers: ownerHeaders })).status()).toBe(409);
    const backup = await owner.request.get('/api/v1/backups', { headers: ownerHeaders });
    expect(backup.ok()).toBeTruthy();
    const staged = await owner.request.post('/api/v1/backups/inspect', {
      headers: { ...ownerHeaders, 'content-type': 'application/vnd.sqlite3' },
      data: await backup.body(),
    });
    expect(staged.ok()).toBeTruthy();
    const foreignRestore = await guest.request.post('/api/v1/backups/restore', {
      headers: guestHeaders,
      data: { token: (await staged.json()).token, confirmed: true },
    });
    expect(await foreignRestore.json()).toMatchObject({ code: 'expired_import' });
    expect((await guest.request.get('/api/v1/auth/invites', { headers: guestHeaders })).status()).toBe(403);

    const used = await owner.request.get('/api/v1/auth/invites', { headers: ownerHeaders });
    expect((await used.json()).invites).toEqual(expect.arrayContaining([expect.objectContaining({ status: 'used' })]));

    expect((await guest.request.post('/api/v1/auth/logout', { headers: guestHeaders, data: {} })).ok()).toBeTruthy();
    expect((await signIn(guest.request, origin, 'invited-guest')).ok()).toBeTruthy();
  } finally {
    await guest.close();
    await owner.close();
  }
});

test('an invited account with no plan sees the empty state', async ({ browser, baseURL }) => {
  const origin = baseURL!;
  const owner = await browser.newContext({ baseURL });
  const guest = await browser.newContext({ baseURL });
  try {
    const a = await (await signIn(owner.request, origin)).json();
    const created = await owner.request.post('/api/v1/auth/invites', {
      headers: accountHeaders(a.accountId, origin),
      data: {},
    });
    const link = new URL((await created.json()).url);
    await guest.route('**/authorize?*', route => {
      const destination = new URL(route.request().url());
      destination.searchParams.set('test_subject', 'empty-plan-guest');
      return route.continue({ url: destination.toString() });
    });
    const page = await guest.newPage();
    await page.goto(link.toString());
    await page.getByRole('button', { name: 'Sign in', exact: true }).click();
    await expect(page.getByText('No active plan.')).toBeVisible();
  } finally {
    await guest.close();
    await owner.close();
  }
});

for (const colorScheme of ['light', 'dark'] as const) {
  test(`sign-in errors meet automated WCAG checks in ${colorScheme} mode`, async ({ browser, baseURL }) => {
    const context = await browser.newContext({ baseURL, colorScheme });
    try {
      const page = await context.newPage();
      await page.addInitScript(theme => localStorage.setItem('sg-theme', theme), colorScheme);
      for (const [code, text] of [
        ['invalid_invitation', 'This invitation has expired or has already been used.'],
        ['invitation_required', 'An invitation is required to create an account.'],
        ['x', 'Sign-in failed. Please try again.'],
      ]) {
        await page.goto(`/?authError=${code}`);
        await expect(page.getByRole('alert')).toHaveText(text);
        const scan = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
        expect(scan.violations.map(v => ({ id: v.id, nodes: v.nodes.map(n => n.target) }))).toEqual([]);
      }
    } finally {
      await context.close();
    }
  });
}
