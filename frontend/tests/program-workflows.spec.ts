import { test } from './fixtures';
import { expect, type Page, type APIRequestContext } from '@playwright/test';
import { ready } from './helpers';

test.beforeEach(async ({ request, baseURL }) => {
  const sync = await request.get('/api/v1/sync');
  expect(sync.ok()).toBeTruthy();
  const state = await sync.json();
  const program = state.revisions.find((r: any) => r.resource === 'program')?.revision || 0;
  const reset = await request.post('/api/v1/commands', {
    headers: { origin: new URL(baseURL!).origin },
    data: { operationId: crypto.randomUUID(), epoch: state.epoch, type: 'forceReseed', payload: {}, expectedRevision: program },
  });
  expect(reset.ok(), await reset.text()).toBeTruthy();
});

test.afterAll(async ({ request, baseURL }) => {
  const state = await (await request.get('/api/v1/sync')).json();
  const program = state.revisions.find((r: any) => r.resource === 'program')?.revision || 0;
  await request.post('/api/v1/commands', {
    headers: { origin: new URL(baseURL!).origin },
    data: { operationId: crypto.randomUUID(), epoch: state.epoch, type: 'forceReseed', payload: {}, expectedRevision: program },
  });
});

async function snapshot(request: APIRequestContext) {
  const response = await request.get('/api/v1/sync');
  expect(response.ok()).toBeTruthy();
  return (await response.json()).snapshot;
}
async function switcher(page: Page) {
  await page.locator('.meso-name').click();
  await expect(page.getByRole('dialog', { name: 'Mesocycles' })).toBeVisible();
}

test('unavailable inference locks new AI work and leaves the other ways to start a plan usable', async ({ page, request }) => {
  const health = await request.get('/api/v1/ai/status');
  expect(health.ok()).toBeTruthy();
  expect(await health.json()).toMatchObject({ aiAvailable: false });
  const locked = 'AI features are locked because server inference is unavailable.';

  await ready(page, '/new');
  await expect(page.locator('main h1')).toHaveText('New plan');
  await expect(page.getByText(locked)).toBeVisible();
  await expect(page.getByRole('button', { name: /^Describe it/ })).toBeDisabled();
  await expect(page.getByRole('button', { name: /^Import/ })).toBeDisabled();
  await expect(page.getByRole('button', { name: 'Duplicate', exact: true })).toBeEnabled();
  await expect(page.getByRole('button', { name: /^Blank/ })).toBeEnabled();

  await ready(page, '/new/describe');
  await expect(page.getByText(locked)).toBeVisible();
  await page.getByRole('textbox', { name: 'Description' }).fill('A two-week upper block.');
  await expect(page.getByRole('button', { name: 'Generate', exact: true })).toBeDisabled();
  await expect(page.getByRole('group', { name: /Prior mesocycle mode/ })).toHaveCount(0);

  await ready(page, '/new/import');
  await expect(page.getByText(locked)).toBeVisible();
  await expect(page.getByRole('button', { name: 'Choose CSV file', exact: true })).toBeDisabled();

  // Old destinations redirect into New plan.
  await page.goto('/generate');
  await expect(page).toHaveURL(/\/new\/describe$/);
  await page.goto('/import');
  await expect(page).toHaveURL(/\/new\/import$/);
});

test('a CSV import job reopens from the New plan resume row', async ({ page, context }) => {
  const jobId = crypto.randomUUID();
  const plan = { name: 'Imported résumé', numWeeks: 2, days: [{ label: 'Upper', exercises: [{ name: 'Resume Row', muscleGroup: 'back', weekTargets: [{ weekIdx: 0, reps: [8], rir: [2] }] }] }] };
  let submitted: any;
  await context.route('**/api/v1/ai/status', route => route.fulfill({ json: { ok: true, aiAvailable: true } }));
  await context.route('**/api/v1/jobs', route => {
    submitted = route.request().postDataJSON();
    return route.fulfill({ status: 202, json: { id: jobId, state: 'queued' } });
  });
  await context.route(`**/api/v1/jobs/${jobId}`, route => route.fulfill({ json: { id: jobId, kind: 'csv', state: 'complete', result: plan } }));

  await ready(page, '/new/import');
  // Windows-1252 bytes ("Café") are not valid UTF-8, so the fallback decoder reads them.
  await page.locator('input[type=file]').setInputFiles({ name: 'plan.csv', mimeType: 'text/csv', buffer: Buffer.from([0x43, 0x61, 0x66, 0xe9, 0x0a]) });
  await expect(page).toHaveURL(/\/plan\/review$/);
  expect(submitted).toMatchObject({ kind: 'csv', input: { csv: 'Café\n' } });
  await expect(page.getByRole('heading', { name: 'Imported résumé' })).toBeVisible();

  // After a reload the finished job is offered again from /new.
  await ready(page, '/new');
  const resume = page.getByRole('link', { name: /Ready to review/ });
  await expect(resume).toBeVisible();
  await resume.click();
  await expect(page).toHaveURL(/\/plan\/review$/);
  await expect(page.getByRole('heading', { name: 'Imported résumé' })).toBeVisible();
  await page.getByRole('button', { name: 'Discard', exact: true }).click();
  await expect(page).toHaveURL(/\/new$/);
  await expect(page.getByRole('link', { name: /Ready to review/ })).toHaveCount(0);
  await page.reload();
  await expect(page.locator('main h1')).toHaveText('New plan');
  await expect(page.getByRole('link', { name: /Ready to review/ })).toHaveCount(0);
});

test('duplicate and blank plans open the plan editor on the new active plan', async ({ page, request }) => {
  const stamp = Date.now().toString(36);
  const original = (await snapshot(request)).mesocycles.find((m: any) => m.is_active);
  const dialog = page.getByRole('dialog');

  await ready(page, '/new');
  await expect(page.getByRole('heading', { name: original.name })).toBeVisible();
  await page.getByRole('button', { name: 'Duplicate', exact: true }).click();
  await expect(dialog.getByLabel('Name')).toHaveValue(`${original.name} copy`);
  await dialog.getByLabel('Name').fill(`Copy ${stamp}`);
  await dialog.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(page).toHaveURL(/\/plan$/);
  await expect(page.getByRole('heading', { name: `Copy ${stamp}` })).toBeVisible();
  expect((await snapshot(request)).mesocycles.find((m: any) => m.is_active).name).toBe(`Copy ${stamp}`);

  await ready(page, '/new');
  await page.getByRole('button', { name: /^Blank/ }).click();
  await dialog.getByLabel('Name').fill(`Blank ${stamp}`);
  await dialog.getByRole('button', { name: 'Save', exact: true }).click();
  await expect(page).toHaveURL(/\/plan$/);
  await expect(page.getByRole('heading', { name: `Blank ${stamp}` })).toBeVisible();
  expect((await snapshot(request)).mesocycles.find((m: any) => m.is_active).name).toBe(`Blank ${stamp}`);
});

test('create, rename, duplicate, activate and delete plans', async ({page, request}) => {
  const stamp = Date.now().toString(36);
  const names = { created: `Lifecycle ${stamp}`, renamed: `Renamed ${stamp}`, copy: `Copy ${stamp}` };
  const has = async (name: string) => (await snapshot(request)).mesocycles.some((m:any) => m.name === name);
  const original = (await snapshot(request)).mesocycles.find((m:any) => m.is_active);
  const dialog = page.getByRole('dialog');
  const save = async (name: string) => {
    await dialog.getByLabel('Name').fill(name);
    await dialog.getByRole('button', {name:'Save', exact:true}).click();
  };

  await ready(page, '/plans');
  await expect(page.locator('main h1')).toHaveText('Plans');
  await expect(page.getByRole('button', {name: new RegExp(`^${original.name}.*Active`, 's')})).toBeVisible();

  await page.getByRole('button', {name:'New plan', exact:true}).click();
  await save(names.created);
  await expect.poll(() => has(names.created)).toBe(true);

  await page.getByRole('button', {name:`Manage ${names.created}`}).click();
  await page.getByRole('button', {name:'Rename', exact:true}).click();
  await save(names.renamed);
  await expect.poll(() => has(names.renamed)).toBe(true);
  await expect(page.getByRole('button', {name:`Manage ${names.renamed}`})).toBeVisible();

  await page.getByRole('button', {name:`Manage ${names.renamed}`}).click();
  await page.getByRole('button', {name:'Duplicate', exact:true}).click();
  await save(names.copy);
  await expect.poll(() => has(names.copy)).toBe(true);

  await page.getByRole('button', {name: new RegExp(`^${names.copy}`)}).click();
  await expect.poll(async () => (await snapshot(request)).mesocycles.find((m:any) => m.name === names.copy)?.is_active).toBe(1);
  await expect(page.getByRole('button', {name: new RegExp(`^${names.copy}.*Active`, 's')})).toBeVisible();

  for (const name of [names.copy, names.renamed]) {
    await page.getByRole('button', {name:`Manage ${name}`}).click();
    await page.getByRole('button', {name:'Delete', exact:true}).click();
    await page.getByRole('button', {name:'Delete plan', exact:true}).click();
    await expect.poll(() => has(name)).toBe(false);
  }

  // Restore the seeded active plan for the following workflows.
  await page.getByRole('button', {name: new RegExp(`^${original.name}`)}).click();
  await expect.poll(async () => (await snapshot(request)).mesocycles.find((m:any) => m.id === original.id)?.is_active).toBe(1);
});

test('program label, forward targets and progression persist in SQLite', async ({page,request}) => {
  await ready(page,'/plan');
  await expect(page.getByRole('heading',{level:2,name:/^Mon · /})).toBeVisible();
  await page.getByRole('button',{name:'Rename day',exact:true}).click();
  const naming = page.getByRole('dialog',{name:'Rename day'});
  await naming.getByLabel('Name').fill('Browser training day');
  await naming.getByRole('button',{name:'Save',exact:true}).click();
  await expect(page.getByRole('heading',{level:2,name:'Mon · Browser training day'})).toBeVisible();
  const before = await snapshot(request);
  const meso = before.mesocycles.find((m:any) => m.is_active);
  expect(before.program_days.some((d:any) => d.mesocycle_id === meso.id && d.day_idx === 0 && d.label === 'Browser training day')).toBe(true);
  const day = before.day_overrides.find((d:any) => d.mesocycle_id === meso.id && d.week_idx === 0 && d.day_idx === 0);
  const slot = day.exercise_ids_csv.split(',')[0];
  const targets = (s:any) => s.week_targets.filter((t:any) => t.mesocycle_id === meso.id && t.slot_id === slot && t.week_idx >= 0 && t.week_idx < meso.num_weeks);

  // Reordering a day whose later weeks have their own exercise lists asks first.
  const row = page.getByRole('list',{name:'Exercises'}).locator('button[aria-expanded]').first();
  await row.click();
  await page.getByRole('button',{name:'Move down',exact:true}).click();
  const overwrite = page.getByRole('dialog',{name:'Overwrite week overrides?'});
  await expect(overwrite).toBeVisible();
  await overwrite.getByRole('button',{name:'Cancel',exact:true}).click();
  await expect(overwrite).toBeHidden();

  // "This week onward": edit week 1, then fill down over the later weeks' own targets.
  await page.getByLabel('Week 1 reps').fill('13');
  await page.getByLabel('Week 1 reps').press('Tab');
  await expect.poll(async () => String(targets(await snapshot(request)).find((t:any) => t.week_idx === 0)?.reps ?? '').split(',').every(r => r === '13')).toBe(true);
  await page.getByLabel('Week 1 reps').focus();
  await page.getByRole('button',{name:'Fill down',exact:true}).click();
  await expect(overwrite).toBeVisible();
  await overwrite.getByRole('button',{name:'Overwrite',exact:true}).click();
  await expect.poll(async () => targets(await snapshot(request)).every((t:any) => String(t.reps).split(',')[0] === '13')).toBe(true);
  expect(targets(await snapshot(request)).length).toBe(meso.num_weeks);

  await page.getByRole('group',{name:'Progression arc'}).getByLabel('Set 1 end reps').fill('9');
  await page.getByRole('button',{name:'Apply progression',exact:true}).click();
  await expect.poll(async () => targets(await snapshot(request)).some((t:any) => String(t.reps).split(',')[0] !== '13')).toBe(true);
  expect(targets(await snapshot(request)).length).toBe(meso.num_weeks);
});

test('download and restore a backup through the browser', async ({page,request}) => {
  await ready(page,'/settings');
  const previous = await snapshot(request);
  const downloadPromise = page.waitForEvent('download');
  await page.getByRole('button',{name:/^Save backup/}).click();
  const download = await downloadPromise;
  expect(download.suggestedFilename()).toBe('strength-guru.sqlite');
  const file = await download.path();
  expect(file).toBeTruthy();
  await page.locator('input[type=file][accept*="sqlite"]').setInputFiles(file!);
  await expect(page.getByRole('dialog',{name:'Restore backup'})).toBeVisible();
  await page.getByRole('button',{name:'Restore this backup'}).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
  const after = await snapshot(request);
  expect(after.mesocycles.map((m:any)=>m.id).sort()).toEqual(previous.mesocycles.map((m:any)=>m.id).sort());
});

test.describe('desktop', () => {
  test.use({ viewport: { width: 1280, height: 800 }, isMobile: false, hasTouch: false });
  for (const colorScheme of ['light', 'dark'] as const) {
    test(`log a set on desktop in ${colorScheme} mode`, async ({ page }) => {
      await page.addInitScript(theme => localStorage.setItem('sg-theme', theme), colorScheme);
      await page.emulateMedia({ colorScheme });
      await ready(page, '/?w=0&d=0');
      const column = (await page.locator('main').first().boundingBox())!;
      expect(column.width).toBeLessThanOrEqual(640);
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBeTruthy();
      // Scope to the one open exercise (the section holding the Log button) so the inputs are unambiguous.
      const row = page.locator('section').filter({ has: page.getByRole('button', { name: /^Log set \d+$/ }) });
      await row.getByRole('spinbutton', { name: 'Weight (kg)', exact: true }).fill('50');
      await row.getByRole('spinbutton', { name: 'Reps', exact: true }).fill('8');
      await row.getByRole('button', { name: /^Log set \d+$/ }).click();
      await expect(page.getByRole('button', { name: /^Edit saved set 1$/ })).toBeVisible();
    });
  }
});
