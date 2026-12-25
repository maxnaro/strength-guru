import { expect, type Page } from '@playwright/test';
import { signIn, test } from './fixtures';
import { enableFlutterSemantics, firstSavedSet, reseed } from './helpers';

const measurement = '83.75';

async function fill(page: Page, name: string, value: string) {
  const field = page.getByRole('textbox', { name, exact: true });
  await field.click();
  await field.and(page.locator('input[autocorrect=on]:focus')).fill(value);
}

const storedKeys = (page: Page) => page.evaluate(() => new Promise<string[]>((resolve, reject) => {
  const open = indexedDB.open('strength-guru-workflows');
  open.onerror = () => reject(open.error);
  open.onsuccess = () => {
    const drafts = open.result.transaction('drafts').objectStore('drafts');
    const all = drafts.getAll();
    const keys = drafts.getAllKeys();
    all.onsuccess = () => keys.onsuccess = () => resolve(
      keys.result.map(String).filter((key, i) => key.endsWith(':body-weight') && all.result[i]?.enabled),
    );
  };
}));

test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));

test('keeps body weight in this browser, per account, until sign-out', async ({ page, request, context, baseURL }, testInfo) => {
  const sent: string[] = [];
  context.on('request', outgoing => sent.push(outgoing.url() + (outgoing.postData() ?? '')));

  await page.goto('/profile');
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: /^Body weight/ }).click();
  await expect(page.getByText('What is stored')).toBeVisible();
  await testInfo.attach('body-weight-opt-in', { body: await page.screenshot(), contentType: 'image/png' });
  await page.getByRole('button', { name: 'Turn on body weight', exact: true }).click();
  await page.locator('input[aria-label="Body weight (kg)"]').fill(measurement);
  await page.getByRole('button', { name: 'Add measurement', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Export file', exact: true })).toBeVisible();
  await testInfo.attach('body-weight-entry', { body: await page.screenshot(), contentType: 'image/png' });
  expect(await storedKeys(page)).toHaveLength(1);

  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  await fill(page, 'Weight (kg)', '10');
  await fill(page, 'Reps', '8');
  await fill(page, 'RIR', '2');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(page.getByRole('button', { name: firstSavedSet })).toBeVisible();
  await expect.poll(async () =>
    (await (await request.get('/api/v1/sync')).json()).snapshot.set_entries.length,
  ).toBe(1);

  const synced = await (await request.get('/api/v1/sync')).text();
  const backup = await request.get('/api/v1/backups');
  expect(backup.ok()).toBe(true);
  expect(synced).not.toContain(measurement);
  expect((await backup.body()).includes(measurement)).toBe(false);
  expect(sent.filter(entry => entry.includes(measurement))).toEqual([]);

  const other = await context.browser()!.newContext({ baseURL, storageState: await context.storageState() });
  await other.clearCookies();
  await signIn(other.request, baseURL!, `body-weight-${crypto.randomUUID()}`);
  const otherPage = await other.newPage();
  await otherPage.goto('/profile');
  await enableFlutterSemantics(otherPage);
  await otherPage.getByRole('button', { name: /^Body weight/ }).click();
  await expect(otherPage.getByRole('button', { name: 'Turn on body weight', exact: true })).toBeVisible();
  await other.close();

  await page.setViewportSize({ width: page.viewportSize()!.width, height: 1800 });
  await page.goto('/profile');
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: 'Sign out', exact: true }).click();
  await page.getByRole('button', { name: 'Sign out', exact: true }).last().click();
  await expect(page.getByRole('button', { name: 'Sign in', exact: true })).toBeVisible();
  expect(await storedKeys(page)).toEqual([]);
});
