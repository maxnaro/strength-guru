import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

test.use({ serviceWorkers: 'block' });

test('generation retry reaches reviewed plan save after a source-specific failure', async ({ page, request, baseURL }) => {
  let attempt = 0;
  const plan = {
    name: 'Generated Review Plan',
    numWeeks: 5,
    days: [
      { dayIdx: 0, label: 'Monday', exercises: [] },
    ],
  };

  await page.route('**/api/v1/jobs', async route => {
    if (route.request().method() !== 'POST') return route.continue();
    attempt++;
    await route.fulfill({ json: { id: `generate-attempt-${attempt}` } });
  });
  await page.route('**/api/v1/jobs/*', async route => {
    const id = new URL(route.request().url()).pathname.split('/').at(-1);
    if (id === 'generate-attempt-1') {
      await route.fulfill({ json: { id, state: 'failed', progress: 'Failed', error: 'Stubbed generation failure.' } });
      return;
    }
    await route.fulfill({ json: { id, state: 'complete', progress: 'Complete', result: plan } });
  });

  await reseed(request, baseURL!);
  await page.goto('/plan');
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: 'Zercher Focus', exact: true }).click();
  await page.getByText('Generate from description', { exact: true }).click();

  await page.getByRole('textbox', { name: 'Program description' }).fill('A simple strength plan');
  await page.getByRole('button', { name: 'Generate Program', exact: true }).click();
  await expect(page.getByText('Program generation failed', { exact: true })).toBeVisible();
  await expect(page.getByText('Stubbed generation failure.', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Retry', exact: true })).toBeVisible();

  await page.getByRole('button', { name: 'Retry', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Save Reviewed Plan', exact: true })).toBeVisible();
  await page.getByRole('textbox', { name: 'Plan name' }).click();
  await expect(page.locator('input:focus')).toHaveValue('Generated Review Plan');
  expect(attempt).toBe(2);
});
