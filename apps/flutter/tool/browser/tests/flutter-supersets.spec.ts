import { expect } from '@playwright/test';
import { test } from './fixtures';
import { enableFlutterSemantics, expectSynced, reseed } from './helpers';

test.beforeEach(async ({ request, baseURL }) => reseed(request, baseURL!));

test('groups exercises offline for one workout and syncs without changing the plan', async ({ page, context, request, baseURL }) => {
  const snapshot = async () =>
    (await (await request.get('/api/v1/sync')).json()).snapshot;
  const groups = async () =>
    (await snapshot()).settings.filter((row: { key: string }) => row.key.includes('supersets:'));
  const menu = page.getByRole('button', { name: /^Exercise actions for / });
  const chooseAction = async (name: string) => {
    await menu.click();
    await page.getByRole('menuitem', { name }).click();
  };
  const planned = (await snapshot()).day_overrides;

  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  await expectSynced(page);
  await expect.poll(() => page.evaluate(() =>
    navigator.serviceWorker.controller?.scriptURL,
  )).toBe(new URL('/sw.js', baseURL).href);
  await context.setOffline(true);

  await chooseAction('Superset with…');
  await page.getByRole('button', { name: /Cable Rear Delt Flyes/ }).last().click();
  await expect(page.getByText(/A2/).or(page.getByRole('button', { name: /^A2/ })).first()).toBeAttached();
  await chooseAction('Undo superset');
  await expect(page.getByRole('button', { name: /^A2/ })).toHaveCount(0);
  await chooseAction('Superset with…');
  await page.getByRole('button', { name: /Cable Rear Delt Flyes/ }).last().click();
  await expect(page.getByText(/A2/).or(page.getByRole('button', { name: /^A2/ })).first()).toBeAttached();
  expect(await groups()).toEqual([]);

  await context.setOffline(false);
  await expect.poll(async () => (await groups()).length).toBe(1);
  await expectSynced(page);
  const [group] = await groups();
  expect(group.key).toMatch(/^workout_supersets:.+:0:0$/);
  expect(JSON.parse(group.value)).toEqual([[expect.any(String), expect.any(String)]]);
  expect((await snapshot()).day_overrides).toEqual(planned);
});

test('saves an exercise note and shows it again after a reload', async ({ page, request }) => {
  const notes = async () =>
    (await (await request.get('/api/v1/sync')).json()).snapshot.settings
      .filter((row: { key: string }) => row.key.startsWith('exercise_note:'));

  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  await expectSynced(page);
  await page.getByRole('button', { name: /^Exercise actions for / }).click();
  await page.getByRole('menuitem', { name: 'Add note' }).click();
  await page.getByRole('textbox', { name: 'Note', exact: true }).fill('Seat 4, narrow grip');
  await page.getByRole('button', { name: 'Save note', exact: true }).click();
  await expect.poll(notes).toEqual([
    expect.objectContaining({ value: 'Seat 4, narrow grip' }),
  ]);

  await page.goto('/plan');
  await page.goto('/?w=0&d=0');
  await enableFlutterSemantics(page);
  await expect(page.getByText(/Seat 4, narrow grip/)
    .or(page.getByRole('group', { name: /Seat 4, narrow grip/ })).first()).toBeAttached();
});
