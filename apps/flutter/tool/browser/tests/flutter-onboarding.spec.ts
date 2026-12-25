import { expect, test, type Page } from '@playwright/test';
import { enableFlutterSemantics, firstSavedSet } from './helpers';

const timeLimitMs = 120_000;

async function fill(page: Page, name: string, value: string) {
  const field = page.getByRole('textbox', { name, exact: true });
  await field.click();
  await field.and(page.locator('input[autocorrect=on]:focus')).fill(value);
}

test('a new account saves its first set from a starter plan', async ({ page }, testInfo) => {
  test.setTimeout(timeLimitMs * 2);
  const subject = `onboarding-${crypto.randomUUID()}`;
  await page.route('**/authorize?*', route => {
    const destination = new URL(route.request().url());
    destination.searchParams.set('test_subject', subject);
    return route.continue({ url: destination.toString() });
  });
  const started = Date.now();

  await page.goto('/');
  await enableFlutterSemantics(page);
  await expect(page.getByText('Your first sign-in creates a private account.')).toBeVisible();
  const returned = page.waitForEvent('load');
  await page.getByRole('button', { name: 'Sign in', exact: true }).click();
  await returned;
  await enableFlutterSemantics(page);
  await expect(page.getByText('Set up your first plan')).toBeVisible();
  await expect(page.getByRole('button', { name: /^Describe a plan/ })).toBeDisabled();
  await expect(page.getByRole('button', { name: /^Import a plan CSV/ })).toBeDisabled();
  await expect(page.getByRole('button', { name: /^Create blank plan/ })).toBeInViewport({ ratio: 1 });
  await testInfo.attach('welcome', { body: await page.screenshot(), contentType: 'image/png' });

  await page.getByRole('button', { name: /^Strength\s+goal/ }).click();
  await page.getByRole('button', { name: /^3\s+days/ }).click();
  await page.getByRole('button', { name: 'Starter plans', exact: true }).click();
  await page.getByRole('button', { name: /^Three-Day Strength/ }).click();
  await page.getByRole('button', { name: 'Use this plan', exact: true }).click();
  await fill(page, 'Weight (kg)', '40');
  await fill(page, 'Reps', '5');
  await fill(page, 'RIR', '2');
  await page.getByRole('button', { name: 'Log set 1', exact: true }).click();

  const session = await (await page.request.get('/api/v1/auth/session')).json();
  expect(session.owner).toBe(false);
  const savedSets = async () => {
    const response = await page.request.get('/api/v1/sync', {
      headers: { 'x-strength-guru-account': session.accountId },
    });
    expect(response.ok()).toBe(true);
    return (await response.json()).snapshot.set_entries;
  };
  await expect.poll(async () => (await savedSets()).length).toBe(1);
  const elapsedMs = Date.now() - started;

  await expect(page.getByRole('button', { name: firstSavedSet })).toBeVisible();
  expect(await savedSets()).toMatchObject([{ weight: 40, reps: 5, rir: 2 }]);
  const seconds = (elapsedMs / 1000).toFixed(1);
  const measurement = `${seconds} s from opening the app to the first set on the server, automated in ${testInfo.project.name}, not a person on a phone`;
  testInfo.annotations.push({ type: 'first-set-time', description: measurement });
  await testInfo.attach('first-set-time', { body: measurement, contentType: 'text/plain' });
  console.log(measurement);
  expect(elapsedMs).toBeLessThan(timeLimitMs);
});
