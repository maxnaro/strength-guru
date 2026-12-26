import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, reseed } from './helpers';

test('desktop presents the workout, plan and report alongside their companion views', async ({ page, request, baseURL }) => {
  await reseed(request, baseURL!);
  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  const button = (name: string | RegExp) => page.getByRole('button', { name, exact: typeof name === 'string' });
  const log = button('Log set 1');
  const edit = button('Edit day');
  await expect(log).toBeVisible();
  await expect(edit).toBeVisible();
  await expect(button('Next day')).toHaveCount(0);
  await expect.poll(async () => {
    const [left, right] = await Promise.all([log.boundingBox(), edit.boundingBox()]);
    return left && right && left.x + left.width < right.x;
  }).toBe(true);
  await button(/^Barbell Shoulder Press/).click();
  await expect(button('Exercise actions for Barbell Shoulder Press')).toBeAttached();
  await button('Plan').click();
  await expect(button(/^Week 1, Monday,/)).toBeVisible();
  await expect(button('Edit day plan').first()).toBeVisible();
  await expect(button("Today's session")).toHaveCount(1);
  await button('Progress').click();
  await button('Weekly volume').click();
  await page.mouse.move(700, 500);
  await expect.poll(async () => {
    await page.mouse.wheel(0, 600);
    return button('Plan report').isVisible();
  }).toBe(true);
  await button('Plan report').click();
  await expect(page.getByText(/Adherence/i).first()).toBeVisible();
});
