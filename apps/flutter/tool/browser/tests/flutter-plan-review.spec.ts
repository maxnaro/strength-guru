import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

test.use({ serviceWorkers: 'block' });

const planSwitcher = /^(Plans|Zercher Focus)$/;

test('generation retry reaches edited and AI-fixed reviewed plan save', async ({ page, request, baseURL }) => {
  let generationAttempt = 0;
  const requests: Record<string, unknown>[] = [];

  await page.route('**/api/v1/ai/status', route => route.fulfill({ json: { aiAvailable: true } }));
  await page.route('**/api/v1/jobs', async route => {
    if (route.request().method() !== 'POST') return route.continue();
    generationAttempt++;
    await route.fulfill({ json: { id: `plan-attempt-${generationAttempt}` } });
  });
  await page.route('**/api/v1/jobs/*', async route => {
    const id = new URL(route.request().url()).pathname.split('/').at(-1);
    if (id === 'plan-attempt-1') {
      await route.fulfill({ json: { id, state: 'failed', progress: 'Failed', error: 'Stubbed generation failure.' } });
      return;
    }
    if (id === 'plan-attempt-2') {
      await route.fulfill({
        json: {
          id,
          state: 'complete',
          progress: 'Complete',
          result: {
            name: 'Generated Review Plan',
            numWeeks: 5,
            days: [{ dayIdx: 0, label: 'Monday', exercises: [] }],
            advisories: [{ severity: 'warn', scope: 'volume', message: 'Review weekly volume.' }],
          },
        },
      });
      return;
    }
    await route.fulfill({
      json: {
        id,
        state: 'complete',
        progress: 'Complete',
        result: {
          name: 'AI Revised Plan',
          numWeeks: 5,
          days: [{ dayIdx: 0, label: 'Monday', exercises: [] }],
        },
      },
    });
  });

  let allowSave = false;
  await page.route('**/api/v1/commands', async route => {
    if (route.request().method() !== 'POST') return route.continue();
    const body = route.request().postDataJSON();
    if (body.type !== 'importMesoFromPlan') return route.continue();
    requests.push(body);
    if (!allowSave) {
      await route.abort('failed');
      return;
    }
    await route.continue();
  });

  await reseed(request, baseURL!);
  await page.goto('/plan');
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: planSwitcher }).first().click();
  await page.getByRole('button', { name: /^Describe a plan/ }).click();

  const description = page.getByRole('textbox', { name: 'Plan description' });
  await description.click();
  await expect(description).toBeFocused();
  await page.keyboard.type('A simple strength plan', { delay: 25 });
  await expect(description).toHaveValue('A simple strength plan');
  await page.getByRole('button', { name: 'Generate plan', exact: true }).click();
  await expect.poll(() => page.locator('flutter-view').ariaSnapshot()).toContain('Plan generation failed');
  await expect.poll(() => page.locator('flutter-view').ariaSnapshot()).toContain('Stubbed generation failure.');
  await page.getByRole('button', { name: 'Retry', exact: true }).click();

  const planName = page.getByRole('textbox', { name: 'Plan name' }).and(page.locator('[aria-label]'));
  await expect(page.getByRole('button', { name: 'Fix with AI', exact: true })).toBeVisible();
  await planName.click();
  await expect(planName).toHaveValue('Generated Review Plan');
  await page.keyboard.press('ControlOrMeta+A');
  await page.keyboard.type('Edited Review Plan', { delay: 25 });
  await expect(planName).toHaveValue('Edited Review Plan');

  await page.getByRole('button', { name: 'Fix with AI', exact: true }).click();
  const save = page.getByRole('button', { name: 'Save reviewed plan', exact: true });
  await expect(save).toBeVisible();
  await expect(page.getByRole('button', { name: 'Fix with AI', exact: true })).toHaveCount(0);
  await planName.click();
  await expect(planName).toHaveValue('Edited Review Plan');
  expect(generationAttempt).toBe(3);

  await save.click();
  await expect.poll(() => page.locator('flutter-view').ariaSnapshot()).toContain('Save failed');
  const failedRequests = requests.length;
  expect(failedRequests).toBeGreaterThan(0);
  allowSave = true;
  await page.getByRole('button', { name: 'Retry', exact: true }).click();
  await expect.poll(async () => (await request.get('/api/v1/sync')).json()).toMatchObject({
    snapshot: { mesocycles: expect.arrayContaining([expect.objectContaining({ name: 'Edited Review Plan' })]) },
  });

  expect(requests.length).toBeGreaterThan(failedRequests);
  for (const attempt of requests) expect(attempt).toEqual(requests[0]);
  const sync = await (await request.get('/api/v1/sync')).json();
  expect(sync.snapshot.mesocycles.filter((meso: { name: string }) => meso.name === 'Edited Review Plan')).toHaveLength(1);
});

test('a plan left generating announces itself here and after a reload', async ({ page, request, baseURL }) => {
  const finished = new Set<string>();
  let submitted = 0;
  await page.route('**/api/v1/ai/status', route => route.fulfill({ json: { aiAvailable: true } }));
  await page.route('**/api/v1/jobs', async route => {
    if (route.request().method() !== 'POST') return route.continue();
    await route.fulfill({ json: { id: `background-${++submitted}` } });
  });
  await page.route('**/api/v1/jobs/*', async route => {
    const id = new URL(route.request().url()).pathname.split('/').at(-1)!;
    await route.fulfill({
      json: finished.has(id)
        ? {
            id,
            state: 'complete',
            progress: 'Complete',
            result: { name: `Plan ${id}`, numWeeks: 5, days: [{ dayIdx: 0, label: 'Monday', exercises: [] }] },
          }
        : { id, state: 'running', progress: 'Working' },
    });
  });
  const snapshot = () => page.locator('flutter-view').ariaSnapshot();
  const generateAndLeave = async (text: string) => {
    await page.getByRole('button', { name: planSwitcher }).first().click();
    await page.getByRole('button', { name: /^Describe a plan/ }).click();
    const description = page.getByRole('textbox', { name: 'Plan description' });
    await description.click();
    await expect(description).toBeFocused();
    await page.keyboard.type(text, { delay: 25 });
    await page.getByRole('button', { name: 'Generate plan', exact: true }).click();
    await expect.poll(snapshot).toContain("You can leave. We'll tell you when it's ready.");
    await page.getByRole('button', { name: 'Continue in background', exact: true }).click();
    await expect(page.getByRole('button', { name: planSwitcher }).first()).toBeVisible();
    await expect.poll(snapshot).toContain('Zercher Focus');
  };

  await reseed(request, baseURL!);
  await page.goto('/plan');
  await enableFlutterSemantics(page);
  await generateAndLeave('First plan');
  finished.add('background-1');
  await expect.poll(snapshot, { timeout: 15_000 }).toContain('Plan ready');
  await page.screenshot({ path: test.info().outputPath('plan-ready.png') });
  await page.getByRole('button', { name: 'Review', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Save reviewed plan', exact: true })).toBeVisible();

  await page.goto('/plan');
  await enableFlutterSemantics(page);
  await generateAndLeave('Second plan');
  await page.goto('about:blank');
  finished.add('background-2');
  await page.goto('/plan');
  await enableFlutterSemantics(page);
  await expect.poll(snapshot, { timeout: 15_000 }).toContain('Plan ready');
  await page.getByRole('button', { name: 'Review', exact: true }).click();
  const planName = page.getByRole('textbox', { name: 'Plan name' }).and(page.locator('[aria-label]'));
  await planName.click();
  await expect(planName).toHaveValue('Plan background-2');
});
