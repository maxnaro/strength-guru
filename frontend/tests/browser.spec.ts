// Specs marked test.fixme await their screens: Sync (Task 5), Plans (Task 6), Plan editor (Task 9), History (Task 12), Swap/Guide (Task 13) and Settings (Task 14).
import { test, signIn } from './fixtures';
import { expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { ready, monday, offlineReady, replica } from './helpers';

test.fixme('real API, direct URLs, semantic controls and missing assets', async ({ page, request }) => {
  const errors: string[] = [];
  page.on('pageerror', e => errors.push(e.message));
  for (const path of ['/', '/today', '/log', '/meso', '/generate', '/import']) {
    await ready(page, path);
    if(path==='/' || path==='/today')await expect(page).toHaveURL(/\/today$/);
    const menu = page.getByRole('button', { name: 'Open navigation' });
    if (await menu.isVisible()) await menu.click();
    const nav = page.getByRole('navigation', { name: 'Main navigation' });
    await expect(nav.getByRole('link')).toHaveText(['Today', 'Mesocycle', 'Log', 'Generate', 'Import']);
    if (await menu.isVisible()) await page.keyboard.press('Escape');
  }
  expect((await request.get('/missing-file.js')).status()).toBe(404);
  expect((await request.get('/api/v1/unknown')).status()).toBe(404);
  expect((await request.post('/api/v1/commands', { headers: {origin: 'https://untrusted.example'}, data: {} })).status()).toBe(403);
  expect((await request.get('/sw.js')).headers()['cache-control']).toContain('no-cache');
  const metrics=await (await request.get('/build-metrics.json')).json();
  const immutable=metrics.assets.find((a:any)=>a.path.startsWith('_app/immutable/')&&a.path.endsWith('.js'));
  expect((await request.get('/'+immutable.path)).headers()['cache-control']).toContain('immutable');
  expect((await (await request.get('/manifest.json')).json()).display).toBe('standalone');
  expect((await request.get('/icon.png')).ok()).toBeTruthy();
  await ready(page);
  await expect(page.locator('canvas, flutter-view, flt-glass-pane')).toHaveCount(0);
  const results = await new AxeBuilder({page}).withTags(['wcag2a','wcag2aa','wcag21aa']).analyze();
  expect(results.violations.map(v => ({id:v.id,description:v.description,nodes:v.nodes.map(n=>n.target)}))).toEqual([]);
  expect(errors).toEqual([]);
});

test('offline set survives browser page restart and synchronizes exactly once', async ({ page, context, request }) => {
  await monday(page); await offlineReady(page);
  const before = await (await request.get('/api/v1/sync')).json();
  const beforeCount = before.snapshot.set_entries.length;
  await context.setOffline(true);
  await page.getByRole('button', {name:/^Log set \d+$/}).first().click();
  await expect(page.getByRole('button', {name:/Edit saved set/}).first()).toBeVisible();
  await expect(page.locator('[data-sync-state="offline"]')).toContainText(/Offline · \d+/);
  const queued = await replica(page);
  expect(queued.outbox.some((q:any)=>q.body.type==='upsertSetEntry')).toBeTruthy();
  await page.close();
  const reopened = await context.newPage();
  await reopened.goto('/?w=0&d=0');
  await expect(reopened.locator('[data-sync-state="offline"]')).toContainText(/Offline · \d+/);
  await expect(reopened.getByRole('button',{name:/Edit saved set/}).first()).toBeVisible();
  expect((await replica(reopened)).outbox.map((q:any)=>q.id)).toEqual(queued.outbox.map((q:any)=>q.id));
  await context.setOffline(false);
  await expect(reopened.locator('[data-sync-state="synced"]')).toBeAttached({timeout:30_000});
  const after = await (await request.get('/api/v1/sync')).json();
  expect(after.snapshot.set_entries.length).toBe(beforeCount+1);
  await reopened.reload();
  await expect(reopened.locator('[data-sync-state="synced"]')).toBeAttached();
  expect((await (await request.get('/api/v1/sync')).json()).snapshot.set_entries.length).toBe(beforeCount+1);
});

test.describe('Network fault injection', () => {
  test.use({ serviceWorkers: 'block' });

  test('two tabs retain concurrent offline edits and recover a lost acknowledgement', async ({ page, context, request }) => {
    await ready(page); await monday(page);
    const other = await context.newPage(); await ready(other); await monday(other); await other.getByRole('button', {name:'Next day',exact:true}).click();
    const before = (await (await request.get('/api/v1/sync')).json()).snapshot.set_entries.length;
    await context.setOffline(true);
    await Promise.all([
      page.getByRole('button', {name:/^Log set \d+$/}).first().click(),
      other.getByRole('button', {name:/^Log set \d+$/}).first().click()
    ]);
    await expect.poll(async()=> (await replica(page)).outbox.filter((q:any)=>q.body.type==='upsertSetEntry').length).toBe(2);
    let intercepted = false;
    let lost = false;
    await context.route('**/api/v1/commands', async route => {
      if (intercepted) {
        await route.continue();
        return;
      }
      intercepted = true;
      const response = await route.fetch();
      expect(response.ok()).toBe(true);
      await route.abort('failed');
      lost = true;
    });
    await context.setOffline(false);
    await expect.poll(()=>lost).toBe(true);
    await page.reload();
    await expect(page.locator('[data-sync-state="synced"]')).toBeAttached({timeout:30_000});
    await expect(other.locator('[data-sync-state="synced"]')).toBeAttached({timeout:30_000});
    expect((await (await request.get('/api/v1/sync')).json()).snapshot.set_entries.length).toBe(before+2);
    expect((await replica(page)).outbox).toEqual([]);
  });
});

test.fixme('theme and native dialogs support keyboard focus', async ({page})=>{
  await ready(page);
  await page.getByRole('button',{name:'Open menu'}).click();
  await page.getByRole('link',{name:'Settings',exact:true}).click();
  await page.getByRole('button',{name:'About, backup and restore'}).click();
  await expect(page.getByRole('dialog',{name:'About StrengthGuru'})).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('dialog')).toHaveCount(0);
});

test('conflicting edits retain local data until explicitly discarded', async ({page,context,browser,baseURL,request})=>{
  await monday(page); await offlineReady(page);
  // Ensure this test works by itself as well as after the offline logging checks.
  if(!await page.getByRole('button',{name:/Edit saved set/}).count()) {
    await page.getByRole('button',{name:/^Log set \d+$/}).first().click();
    await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
  }
  const remote=await browser.newContext({baseURL});
  expect((await signIn(remote.request, baseURL!)).ok()).toBeTruthy();
  try {
    const other=await remote.newPage(); await ready(other); await monday(other);
    await context.setOffline(true);
    await page.getByRole('button',{name:/Edit saved set/}).first().click();
    await page.getByRole('spinbutton',{name:'Weight (kg)',exact:true}).fill('82.5');
    await page.getByRole('button',{name:/^Log set \d+$/}).first().click();
    await expect(page.locator('[data-sync-state="offline"]')).toContainText(/Offline · \d+/);
    await other.getByRole('button',{name:/Edit saved set/}).first().click();
    await other.getByRole('spinbutton',{name:'Weight (kg)',exact:true}).fill('90');
    await other.getByRole('button',{name:/^Log set \d+$/}).first().click();
    await expect.poll(async()=>{const s=await (await request.get('/api/v1/sync')).json();return s.snapshot.set_entries.some((e:any)=>e.weight===90);}).toBe(true);
    await context.setOffline(false);
    await expect(page.locator('[data-sync-state="conflict"]')).toBeVisible({timeout:30_000});
    const r=await replica(page);
    expect(r.outbox.some((q:any)=>q.state==='conflict' && q.body.payload.weight===82.5)).toBeTruthy();
    await page.locator('[data-sync-state="conflict"]').click();
    await expect(page.getByRole('heading',{name:'Sync',level:1})).toBeVisible();
    await expect(page.locator('main h1')).toHaveText('Sync');
    await page.getByRole('button',{name:'Keep other'}).first().click();
    await page.getByRole('button',{name:'Confirm',exact:true}).click();
    await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
    expect((await replica(page)).outbox).toEqual([]);
  } finally { await remote.close(); }
});

test('server restore preserves pending local operations for export and discard', async ({page,context,request,baseURL})=>{
  await monday(page); await offlineReady(page);
  const backup=await request.get('/api/v1/backups'); expect(backup.ok()).toBeTruthy();
  await context.setOffline(true);
  await page.getByRole('button',{name:/^Log set \d+$/}).first().click();
  await expect(page.locator('[data-sync-state="offline"]')).toContainText(/Offline · \d+/);
  const queued=await replica(page);
  const preview=await request.post('/api/v1/backups/inspect',{headers:{origin:baseURL!,'content-type':'application/vnd.sqlite3'},data:await backup.body()});
  expect(preview.ok()).toBeTruthy();
  const restored=await request.post('/api/v1/backups/restore',{headers:{origin:baseURL!},data:{token:(await preview.json()).token,confirmed:true,expectedEpoch:queued.epoch}});
  expect(restored.ok()).toBeTruthy();
  await context.setOffline(false);
  await expect(page.locator('[data-sync-state="conflict"],[data-sync-state="pending"],[data-sync-state="offline"]')).toBeVisible();
  await page.locator('[data-sync-state]').click();
  await expect(page.getByRole('heading',{name:'Sync',level:1})).toBeVisible();
  expect((await replica(page)).outbox.map((q:any)=>q.id)).toEqual(queued.outbox.map((q:any)=>q.id));
  const download=page.waitForEvent('download');
  await page.getByRole('button',{name:'Export pending',exact:true}).click();
  expect((await download).suggestedFilename()).toBe('strength-guru-pending.json');
});

test('capture populated desktop and mobile Session evidence',async({page,request},testInfo)=>{
  const snapshot=(await (await request.get('/api/v1/sync')).json()).snapshot;
  const meso=snapshot.mesocycles.find((m:any)=>m.is_active);
  await page.setViewportSize({width:1365,height:1000});
  await ready(page,`/?meso=${meso.id}&w=0&d=0`);
  await page.screenshot({path:testInfo.outputPath('desktop-session.png'),fullPage:true,scale:'css'});
  await page.setViewportSize({width:390,height:844});
  await ready(page,`/?meso=${meso.id}&w=0&d=0`);
  await page.screenshot({path:testInfo.outputPath('mobile-session.png'),fullPage:true,scale:'css'});
});

test('changing days keeps unsaved inputs per set and direct session URLs survive reload',async({page})=>{
  await ready(page,'/?w=7&d=0');
  const weight=page.getByRole('spinbutton',{name:'Weight (kg)',exact:true});
  const reps=page.getByRole('spinbutton',{name:'Reps',exact:true});
  await weight.fill('123.5');
  await reps.fill('47');
  await page.getByRole('button',{name:'Next day',exact:true}).click();
  await expect(page).toHaveURL(/w=7&d=1/);
  await expect(weight).not.toHaveValue('123.5');
  await expect(reps).not.toHaveValue('47');
  await page.getByRole('button',{name:'Previous day',exact:true}).click();
  await expect(weight).toHaveValue('123.5');
  await expect(reps).toHaveValue('47');
  const url=page.url();await page.reload();
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
  expect(page.url()).toBe(url);
});

test('home and legacy Today bookmarks preserve the selected set', async ({page, request}) => {
  const snapshot = (await (await request.get('/api/v1/sync')).json()).snapshot;
  const meso = snapshot.mesocycles.find((m: any) => m.is_active);
  const monday = snapshot.day_overrides.find((day: any) =>
    day.mesocycle_id === meso.id && day.week_idx === 0 && day.day_idx === 0);
  const slot = monday.exercise_ids_csv.split(',')[0];
  for (const path of [`/?meso=${meso.id}&w=0&d=0&set=${slot}:1`, `/today?meso=${meso.id}&week=0&day=0&slot=${slot}:1`, `/?meso=${meso.id}&week=0&day=0&slot=${slot}:1`]) {
    await ready(page, path);
    await expect(page).toHaveURL(url =>
      url.pathname === '/' && url.searchParams.get('w') === '0' && url.searchParams.get('d') === '0' && url.searchParams.get('set') === `${slot}:1`);
    await expect(page.getByRole('row').filter({has: page.getByRole('rowheader', {name: 'Set 2', exact: true})}).getByRole('spinbutton').first()).toBeVisible();
  }
});

test('day buttons are 44px targets and stop at the ends of the block', async ({page}) => {
  await ready(page, '/?w=0&d=0');
  const previous = page.getByRole('button', {name: 'Previous day', exact: true});
  const next = page.getByRole('button', {name: 'Next day', exact: true});
  await expect(previous).toBeDisabled();
  await expect(next).toBeEnabled();
  expect((await previous.boundingBox())!.height).toBeGreaterThanOrEqual(44);
  expect((await next.boundingBox())!.height).toBeGreaterThanOrEqual(44);
  await next.click();
  await expect(page).toHaveURL(/w=0&d=1/);
  await page.getByRole('button', {name: 'Open calendar', exact: true}).click();
  const weeks = page.getByRole('region', {name: /^Week \d+$/});
  await weeks.last().getByRole('button', {name: /^Sun/}).click();
  await expect(next).toBeDisabled();
  await expect(previous).toBeEnabled();
});

for (const colorScheme of ['light', 'dark'] as const) {
  test.fixme(`main screens meet automated WCAG checks in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(60_000);
    const violations: any[] = [];
    await page.addInitScript(theme => localStorage.setItem("sg-theme", theme), colorScheme);
    await page.emulateMedia({ colorScheme });
    for (const path of ['/', '/log', '/meso', '/generate', '/import']) {
      await ready(page, path);
      if (path === '/') await page.getByRole('button', { name: 'Monday', exact: true }).click();
      const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
      violations.push(...results.violations.map(v => ({
        path, id: v.id, nodes: v.nodes.map(n => ({ target: n.target, summary: n.failureSummary })),
      })));
    }
    expect(violations).toEqual([]);
  });
}

test.fixme('desktop header, history and mobile drawer share the session workspace', async ({page}) => {
  await page.setViewportSize({width: 1280, height: 900});
  await ready(page, '/today');
  const header = page.getByRole('banner');
  const navigation = header.getByRole('navigation', {name: 'Main navigation'});
  await expect(navigation.getByRole('link', {name: 'Today', exact: true})).toHaveAttribute('aria-current', 'page');
  await expect(header.getByRole('button', {name: 'Account'})).toBeVisible();
  await expect(header.getByRole('button', {name: 'Open navigation'})).toBeHidden();
  await page.getByRole('button', {name: 'Monday', exact: true}).click();
  await page.getByRole('button', {name: /^Log set \d+$/}).first().click();
  await expect(page.getByRole('button', {name: /Edit saved set/}).first()).toBeVisible();
  await page.getByRole('navigation').getByRole('link', {name: 'Log', exact: true}).click();
  const history = page.getByRole('table', {name: 'Logged sessions'});
  await history.getByRole('button').first().click();
  await expect(page).toHaveURL(/week=0&day=0/);
  await page.setViewportSize({width: 393, height: 852});
  await expect(navigation).toBeHidden();
  const menu = page.getByRole('button', {name: 'Open navigation'});
  await menu.click();
  await expect(page.getByRole('dialog', {name: 'Navigation'})).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(menu).toBeFocused();
});
