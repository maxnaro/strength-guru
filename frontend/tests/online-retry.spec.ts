import { test } from './fixtures';
import { expect, type APIRequestContext } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { ready, replica } from './helpers';
test.use({ serviceWorkers: 'block' });

// The import adds a plan and activates it, so reseed afterwards for the other specs.
async function reseed(request: APIRequestContext, baseURL: string) {
  const state = await (await request.get('/api/v1/sync')).json();
  const program = state.revisions.find((r: any) => r.resource === 'program')?.revision || 0;
  const reset = await request.post('/api/v1/commands', {
    headers: { origin: new URL(baseURL).origin },
    data: { operationId: crypto.randomUUID(), epoch: state.epoch, type: 'forceReseed', payload: {}, expectedRevision: program },
  });
  expect(reset.ok(), await reset.text()).toBeTruthy();
}
test.afterEach(async ({ request, baseURL }) => reseed(request, baseURL!));

test('a generated plan is reviewed, edited and started once despite a lost acknowledgement', async ({ page, context, request }) => {
  const name = `Acknowledgement retry ${Date.now()}`;
  const plan = { name, numWeeks: 2, days: [{ dayIdx: 0, label: 'Upper', exercises: [{ name: 'Retry Bench Press', muscleGroup: 'chest', weekTargets: [{ weekIdx: 0, reps: [8, 8], rir: [2, 2] }, { weekIdx: 1, reps: [9, 9], rir: [1, 1] }] }] }], advisories: [{ severity: 'warn', scope: 'back', message: 'Add back work.' }] };
  const jobId = crypto.randomUUID();
  let aiAvailable = true;
  let submitted: any;
  await context.route('**/api/v1/ai/status', route => route.fulfill({ json: { ok: true, aiAvailable } }));
  await context.route('**/api/v1/jobs', route => {
    submitted = route.request().postDataJSON();
    return route.fulfill({ status: 202, contentType: 'application/json', body: JSON.stringify({ id: jobId, state: 'queued' }) });
  });
  await context.route(`**/api/v1/jobs/${jobId}`, route => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ id: jobId, state: 'complete', result: plan }) }));
  // AI output is a fixed fixture; the import command and persistence use the real Dart API.
  await ready(page, '/new/describe');
  await page.getByRole('textbox', { name: 'Description' }).fill('A two-week upper block.');
  await page.getByRole('button', { name: 'Generate', exact: true }).click();
  await expect(page).toHaveURL(/\/plan\/review$/);
  await expect(page.getByRole('button', { name: 'Start plan', exact: true })).toBeVisible();
  expect(submitted).toMatchObject({ kind: 'generate', input: { description: 'A two-week upper block.', basisMode: 'inspiration' } });

  // Fix follows AI availability; starting the plan does not need inference.
  await page.getByRole('button', { name: 'View', exact: true }).click();
  const fix = page.getByRole('button', { name: 'Fix: Add back work.' });
  await expect(fix).toBeEnabled();
  aiAvailable = false;
  await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
  await expect(fix).toBeDisabled();
  await expect(page.getByText('AI features are locked because server inference is unavailable.')).toBeVisible();

  // Edit a cell in the review before starting.
  const row = page.getByRole('list', { name: 'Exercises' }).locator('button[aria-expanded]').first();
  await row.click();
  await page.getByLabel('Week 1 reps').fill('10');
  await page.getByLabel('Week 1 reps').press('Tab');

  const start = page.getByRole('button', { name: 'Start plan', exact: true });
  await expect(start).toBeEnabled();
  let intercepted = false;
  let lost = false;
  await context.route('**/api/v1/commands', async route => {
    if (route.request().postDataJSON().type !== 'importMesoFromPlan' || intercepted) {
      await route.continue();
      return;
    }
    intercepted = true;
    const response = await route.fetch();
    expect(response.ok()).toBe(true);
    await route.abort('failed');
    lost = true;
  });
  await start.click();
  await expect.poll(() => lost).toBe(true);
  await expect(page.getByRole('alert')).toBeVisible();
  await expect.poll(async () => (await (await request.get('/api/v1/sync')).json()).snapshot.mesocycles.filter((m: any) => m.name === name).length).toBe(1);

  // Retrying sync recovers the saved result as a conflict to review; the review stays open in memory.
  await page.locator('a[href="/sync"]').first().click();
  await expect(page.locator('main h1')).toHaveText('Sync');
  await page.getByRole('button', { name: 'Retry now', exact: true }).click();
  await expect(page.locator('[data-sync-state="conflict"]')).toBeAttached();
  await expect.poll(async () => (await replica(page)).outbox.length).toBe(0);
  await page.goBack();
  await expect(page).toHaveURL(/\/plan\/review$/);
  const dismiss = page.getByRole('button', { name: 'Dismiss error' });
  if (await dismiss.isVisible()) await dismiss.click();
  await page.getByRole('button', { name: 'Start plan', exact: true }).click();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();

  const snapshot = (await (await request.get('/api/v1/sync')).json()).snapshot;
  const imported = snapshot.mesocycles.filter((m: any) => m.name === name);
  expect(imported).toHaveLength(1);
  expect(imported[0].is_active).toBe(1);
  const week1 = snapshot.week_targets.filter((t: any) => t.mesocycle_id === imported[0].id && t.week_idx === 0);
  expect(week1.map((t: any) => String(t.reps).split(',')[0])).toEqual(['10']);
  expect((await replica(page)).outbox).toEqual([]);
});

for (const colorScheme of ['light', 'dark'] as const) {
  test(`plan review meets automated WCAG checks in ${colorScheme} mode`, async ({ page, context }) => {
    const plan = { name: `Review scan ${Date.now()}`, numWeeks: 2, days: [{ dayIdx: 0, label: 'Upper', exercises: [{ name: 'Scan Bench Press', muscleGroup: 'chest', weekTargets: [{ weekIdx: 0, reps: [8, 8], rir: [2, 2] }, { weekIdx: 1, reps: [9, 9], rir: [1, 1] }] }] }], advisories: [{ severity: 'warn', scope: 'back', message: 'Add back work.' }] };
    const jobId = crypto.randomUUID();
    await context.route('**/api/v1/ai/status', route => route.fulfill({ json: { ok: true, aiAvailable: true } }));
    await context.route('**/api/v1/jobs', route => route.fulfill({ status: 202, contentType: 'application/json', body: JSON.stringify({ id: jobId, state: 'queued' }) }));
    await context.route(`**/api/v1/jobs/${jobId}`, route => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ id: jobId, state: 'complete', result: plan }) }));
    await page.addInitScript(theme => localStorage.setItem('sg-theme', theme), colorScheme);
    await page.emulateMedia({ colorScheme });
    await ready(page, '/new/describe');
    await page.getByRole('textbox', { name: 'Description' }).fill('A two-week upper block.');
    await page.getByRole('button', { name: 'Generate', exact: true }).click();
    await expect(page).toHaveURL(/\/plan\/review$/);
    await expect(page.getByRole('button', { name: 'Start plan', exact: true })).toBeVisible();
    const scan = async (label: string) => (await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze())
      .violations.map(v => ({ id: `${label} ${v.id}`, nodes: v.nodes.map(n => n.target) }));
    const found = await scan('review');
    await page.getByRole('button', { name: 'View', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Fix: Add back work.' })).toBeVisible();
    found.push(...await scan('warnings'));
    await page.getByRole('list', { name: 'Exercises' }).locator('button[aria-expanded]').first().click();
    await expect(page.getByLabel('Week 1 reps')).toBeVisible();
    found.push(...await scan('exercise'));
    expect(found).toEqual([]);
  });
}
