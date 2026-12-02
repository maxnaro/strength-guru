import { test } from './fixtures';
import { expect, type APIRequestContext, type Page } from '@playwright/test';
import { ready } from './helpers';

// Swapping edits the seeded plan, so reseed before and after to leave other specs unaffected.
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

const weight = (page: Page) => page.getByRole('spinbutton', { name: 'Weight (kg)', exact: true });
const names = (page: Page) => page.getByRole('heading', { level: 2 }).locator('.name');

/** Opens Swap for the first exercise of Monday in week 1 and returns [original, candidate]. */
async function openSwap(page: Page) {
  await ready(page, '/?w=0&d=0');
  const original = (await names(page).first().textContent())!.trim();
  await page.getByRole('button', { name: 'Swap', exact: true }).click();
  await expect(page.getByRole('heading', { level: 1 })).toHaveText(`Swap ${original}`);
  const first = page.getByRole('list', { name: 'Exercises' }).getByRole('button').first();
  const candidate = (await first.locator('.name').textContent())!.trim();
  return { original, candidate, first };
}

test('swap this session replaces exercise only today', async ({ page }) => {
  const { original, candidate, first } = await openSwap(page);
  await expect(page.getByRole('radio', { name: 'This session' })).toBeChecked();
  await first.click();
  await expect(page).toHaveURL(/\/\?.*w=0.*d=0/);
  await expect(names(page).first()).toHaveText(candidate);
  await ready(page, '/?w=1&d=0');
  await expect(names(page).first()).toHaveText(original);
});

test('swap rest of plan replaces from this week', async ({ page }) => {
  const { original, candidate, first } = await openSwap(page);
  await page.getByRole('radio', { name: 'Rest of plan' }).click();
  await first.click();
  await expect(names(page).first()).toHaveText(candidate);
  await ready(page, '/?w=1&d=0');
  await expect(names(page).first()).toHaveText(candidate);
  await ready(page, '/?w=8&d=0');
  await expect(names(page).first()).toHaveText(candidate);
  expect(candidate).not.toBe(original);
});

test('search adds a custom exercise', async ({ page }) => {
  await openSwap(page);
  await page.getByLabel('Search or add exercise').fill('Zercher box squat');
  await page.getByRole('button', { name: /Add .Zercher box squat./ }).click();
  await expect(names(page).first()).toHaveText('Zercher box squat');
});

test('adds an exercise whose name exists in another group', async ({ page, request }) => {
  const { original } = await openSwap(page);
  const { snapshot } = await (await request.get('/api/v1/sync')).json();
  const group = snapshot.exercises.find((e: any) => e.name === original).group;
  const other = snapshot.exercises.find((e: any) => e.group !== group && e.name).name;
  await page.getByLabel('Search or add exercise').fill(other);
  await page.getByRole('button', { name: `Add “${other}”` }).click();
  await expect(names(page).first()).toHaveText(other);
});

test('keeps unsaved inputs across guide', async ({ page }) => {
  await ready(page, '/?w=0&d=0');
  await weight(page).fill('97.5');
  await page.getByRole('button', { name: 'Guide', exact: true }).click();
  await expect(page).toHaveURL(/\/guide\?/);
  await page.getByRole('link', { name: 'Back' }).click();
  await expect(page).toHaveURL(/\/\?.*set=/);
  await expect(weight(page)).toHaveValue('97.5');
});

test('guide lists videos and search link', async ({ page }) => {
  await page.route('**/api/v1/guides?*', (route) =>
    route.fulfill({ json: { videos: [{ id: 'abcdefghijk', title: 'Perfect form' }] } }));
  await ready(page, '/?w=0&d=0');
  const name = (await names(page).first().textContent())!.trim();
  await page.getByRole('button', { name: 'Guide', exact: true }).click();
  const video = page.getByRole('link', { name: /Perfect form/ });
  await expect(video).toHaveAttribute('href', '/guide/abcdefghijk');
  await expect(video).toHaveAttribute('target', '_blank');
  await expect(video).toHaveAttribute('rel', 'noopener noreferrer');
  const search = page.getByRole('link', { name: /Search YouTube/ });
  await expect(search).toHaveAttribute('href', `https://www.youtube.com/results?search_query=${encodeURIComponent(name)}`);
  await expect(search).toHaveAttribute('target', '_blank');
});

test('guide error keeps the search link', async ({ page }) => {
  await page.route('**/api/v1/guides?*', (route) => route.fulfill({ status: 500, json: { code: 'x', message: 'no' } }));
  await ready(page, '/?w=0&d=0');
  await page.getByRole('button', { name: 'Guide', exact: true }).click();
  await expect(page.getByText('Could not load guides. You can still search YouTube.')).toBeVisible();
  await expect(page.getByRole('link', { name: /Search YouTube/ })).toBeVisible();
});
