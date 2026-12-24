import { expect, test, type Page } from '@playwright/test';
import { enableFlutterSemantics } from './helpers';

const hevy = [
  '"title","start_time","end_time","description","exercise_title","superset_id","exercise_notes","set_index","set_type","weight_kg","reps","distance_km","duration_seconds","rpe"',
  '"Upper","1 Apr 2025, 18:00","1 Apr 2025, 19:00","","Bench Press (Barbell)",,"",0,"warmup",40,5,,,',
  '"Upper","1 Apr 2025, 18:00","1 Apr 2025, 19:00","","Bench Press (Barbell)",,"",1,"normal",62.5,8,,,8',
  '"Upper","1 Apr 2025, 18:00","1 Apr 2025, 19:00","","Bench Press (Barbell)",,"",2,"normal",62.5,7,,,9',
  '"Upper","1 Apr 2025, 18:00","1 Apr 2025, 19:00","","Sled Drag Special",,"",0,"normal",100,3,,,',
].join('\n');

async function importFile(page: Page) {
  const chooser = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Choose CSV file', exact: true }).click();
  await (await chooser).setFiles({ name: 'workouts.csv', mimeType: 'text/csv', buffer: Buffer.from(hevy) });
  await expect(page.getByText('3 sets · 18 reps')).toBeVisible();
}

test('a Hevy export is imported once and its days list the sets', async ({ page }, testInfo) => {
  const subject = `history-${crypto.randomUUID()}`;
  await page.route('**/authorize?*', route => {
    const destination = new URL(route.request().url());
    destination.searchParams.set('test_subject', subject);
    return route.continue({ url: destination.toString() });
  });
  const capture = async (name: string) =>
    testInfo.attach(name, { body: await page.screenshot({ path: testInfo.outputPath(`${name}.png`) }), contentType: 'image/png' });

  await page.goto('/');
  await enableFlutterSemantics(page);
  const returned = page.waitForEvent('load');
  await page.getByRole('button', { name: 'Sign in', exact: true }).click();
  await returned;
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: /^Import training history/ }).click();
  await importFile(page);
  await expect(page.getByText(/1 training day\n/)).toBeVisible();
  await capture('history-preview');
  await page.getByRole('button', { name: 'Import 3 sets', exact: true }).click();
  await expect(page.getByText(/^Imported 3 new sets/)).toBeVisible();
  await capture('history-result');
  await page.getByRole('button', { name: 'Done', exact: true }).click();

  const session = await (await page.request.get('/api/v1/auth/session')).json();
  const savedSets = async () => {
    const response = await page.request.get('/api/v1/sync', {
      headers: { 'x-strength-guru-account': session.accountId },
    });
    expect(response.ok()).toBe(true);
    return (await response.json()).snapshot.set_entries;
  };
  await expect.poll(async () => (await savedSets()).length).toBe(3);

  await page.getByRole('button', { name: /^View imported history/ }).click();
  await page.getByRole('button', { name: /^Hevy history 2025/ }).click();
  await page.getByRole('button', { name: 'Plan', exact: true }).click();
  await page.getByRole('button', { name: /sets logged/ }).click();
  await expect(page.getByText('Imported sets')).toBeVisible();
  await expect(page.getByText('Sled Drag Special')).toBeVisible();
  await capture('history-day');

  await page.reload();
  await enableFlutterSemantics(page);
  await page.getByRole('button', { name: 'Plan', exact: true }).click();
  await page.getByRole('button', { name: /sets logged/ }).click();
  await expect(page.getByText('Sled Drag Special')).toBeVisible();
  await page.getByRole('button', { name: /Profile/ }).click();
  await page.getByRole('button', { name: /^Import workout history/ }).click();
  await importFile(page);
  await page.getByRole('button', { name: 'Import 3 sets', exact: true }).click();
  await expect(page.getByText(/^Nothing new to import/)).toBeVisible();
  expect(await savedSets()).toHaveLength(3);
});
