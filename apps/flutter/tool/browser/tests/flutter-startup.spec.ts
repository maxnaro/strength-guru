import { expect, type Page, type Route } from '@playwright/test';
import { test } from './fixtures';
import { dayName, enableFlutterSemantics } from './helpers';

test.use({ serviceWorkers: 'block' });
test.afterEach(async ({ page }) => page.unrouteAll({ behavior: 'ignoreErrors' }));

const sessionRequests = '**/api/v1/auth/session';
const syncRequests = '**/api/v1/sync*';
const stall = () => new Promise<void>(() => {});
const beforeRequestTimeout = 10_000;
const workout = (page: Page) => page.getByRole('button', { name: dayName('Mon', 1) });

async function openWorkout(page: Page, timeout?: number) {
  await page.goto('about:blank');
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  await expect(workout(page)).toBeVisible({ timeout });
}

test('shows the stored workout while the server stalls', async ({ page }) => {
  await openWorkout(page);
  await page.route(sessionRequests, stall);
  await page.route(syncRequests, stall);

  await openWorkout(page, beforeRequestTimeout);
});

test('returns to sign-in once the server reports a revoked session', async ({ page, context }) => {
  await openWorkout(page);
  let answerSession = () => {};
  const answered = new Promise<void>(resolve => (answerSession = resolve));
  await page.route(sessionRequests, async (route: Route) => {
    await answered;
    await route.continue();
  });
  await page.route(syncRequests, stall);
  await context.clearCookies();

  await openWorkout(page, beforeRequestTimeout);
  answerSession();
  await expect(page.getByRole('button', { name: 'Sign in', exact: true })).toBeVisible();
  await expect(workout(page)).toHaveCount(0);
});

test('stops polling while hidden', async ({ page }) => {
  await page.clock.install();
  await openWorkout(page);
  const setVisibility = (state: string) => page.evaluate(state => {
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => state });
    document.dispatchEvent(new Event('visibilitychange'));
  }, state);
  const polled = Promise.all([page.waitForRequest(sessionRequests), page.waitForRequest(syncRequests)]);
  await page.clock.runFor(16_000);
  await polled;

  await setVisibility('hidden');
  await page.waitForTimeout(2000);
  const requests: string[] = [];
  page.on('request', request => {
    if (request.url().includes('/api/')) requests.push(request.url());
  });

  await page.clock.runFor(32_000);
  await page.waitForTimeout(2000);
  expect(requests).toEqual([]);

  const resumed = page.waitForRequest(sessionRequests);
  await setVisibility('visible');
  await resumed;
});
