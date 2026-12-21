import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics } from './helpers';

test('browser chrome follows the saved theme and changes in system mode', async ({ page }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.addInitScript(() => localStorage.setItem('sg-theme', 'light'));
  await page.goto('/');
  await enableFlutterSemantics(page);

  const themeColor = page.locator('#sg-theme-color');
  await expect(themeColor).toHaveAttribute('content', '#f4f1ea');

  if (page.viewportSize()!.width < 900) {
    await page.getByRole('button', { name: 'Switch to dark theme' }).click();
    await expect(themeColor).toHaveAttribute('content', '#0e0f12');
    await page.getByRole('button', { name: 'Switch to light theme' }).click();
    await expect(themeColor).toHaveAttribute('content', '#f4f1ea');
    await page.getByRole('button', { name: 'Profile', exact: true }).click();
  }
  await page.getByRole('button', { name: 'Theme', exact: true }).click();
  await page.getByRole('menuitem', { name: 'Auto', exact: true }).click();
  await expect(themeColor).toHaveAttribute('content', '#0e0f12');

  await page.emulateMedia({ colorScheme: 'light' });
  await expect(themeColor).toHaveAttribute('content', '#f4f1ea');
});

test('profile saves a palette across reloads and preserves the workout on tab changes', async ({ page }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);

  const button = (name: string | RegExp) => page.getByRole('button', { name, exact: typeof name === 'string' });
  const chrome = page.locator('#sg-theme-color');
  await button('Profile').click();
  await button(/^Appearance/).click();
  await button('Kimbie').click();
  await button('Save theme').click();
  await expect(chrome).toHaveAttribute('content', '#221a0f');

  await button('Workout').click();
  await expect(page).toHaveURL(/\/log\?week=0&day=0$/);
  await expect(page.getByRole('button', { name: /WEEK 1 · Monday/ })).toBeVisible();
  await page.reload();
  await enableFlutterSemantics(page);
  await expect(chrome).toHaveAttribute('content', '#221a0f');
  await page.emulateMedia({ colorScheme: 'light' });
  await expect(chrome).toHaveAttribute('content', '#fbebd4');
});
