import { test } from './fixtures';
import { expect, type APIRequestContext, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { ready } from './helpers';

// Logging sets edits the shared demo account, so reseed before and after like plan-edit.spec.ts.
async function reseed(request: APIRequestContext, baseURL: string) {
  const state = await (await request.get('/api/v1/sync')).json();
  const program = state.revisions.find((r: any) => r.resource === 'program')?.revision || 0;
  const reset = await request.post('/api/v1/commands', {
    headers: { origin: new URL(baseURL).origin },
    data: { operationId: crypto.randomUUID(), epoch: state.epoch, type: 'forceReseed', payload: {}, expectedRevision: program },
  });
  expect(reset.ok(), await reset.text()).toBeTruthy();
}
test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));
test.afterAll(async ({ request, baseURL }) => reseed(request, baseURL!));

/** Logs the first open set of a session and returns the first exercise's name. */
async function logFirst(page: Page, week: number, day: number) {
  await ready(page, `/?w=${week}&d=${day}`);
  const name = (await page.locator('main h2 .name').first().textContent())!.trim();
  // The first exercise is bodyweight (no e1RM), so enter a load explicitly.
  await page.getByRole('spinbutton', { name: 'Weight (kg)', exact: true }).fill('50');
  await page.getByRole('spinbutton', { name: 'Reps', exact: true }).fill('8');
  await page.getByRole('button', { name: /^Log set \d+$/ }).click();
  await expect(page.getByRole('button', { name: /^Edit saved set 1$/ })).toBeVisible();
  return name;
}
const rowFor = (page: Page, name: string) => page.getByRole('list', { name: 'Exercises' }).getByRole('link', { name });

test('index lists logged exercise with e1RM', async ({ page }) => {
  const name = await logFirst(page, 0, 0);
  await ready(page, '/history');
  await expect(page.getByRole('heading', { level: 1, name: 'History' })).toBeVisible();
  await expect(rowFor(page, name)).toContainText('kg');
});

test('search filters', async ({ page }) => {
  const name = await logFirst(page, 0, 0);
  await ready(page, '/history');
  const search = page.getByRole('searchbox', { name: 'Search exercises' });
  await search.fill('zzzz-nothing');
  await expect(page.getByRole('list', { name: 'Exercises' })).toHaveCount(0);
  await expect(page.getByText('No exercises match')).toBeVisible();
  await search.fill(name.slice(0, 4).toLowerCase());
  await expect(rowFor(page, name)).toBeVisible();
});

test('detail switches metric', async ({ page }) => {
  const name = await logFirst(page, 0, 0);
  await ready(page, '/history');
  await rowFor(page, name).click();
  await expect(page.getByRole('heading', { level: 1, name })).toBeVisible();
  await expect(page.getByRole('img', { name: /^e1RM from/ })).toBeVisible();
  await page.getByRole('radio', { name: 'Volume' }).click();
  await expect(page.getByRole('img', { name: /^Volume/ })).toBeVisible();
  await page.getByRole('radio', { name: 'Sets' }).click();
  await expect(page.getByRole('img', { name: /^Sets/ })).toBeVisible();
});

test('session row opens that session', async ({ page }) => {
  const name = await logFirst(page, 0, 0);
  await ready(page, '/history');
  await rowFor(page, name).click();
  await page.getByRole('list', { name: 'Sessions' }).getByRole('link').first().click();
  await expect(page).toHaveURL(/[?&]w=0&d=0/);
  await expect(page.locator('main h1').first()).toContainText('Mon');
});

test('range selector changes points', async ({ page }) => {
  const past = new Date();
  past.setMonth(past.getMonth() - 5);
  await page.clock.setFixedTime(past);
  const name = await logFirst(page, 0, 0);
  await page.clock.setFixedTime(new Date());
  await logFirst(page, 1, 0);
  await ready(page, '/history');
  await rowFor(page, name).click();
  const chart = page.getByRole('img', { name: /^e1RM from/ });
  const range = page.getByRole('combobox', { name: 'Range' });
  await range.selectOption('All');
  const all = await chart.getAttribute('aria-label');
  await range.selectOption('1 yr');
  await expect(chart).toHaveAttribute('aria-label', all!);
  await range.selectOption('3 mo');
  await expect(chart).not.toHaveAttribute('aria-label', all!);
  await range.selectOption('All');
  await expect(chart).toHaveAttribute('aria-label', all!);
  await expect(page.getByRole('list', { name: 'Sessions' }).getByRole('link')).toHaveCount(2);
});

for (const colorScheme of ['light', 'dark'] as const) {
  test(`history index and detail meet WCAG checks in ${colorScheme} mode`, async ({ page }) => {
    await page.addInitScript(theme => localStorage.setItem('sg-theme', theme), colorScheme);
    await page.emulateMedia({ colorScheme });
    const name = await logFirst(page, 0, 0);
    await ready(page, '/history');
    const index = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
    await rowFor(page, name).click();
    await expect(page.getByRole('img', { name: /^e1RM from/ })).toBeVisible();
    const detail = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
    const summary = (r: typeof index) => r.violations.map(v => ({ id: v.id, nodes: v.nodes.map(n => n.target) }));
    expect([...summary(index), ...summary(detail)]).toEqual([]);
  });
}
