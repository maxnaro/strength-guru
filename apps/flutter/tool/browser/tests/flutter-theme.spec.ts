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

  await page.getByRole('button', { name: 'Theme', exact: true }).click();
  await page.getByRole('menuitem', { name: 'Auto', exact: true }).click();
  await expect(themeColor).toHaveAttribute('content', '#0e0f12');

  await page.emulateMedia({ colorScheme: 'light' });
  await expect(themeColor).toHaveAttribute('content', '#f4f1ea');
});
