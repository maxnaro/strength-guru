import { performance } from 'node:perf_hooks';
import type { Locator, Page } from '@playwright/test';
import { test } from './fixtures';
import { anyDay, dayName, enableFlutterSemantics } from './helpers';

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
  await page.getByRole('button', { name: 'Plan', exact: true }).click();
  await page.getByRole('button', { name: /^Week 1, Monday, sets logged/ }).waitFor({ state: 'attached' });
  console.log('Mobile timings (ms)', JSON.stringify({ cold, warm, edit, save }));
});

// Compare release builds on the same browser and device. These samples measure
// browser frame opportunities, not GPU presentation or a device's refresh rate.
test('mobile frame gaps during week changes', async ({ page }) => {
  test.skip(process.env.TEST_MOBILE_PERF !== '1', 'Opt-in timing run');
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  await page.getByRole('textbox', { name: 'Reps', exact: true }).waitFor();
  await page.waitForTimeout(1200);

  for (const week of [2, 1, 2, 1, 2, 1]) {
    await page.getByRole('button', { name: anyDay }).first().click();
    const button = page.getByRole('button', { name: 'WEEK ' + week, exact: true });
    await button.waitFor();
    const sample = await page.evaluateHandle(() => ({
      result: new Promise<number[]>(resolve => {
        window.addEventListener('pointerdown', () => {
          const start = performance.now();
          let last = start;
          const gaps: number[] = [];
          const tick = () => {
            const now = performance.now();
            if (now - start >= 800) {
              resolve(gaps);
              return;
            }
            gaps.push(Math.round(now - last));
            last = now;
            requestAnimationFrame(tick);
          };
          requestAnimationFrame(tick);
        }, { once: true, capture: true });
      }),
    }));
    await button.tap();
    await page.getByRole('button', { name: dayName('Mon', week) }).first().waitFor();
    const gaps = await sample.evaluate(s => s.result);
    await sample.dispose();
    console.log('Week change', JSON.stringify({ week, gaps }));
  }
});

const percentile = (sorted: number[], share: number) =>
  sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * share))];

async function throttleCpu(page: Page) {
  const session = await page.context().newCDPSession(page);
  await session.send('Emulation.setCPUThrottlingRate', { rate: 4 });
}

async function frameGaps(page: Page, target: Locator) {
  const sample = await page.evaluateHandle(() => ({
    result: new Promise<number[]>(resolve => {
      window.addEventListener('pointerdown', () => {
        const start = performance.now();
        let last = start;
        const gaps: number[] = [];
        const tick = () => {
          const now = performance.now();
          gaps.push(now - last);
          last = now;
          if (now - start >= 800) resolve(gaps);
          else requestAnimationFrame(tick);
        };
        requestAnimationFrame(tick);
      }, { once: true, capture: true });
    }),
  }));
  await target.tap();
  const gaps = await sample.evaluate(s => s.result);
  await sample.dispose();
  return gaps;
}

function report(moment: string, samples: number[][]) {
  const gaps = samples.flat().sort((a, b) => a - b);
  console.log('Frame gaps (ms)', JSON.stringify({
    moment,
    taps: samples.length,
    frames: gaps.length,
    median: +percentile(gaps, .5).toFixed(1),
    p95: +percentile(gaps, .95).toFixed(1),
    max: +gaps[gaps.length - 1].toFixed(1),
    over50: gaps.filter(gap => gap > 50).length,
    worstPerTap: samples.map(sample => Math.round(Math.max(...sample))),
  }));
}

// Chromium only: CPU throttling uses the DevTools protocol.
test('mobile frame gaps while logging and reviewing', async ({ page, browserName }) => {
  test.skip(process.env.TEST_MOBILE_PERF !== '1' || browserName !== 'chromium', 'Opt-in Chromium timing run');
  test.setTimeout(300_000);
  await page.goto('/log?week=0&day=0');
  await enableFlutterSemantics(page);
  const log = page.getByRole('button', { name: /^Log set \d+$/ });
  await log.waitFor();
  await page.waitForTimeout(1200);
  await throttleCpu(page);

  const exercises: number[][] = [];
  for (let i = 0; i < 8; i++) {
    const other = page.getByRole('button', { name: /\d+ \/ \d+$|, \d+ of \d+ sets/ }).nth((i + 1) % 2);
    await other.scrollIntoViewIfNeeded();
    exercises.push(await frameGaps(page, other));
    await page.waitForTimeout(400);
  }
  report('change exercise', exercises);

  const saves: number[][] = [];
  for (let i = 0; i < 8; i++) {
    await log.scrollIntoViewIfNeeded();
    saves.push(await frameGaps(page, log));
    await page.waitForTimeout(700);
  }
  report('save set', saves);

  const tabs: number[][] = [];
  for (const name of ['Plan', 'Workout', 'Plan', 'Workout', 'Plan', 'Workout', 'Plan', 'Workout', 'Plan', 'Workout']) {
    const gaps = await frameGaps(page, page.getByRole('button', { name, exact: true }));
    if (tabs.length > 0 || name === 'Workout') tabs.push(gaps);
    await page.waitForTimeout(400);
  }
  report('switch tab', tabs);

  await page.getByRole('button', { name: 'Progress', exact: true }).click();
  await page.getByRole('button', { name: 'Weekly volume', exact: true }).click();
  await page.getByRole('button', { name: /^Week 1\b/ }).waitFor();
  await page.waitForTimeout(1500);
  const weeks: number[][] = [];
  for (const week of [2, 1, 2, 1, 2, 1, 2, 1]) {
    weeks.push(await frameGaps(page, page.getByRole('button', { name: new RegExp('^Week ' + week + '(, deload)?$') })));
    await page.waitForTimeout(400);
  }
  report('change week', weeks);
});
