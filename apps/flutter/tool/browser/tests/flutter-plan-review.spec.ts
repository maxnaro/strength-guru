import { expect, type Locator } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

test.use({ serviceWorkers: 'block' });

async function enterFlutterText(input: Locator, value: string) {
  await expect(input).toBeFocused();
  // WebKit can attach the editor before Flutter is ready to receive its first keystroke.
  await expect(async () => {
    await input.press('ControlOrMeta+A');
    await input.pressSequentially(value, { delay: 25 });
    await expect(input).toHaveValue(value, { timeout: 750 });
  }).toPass({ timeout: 5_000 });
}

test('generation retry reaches edited and AI-fixed reviewed plan save', async ({ page, request, baseURL }) => {
  let generationAttempt = 0;
  const requests: Record<string, unknown>[] = [];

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
  await page.getByRole('button', { name: 'Zercher Focus', exact: true }).click();
  await page.getByText('Generate from description', { exact: true }).click();

  const description = page.getByRole('textbox', { name: 'Program description' });
  await description.click();
  const descriptionInput = page.locator('textarea:focus, input:focus');
  await enterFlutterText(descriptionInput, 'A simple strength plan');
  await page.getByRole('button', { name: 'Generate Program', exact: true }).click();
  await expect.poll(() => page.locator('flutter-view').ariaSnapshot()).toContain('Program generation failed');
  await expect.poll(() => page.locator('flutter-view').ariaSnapshot()).toContain('Stubbed generation failure.');
  await page.getByRole('button', { name: 'Retry', exact: true }).click();

  const planName = page.getByRole('textbox', { name: 'Plan name' });
  await expect(page.getByRole('button', { name: 'Fix with AI', exact: true })).toBeVisible();
  await planName.click();
  const nameInput = page.locator('input:focus');
  await expect(nameInput).toHaveValue('Generated Review Plan');
  await enterFlutterText(nameInput, 'Edited Review Plan');

  await page.getByRole('button', { name: 'Fix with AI', exact: true }).click();
  const save = page.getByRole('button', { name: 'Save Reviewed Plan', exact: true });
  await expect(save).toBeVisible();
  await expect(page.getByRole('button', { name: 'Fix with AI', exact: true })).toHaveCount(0);
  await planName.click();
  await expect(nameInput).toHaveValue('Edited Review Plan');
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
