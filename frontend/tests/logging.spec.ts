import { expect } from '@playwright/test';
import { test } from './fixtures';
import { monday } from './helpers';

test('the next set starts with fresh defaults when the logger returns to it', async ({ page, request, baseURL }) => {
  const sync = await request.get('/api/v1/sync');
  expect(sync.ok()).toBeTruthy();
  const state = await sync.json();
  const program = state.revisions.find((row: { resource: string }) => row.resource === 'program');
  const reset = await request.post('/api/v1/commands', {
    headers: { origin: new URL(baseURL!).origin },
    data: {
      operationId: crypto.randomUUID(),
      epoch: state.epoch,
      type: 'forceReseed',
      payload: {},
      expectedRevision: program?.revision ?? 0,
    },
  });
  expect(reset.ok(), await reset.text()).toBeTruthy();
  await monday(page);
  const exercise = page.locator('.exercise-card').first();
  const reps = exercise.getByRole('spinbutton', { name: 'REPS', exact: true });
  const initial = await reps.inputValue();
  await reps.fill(initial === '47' ? '46' : '47');

  await exercise.getByRole('button', { name: 'Set 2', exact: true }).press('Enter');
  const weight = exercise.getByRole('spinbutton', { name: 'WEIGHT (KG)', exact: true });
  await expect(weight).toBeFocused();

  await exercise.getByRole('button', { name: 'Log set', exact: true }).press('Enter');
  await expect(exercise.getByRole('button', { name: 'Edit saved set 2', exact: true })).toBeVisible();
  await expect(reps).toHaveValue(initial);
  await expect(weight).toBeFocused();
});
