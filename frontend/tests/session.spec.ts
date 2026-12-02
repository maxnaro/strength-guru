import { test } from './fixtures';
import { expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { ready, monday, reseed } from './helpers';

// Logging edits the shared demo account, so start each test from the seed.
test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));
test.afterAll(async ({ request, baseURL }) => reseed(request, baseURL!));

const weight = (page: Page) => page.getByRole('spinbutton', { name: 'Weight (kg)', exact: true });
const reps = (page: Page) => page.getByRole('spinbutton', { name: 'Reps', exact: true });
const setRow = (page: Page, n: number) =>
  page.getByRole('row').filter({ has: page.getByRole('rowheader', { name: `Set ${n}`, exact: true }) });

test('opens on today with first open set ready', async ({ page }) => {
  const now = new Date();
  const mondayNoon = new Date(now.getFullYear(), now.getMonth(), now.getDate() - ((now.getDay() + 6) % 7), 12);
  await page.clock.setFixedTime(mondayNoon);
  await ready(page);
  await expect(page.locator('main h1').first()).toContainText('Mon');
  await expect(page.getByRole('button', { name: /^Log set \d+$/ })).toBeVisible();
  await expect(weight(page)).toHaveValue(/\d/);
});

test('logs a set and advances', async ({ page }) => {
  await ready(page, '/?w=5&d=1');
  await reps(page).fill('7');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(setRow(page, 1).getByRole('cell').nth(1)).toHaveText('7');
  await expect(page.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
});

test('double tap logs only one set', async ({ page }) => {
  const base = new Date();
  await page.clock.setFixedTime(base);
  await ready(page, '/?w=6&d=3');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  const second = page.getByRole('button', { name: 'Log set 2', exact: true });
  await expect(second).toBeVisible();
  // Time is frozen, so this tap lands inside the cooldown.
  await second.click();
  await expect(page.getByRole('button', { name: /^Edit saved set/ })).toHaveCount(1);
  await expect(second).toBeVisible();
  await page.clock.setFixedTime(new Date(base.getTime() + 500));
  await second.click();
  await expect(page.getByRole('button', { name: 'Edit saved set 2', exact: true })).toBeVisible();
});

test('logging out of order stays in the opened exercise', async ({ page }) => {
  await ready(page, '/?w=5&d=1');
  const second = page.locator('main section').nth(1);
  await second.getByRole('heading').getByRole('button').click();
  await expect(second.getByRole('button', { name: 'Log set 1', exact: true })).toBeVisible();
  await second.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(second.getByRole('button', { name: 'Edit saved set 1', exact: true })).toBeVisible();
  await expect(second.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Log set \d+$/ })).toHaveCount(1);
  await page.waitForTimeout(450); // past the post-log cooldown
  await second.getByRole('button', { name: 'Log set 2', exact: true }).click();
  await expect(second.getByRole('button', { name: 'Log set 3', exact: true })).toBeVisible();
});

test('editing a saved set keeps logging in that exercise', async ({ page }) => {
  await ready(page, '/?w=5&d=1');
  const second = page.locator('main section').nth(1);
  await second.getByRole('heading').getByRole('button').click();
  await second.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(second.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
  await second.getByRole('button', { name: 'Edit saved set 1', exact: true }).click();
  await reps(page).fill('9');
  await page.waitForTimeout(450); // past the post-log cooldown
  await second.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(setRow(page, 1).getByRole('cell').nth(1)).toHaveText('9');
  await expect(second.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
});

test('the last set of an exercise moves on to the next exercise', async ({ page }) => {
  await ready(page, '/?w=5&d=1');
  const sections = page.locator('main section');
  const second = sections.nth(1);
  await second.getByRole('heading').getByRole('button').click();
  const total = Number((await second.locator('.count').textContent())!.split('/')[1]);
  for (let n = 1; n <= total; n++) {
    await second.getByRole('button', { name: `Log set ${n}`, exact: true }).click();
    if (n < total) {
      await expect(second.getByRole('button', { name: `Log set ${n + 1}`, exact: true })).toBeVisible();
      await page.waitForTimeout(450); // past the post-log cooldown
    }
  }
  // Exercise 1 still has open sets, but logging continues forward with exercise 3.
  await expect(second.locator('.count')).toHaveText(`${total}/${total}`);
  await expect(sections.nth(2).getByRole('button', { name: 'Log set 1', exact: true })).toBeVisible();
});

test('rejects invalid reps without logging', async ({ page }) => {
  await ready(page, '/?w=5&d=4');
  await reps(page).fill('8.5');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(page.getByRole('alert')).toContainText('whole number of reps');
  await expect(page.getByRole('button', { name: /Edit saved set/ })).toHaveCount(0);
});

test('edits a saved set', async ({ page }) => {
  await ready(page, '/?w=5&d=3');
  await reps(page).fill('8');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Edit saved set 1', exact: true }).click();
  await reps(page).fill('9');
  await page.waitForTimeout(450); // past the post-log cooldown
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(setRow(page, 1).getByRole('cell').nth(1)).toHaveText('9');
  await expect(page.getByRole('button', { name: 'Log set 2', exact: true })).toBeVisible();
});

test('keeps unsaved inputs while the url set stays the same', async ({ page }) => {
  await ready(page, '/?w=6&d=1');
  await reps(page).fill('11');
  await page.getByRole('button', { name: 'Next day', exact: true }).click();
  await page.getByRole('button', { name: 'Previous day', exact: true }).click();
  await expect(reps(page)).toHaveValue('11');
});

test('next and previous day', async ({ page }) => {
  await monday(page);
  await expect(page.getByRole('button', { name: 'Previous day', exact: true })).toBeDisabled();
  await page.getByRole('button', { name: 'Next day', exact: true }).click();
  await expect(page.locator('main h1').first()).toContainText('Tue');
  await expect(page).toHaveURL(/w=0&d=1/);
  await page.getByRole('button', { name: 'Previous day', exact: true }).click();
  await expect(page.locator('main h1').first()).toContainText('Mon');
});

test('shows rest days with a link to the next training day', async ({ page }) => {
  await ready(page, '/?w=0&d=2');
  await expect(page.getByText('Rest', { exact: true })).toBeVisible();
  await page.getByRole('link', { name: /Next training day/ }).click();
  await expect(page.locator('main h1').first()).toContainText('Thu');
});

test('calendar jumps to a day and shows a check after logging', async ({ page }) => {
  await monday(page);
  await page.getByRole('button', { name: 'Open calendar', exact: true }).click();
  const thursday = page.getByRole('region', { name: 'Week 3' }).getByRole('button', { name: /^Thu/ });
  await expect(thursday).not.toContainText('✓');
  await thursday.click();
  await expect(page).toHaveURL(/w=2&d=3/);
  await expect(page.locator('main h1').first()).toContainText('Thu');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Edit saved set 1', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Open calendar', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Week 3' }).getByRole('button', { name: /^Thu/ })).toContainText('✓');
});

test('shows block complete when today is past the block', async ({ page }) => {
  await ready(page);
  // The session cookie expires within days, so move the clock only after sign-in and refocus the window.
  await page.clock.setFixedTime(new Date(Date.now() + 80 * 24 * 3600 * 1000));
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await expect(page.getByRole('heading', { name: 'Block complete' })).toBeVisible();
  await page.getByRole('link', { name: /nearest session/i }).click();
  await expect(page).toHaveURL(/w=\d+&d=\d+/);
  await expect(page.getByRole('button', { name: /^Log set \d+$/ })).toBeVisible();
});

test('redirects old paths', async ({ page }) => {
  await ready(page, '/today');
  await expect(page).toHaveURL(/\/(\?.*)?$/);
  await ready(page, '/log?week=1&day=1');
  await expect(page).toHaveURL(/^[^?]*\/\?w=1&d=1$/);
  await ready(page, '/meso?week=2&day=0');
  await expect(page).toHaveURL(/^[^?]*\/\?w=2&d=0$/);
  await ready(page, '/today?week=3&day=3');
  await expect(page).toHaveURL(/^[^?]*\/\?w=3&d=3$/);
});

for (const colorScheme of ['light', 'dark'] as const) {
  test(`session meets automated WCAG checks in ${colorScheme} mode`, async ({ page }) => {
    await page.addInitScript(theme => localStorage.setItem('sg-theme', theme), colorScheme);
    await page.emulateMedia({ colorScheme });
    await monday(page);
    const scan = () => new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
    const found = (await scan()).violations.map(v => ({ id: v.id, nodes: v.nodes.map(n => n.target) }));
    await page.getByRole('button', { name: 'Open calendar', exact: true }).click();
    found.push(...(await scan()).violations.map(v => ({ id: `calendar ${v.id}`, nodes: v.nodes.map(n => n.target) })));
    expect(found).toEqual([]);
  });
}
