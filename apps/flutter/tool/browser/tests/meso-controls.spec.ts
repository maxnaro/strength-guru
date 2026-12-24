import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

test('asks before deleting a week and keeps it when cancelled', async ({ page, request, baseURL }) => {
  await reseed(request, baseURL!);
  await page.goto('/plan');
  await enableFlutterSemantics(page);

  const monday = page.getByRole('button', { name: /^Week 1, Monday,/ });
  const saturday = page.getByRole('button', { name: /^Week 1, Saturday,/ });
  await expect(saturday).toBeVisible();
  const firstCell = await monday.boundingBox();
  const lastCell = await saturday.boundingBox();
  if (!firstCell || !lastCell) throw new Error('Calendar cells have no bounds');

  const x = lastCell.x + lastCell.width / 2;
  const y = lastCell.y + lastCell.height / 2;
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(firstCell.x, y, { steps: 12 });
  await page.mouse.up();

  await expect(page.getByRole('button', { name: 'Delete week', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'Cancel', exact: true }).click();
  await expect(monday).toBeVisible();
  await expect(page.getByRole('button', { name: 'Delete week', exact: true })).toHaveCount(0);
});

test('opens week actions from the week label', async ({ page, request, baseURL }) => {
  await reseed(request, baseURL!);
  await page.goto('/plan');
  await enableFlutterSemantics(page);
  const button = (name: string) => page.getByRole('button', { name, exact: true }).first();

  await button('Week 1 options').click();
  await button('Mark as deload').click();
  await expect(button('Week 1 options, deload')).toBeVisible();

  await button('Week 1 options, deload').click();
  await button('Delete week').click();
  await expect(page.getByText('Delete week 1?')).toBeAttached();
  await button('Cancel').click();
  await expect(button('Week 1 options, deload')).toBeVisible();
});
