import { test } from './fixtures';
import { expect, type APIRequestContext, type Page } from '@playwright/test';
import { monday, offlineReady, ready, replica } from './helpers';
import { progression } from '../src/lib/domain/training';
import AxeBuilder from '@axe-core/playwright';
import { show } from '../src/lib/screens/plan/cells';

// Every spec here edits the seeded plan, so reseed before and after to leave other specs unaffected.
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

async function snapshot(request: APIRequestContext) {
  return (await (await request.get('/api/v1/sync')).json()).snapshot;
}
function exercises(page: Page) {
  return page.getByRole('list', { name: 'Exercises' }).locator('button[aria-expanded]');
}
/** Opens the second Monday exercise (barbell shoulder press: equal reps in every set). */
async function openPress(page: Page) {
  await ready(page, '/plan');
  const row = exercises(page).nth(1);
  await row.click();
  await expect(row).toHaveAttribute('aria-expanded', 'true');
  return row;
}

test('rows show name and spark only, tap expands week table', async ({ page }) => {
  await ready(page, '/plan');
  await expect(page.locator('main h1')).toHaveText('Edit plan');
  await expect(page.getByText(/9 weeks · \d+ days · \d+ exercises · W4, W9 deload/)).toBeVisible();
  const rows = exercises(page);
  await expect(rows.first()).toHaveAttribute('aria-expanded', 'false');
  await expect(rows.first()).toHaveText(/^[A-Za-z ()-]+$/);
  await expect(page.getByLabel('Week 1 sets')).toHaveCount(0);
  await rows.first().click();
  await expect(rows.first()).toHaveAttribute('aria-expanded', 'true');
  await expect(page.getByLabel('Week 1 sets')).toBeVisible();
  await expect(page.getByLabel('Week 9 RIR')).toBeAttached();
  await rows.nth(1).click();
  await expect(rows.first()).toHaveAttribute('aria-expanded', 'false');
  await expect(rows.nth(1)).toHaveAttribute('aria-expanded', 'true');
  await expect(page.getByLabel('Week 1 sets')).toHaveCount(1);
});

test('editing week 2 reps persists after reload', async ({ page, request }) => {
  await openPress(page);
  await page.getByLabel('Week 2 reps').fill('11');
  await page.getByLabel('Week 2 reps').press('Tab');
  await expect(page.getByLabel('Week 2 reps')).toHaveValue('11');
  const meso = (await snapshot(request)).mesocycles.find((m: any) => m.is_active);
  await expect.poll(async () => (await snapshot(request)).week_targets.some((t: any) =>
    t.mesocycle_id === meso.id && t.week_idx === 1 && String(t.reps).split(',').every((r: string) => r === '11'))).toBe(true);
  // Reload only once the client has its confirmation too, not just the server.
  await expect.poll(async () => (await replica(page)).outbox.length).toBe(0);
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
  await page.reload();
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
  await exercises(page).nth(1).click();
  await expect(page.getByLabel('Week 2 reps')).toHaveValue('11');
  await expect(page.getByLabel('Week 1 reps')).not.toHaveValue('11');
});

test('fill down copies to later weeks', async ({ page }) => {
  await openPress(page);
  await page.getByLabel('Week 2 reps').fill('7');
  await page.getByLabel('Week 2 reps').press('Tab');
  await expect(page.getByLabel('Week 2 reps')).toHaveValue('7');
  await page.getByLabel('Week 2 reps').focus();
  await expect(page.getByText('From week 2')).toBeVisible();
  await page.getByRole('button', { name: 'Fill down', exact: true }).click();
  const confirm = page.getByRole('dialog', { name: 'Overwrite week overrides?' });
  await expect(confirm).toBeVisible();
  await confirm.getByRole('button', { name: 'Overwrite', exact: true }).click();
  for (const w of [3, 5, 9]) await expect(page.getByLabel(`Week ${w} reps`)).toHaveValue('7');
  await expect(page.getByLabel('Week 1 reps')).not.toHaveValue('7');
});

test('sets per muscle shows flagged muscle text', async ({ page }) => {
  await ready(page, '/plan');
  const check = page.getByRole('list', { name: /Sets per muscle/ });
  await expect(check).toBeVisible();
  const flagged = check.getByRole('listitem').filter({ hasText: 'below target' });
  await expect(flagged.first()).toBeVisible();
  await expect(flagged.first()).toHaveText(/[A-Za-z]+.*\d+.*below target/s);
});

test('blocks plan edits while sets are pending', async ({ page, context }) => {
  await monday(page);
  await offlineReady(page);
  await context.setOffline(true);
  try {
    await page.getByRole('button', { name: /^Log set \d+$/ }).first().click();
    await expect(page.locator('[data-sync-state="offline"]')).toContainText(/Offline · \d+/);
    await page.goto('/plan');
    await expect(page.locator('main h1')).toHaveText('Edit plan');
    await exercises(page).nth(1).click();
    const cell = page.getByLabel('Week 1 reps');
    const original = await cell.inputValue();
    await cell.fill('13');
    await cell.press('Tab');
    await expect(page.getByRole('alert')).toContainText('Resolve pending workout changes before editing programs.');
    await expect(cell).toHaveValue(original);
  } finally {
    await context.setOffline(false);
  }
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached({ timeout: 30_000 });
});

test('progression arc applies', async ({ page, request }) => {
  await openPress(page);
  await expect(page.getByLabel('Week 1 sets')).toHaveValue('2');
  const arc = page.getByRole('group', { name: 'Progression arc' });
  // One row per set, seeded from week 1; sets can be added and removed.
  await expect(arc.getByLabel(/^Set \d+ start reps$/)).toHaveCount(2);
  await expect(arc.getByLabel('Set 1 start reps')).toHaveValue(await page.getByLabel('Week 1 reps').inputValue());
  await arc.getByRole('button', { name: '+ Set', exact: true }).click();
  await expect(arc.getByLabel(/^Set \d+ start reps$/)).toHaveCount(3);
  await arc.getByRole('button', { name: 'Remove set 3', exact: true }).click();
  await expect(arc.getByLabel(/^Set \d+ start reps$/)).toHaveCount(2);
  const config = [
    { startReps: 8, endReps: 12, startRir: 3, endRir: 1 },
    { startReps: 10, endReps: 10, startRir: 2, endRir: 0 },
  ];
  for (const [i, c] of config.entries()) {
    await arc.getByLabel(`Set ${i + 1} start reps`).fill(String(c.startReps));
    await arc.getByLabel(`Set ${i + 1} end reps`).fill(String(c.endReps));
    await arc.getByLabel(`Set ${i + 1} start RIR`).fill(String(c.startRir));
    await arc.getByLabel(`Set ${i + 1} end RIR`).fill(String(c.endRir));
  }
  await page.getByRole('button', { name: 'Apply progression', exact: true }).click();
  const expected = progression(config, 9, [3, 8]);
  for (const w of [0, 3, 6, 8]) {
    await expect(page.getByLabel(`Week ${w + 1} reps`)).toHaveValue(show(expected[w].reps));
    await expect(page.getByLabel(`Week ${w + 1} RIR`)).toHaveValue(show(expected[w].rir));
  }
  const s = await snapshot(request);
  const meso = s.mesocycles.find((m: any) => m.is_active);
  for (const w of [0, 6]) expect(s.week_targets.some((t: any) => t.mesocycle_id === meso.id && t.week_idx === w &&
    String(t.reps) === expected[w].reps.join(',') && String(t.rir) === expected[w].rir.join(','))).toBe(true);
});

test('a rest day can become a training day', async ({ page, request }) => {
  await ready(page, '/plan');
  await page.getByLabel('Go to day').selectOption({ label: 'Wed · Rest' });
  await expect(page.getByRole('heading', { level: 2, name: /^Wed/ })).toBeVisible();
  await expect(page.getByText('Rest day')).toBeVisible();
  await page.getByRole('button', { name: '+ Exercise', exact: true }).click();
  const dialog = page.getByRole('dialog', { name: 'Add exercise' });
  await dialog.getByLabel('Exercise').fill('Dips');
  await dialog.getByRole('button', { name: 'Add', exact: true }).click();
  const rows = exercises(page);
  await expect(rows).toHaveText(['Dips']);
  // The last command of the edit sets the base list; wait for it before reloading.
  const meso = (await snapshot(request)).mesocycles.find((m: any) => m.is_active);
  await expect.poll(async () => (await snapshot(request)).day_overrides.some((d: any) =>
    d.mesocycle_id === meso.id && d.week_idx === -1 && d.day_idx === 2 && d.exercise_ids_csv)).toBe(true);
  await page.reload();
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
  await page.getByLabel('Go to day').selectOption({ label: 'Wed · Rest' });
  await expect(rows).toHaveText(['Dips']);
});

test('swap days and duplicate day', async ({ page, request }) => {
  await ready(page, '/plan');
  const day = page.getByRole('heading', { level: 2, name: /^Mon · / });
  await expect(day).toHaveText('Mon · Chest & Shoulders');
  await page.getByRole('button', { name: 'Swap days…', exact: true }).click();
  let dialog = page.getByRole('dialog', { name: 'Swap Mon with' });
  await dialog.getByLabel('Day').selectOption({ label: 'Tue · Quads & Calves' });
  await dialog.getByRole('button', { name: 'Swap', exact: true }).click();
  await expect(day).toHaveText('Mon · Quads & Calves');

  await page.getByRole('button', { name: 'Duplicate day…', exact: true }).click();
  dialog = page.getByRole('dialog', { name: 'Duplicate Mon to' });
  await dialog.getByLabel('Day').selectOption({ label: 'Sun · Rest' });
  await dialog.getByRole('button', { name: 'Duplicate', exact: true }).click();
  const meso = (await snapshot(request)).mesocycles.find((m: any) => m.is_active);
  await expect.poll(async () => (await snapshot(request)).program_days.find((d: any) =>
    d.mesocycle_id === meso.id && d.day_idx === 6)?.label).toBe('Quads & Calves');
  await page.getByRole('button', { name: 'Previous day', exact: true }).click();
  await expect(page.getByRole('heading', { level: 2, name: /^Sun · / })).toHaveText('Sun · Quads & Calves');
});

for (const colorScheme of ['light', 'dark'] as const) {
  test(`plan editor meets automated WCAG checks in ${colorScheme} mode`, async ({ page }) => {
    await page.addInitScript(theme => localStorage.setItem('sg-theme', theme), colorScheme);
    await page.emulateMedia({ colorScheme });
    await ready(page, '/plan');
    await page.getByRole('list', { name: 'Exercises' }).locator('button[aria-expanded]').nth(1).click();
    await page.getByRole('button', { name: 'Plan settings' }).click();
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
    const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
    expect(results.violations.map(v => ({ id: v.id, nodes: v.nodes.map(n => n.target) }))).toEqual([]);
  });
}
