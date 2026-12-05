import { performance } from 'node:perf_hooks';
import { test } from './fixtures';
import { enableFlutterSemantics } from './helpers';

// Run once per disposable server so every sample measures the first saved set.
test('mobile calendar and first saved set timings', async ({ page }) => {
  test.skip(process.env.TEST_MOBILE_PERF !== '1', 'Opt-in timing run');
  const monday = page.getByRole('button', {
    name: /^Week 1, Monday, (?!Rest|sets logged)/i,
  });
  const measureCalendar = async () => {
    const start = performance.now();
    await page.goto('/plan');
    await enableFlutterSemantics(page);
    await monday.waitFor({ state: 'attached' });
    await monday.scrollIntoViewIfNeeded();
    return Math.round(performance.now() - start);
  };

  const cold = await measureCalendar();
  await page.waitForFunction(() => navigator.serviceWorker.controller !== null);
  const warm = await measureCalendar();
  const log = page.getByRole('button', { name: 'Log set 1', exact: true });
  const opening = performance.now();
  await monday.click();
  await log.waitFor();
  const edit = Math.round(performance.now() - opening);
  const saving = performance.now();
  await log.click();
  await page.getByRole('button', { name: 'Log set 2', exact: true }).waitFor();
  const save = Math.round(performance.now() - saving);
  await page.getByRole('button', { name: 'MESO', exact: true }).click();
  await page.getByRole('button', { name: /^Week 1, Monday, sets logged/ }).waitFor({ state: 'attached' });
  console.log('Mobile timings (ms)', JSON.stringify({ cold, warm, edit, save }));
});
