import { expect } from '@playwright/test';
import { test } from './fixtures';
import { dayName, enableFlutterSemantics, reseed } from './helpers';

test('browser chrome follows the saved theme and changes in system mode', async ({ page, request, baseURL }) => {
  await page.emulateMedia({ colorScheme: 'dark' });
  await page.addInitScript(() => localStorage.setItem('sg-theme', 'light'));
  await reseed(request, baseURL!);
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);

  const themeColor = page.locator('#sg-theme-color');
  await expect(themeColor).toHaveAttribute('content', '#f4f1ea');

  const phone = page.viewportSize()!.width < 900;
  const chooseMode = async (mode: 'Light' | 'Dark' | 'System') => {
    if (phone) {
      await page.getByRole('button', { name: /^Appearance/ }).click();
      await page.getByRole('button', { name: mode, exact: true }).click();
      await page.getByRole('button', { name: 'Save theme' }).click();
    } else {
      await page.getByRole('button', { name: /^Theme\b/ }).click();
      await page.getByRole('menuitem', { name: mode === 'System' ? 'Auto' : mode, exact: true }).click();
    }
  };
  if (phone) {
    await expect(page.getByRole('button', { name: 'Log set 1', exact: true })).toBeVisible();
    await expect(page.getByRole('button', { name: /Switch to (light|dark) theme/ })).toHaveCount(0);
    await page.getByRole('button', { name: 'Profile', exact: true }).click();
    await expect(page.getByRole('button', { name: /^Theme\b/ })).toHaveCount(0);
  }
  await chooseMode('Dark');
  await expect(themeColor).toHaveAttribute('content', '#0e0f12');
  await chooseMode('Light');
  await expect(themeColor).toHaveAttribute('content', '#f4f1ea');
  await chooseMode('System');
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
  await expect(page.getByRole('button', { name: dayName('Mon', 1) })).toBeVisible();
  await page.reload();
  await enableFlutterSemantics(page);
  await expect(chrome).toHaveAttribute('content', '#221a0f');
  await page.emulateMedia({ colorScheme: 'light' });
  await expect(chrome).toHaveAttribute('content', '#fbebd4');
});
