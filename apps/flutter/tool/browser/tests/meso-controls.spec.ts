import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

test('asks before deleting a week and keeps it when cancelled', async ({ page, request, baseURL }) => {
  await reseed(request, baseURL!);
  await page.goto('/plan');
  await enableFlutterSemantics(page);

  const monday = page.getByRole('button', { name: /^Week 1, Monday,/ });
  const thursday = page.getByRole('button', { name: /^Week 1, Thursday,/ });
  await expect(thursday).toBeVisible();
  const cell = await thursday.boundingBox();
  if (!cell) throw new Error('Calendar cell has no bounds');

  const x = cell.x + cell.width / 2;
  const y = cell.y + cell.height / 2;
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x - 145, y, { steps: 12 });
  await page.mouse.up();

  await expect(page.getByRole('button', { name: 'Delete week', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Cancel', exact: true }).click();
  await expect(monday).toBeVisible();
  await expect(page.getByRole('button', { name: 'Delete week', exact: true })).toHaveCount(0);
});
