import { test, signIn } from './fixtures';
import { expect, type Locator } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { ready, monday, offlineReady, replica } from './helpers';

test('real API, direct URLs, semantic controls and missing assets', async ({ page, request }) => {
  const errors: string[] = [];
  page.on('pageerror', e => errors.push(e.message));
  for (const path of ['/', '/plans', '/history', '/settings', '/new', '/sync']) {
    await ready(page, path);
    await expect(page.locator('main h1').first()).toBeVisible();
  }
  expect((await request.get('/missing-file.js')).status()).toBe(404);
  expect((await request.get('/api/v1/unknown')).status()).toBe(404);
  expect((await request.post('/api/v1/commands', { headers: {origin: 'https://untrusted.example'}, data: {} })).status()).toBe(403);
  expect((await request.get('/sw.js')).headers()['cache-control']).toContain('no-cache');
  const metrics=await (await request.get('/build-metrics.json')).json();
  const immutable=metrics.assets.find((a:any)=>a.path.startsWith('_app/immutable/')&&a.path.endsWith('.js'));
  expect((await request.get('/'+immutable.path)).headers()['cache-control']).toContain('immutable');
  expect((await (await request.get('/manifest.json')).json()).display).toBe('standalone');
  expect((await request.get('/logo.svg')).ok()).toBeTruthy();
  expect((await request.get('/apple-touch-icon.png')).ok()).toBeTruthy();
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

test('theme and native dialogs support keyboard focus', async ({page})=>{
  await ready(page);
  await page.getByRole('button',{name:'Open menu'}).click();
  await page.getByRole('link',{name:/^Settings/}).click();
  const theme=page.getByRole('button',{name:/^Theme/});
  await theme.focus();
  await page.keyboard.press('Enter');
  await expect(page.getByRole('radio',{name:'Auto'})).toBeVisible();
  await page.getByRole('button',{name:/^Wipe all data/}).focus();
  await page.keyboard.press('Enter');
  await expect(page.getByRole('dialog',{name:'Wipe all data?'})).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(page.getByRole('button',{name:/^Wipe all data/})).toBeFocused();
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
  test(`main screens meet automated WCAG checks in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(120_000);
    const violations: any[] = [];
    await page.addInitScript(theme => localStorage.setItem("sg-theme", theme), colorScheme);
    await page.emulateMedia({ colorScheme });
    const scan = async (label: string) => {
      const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa']).analyze();
      violations.push(...results.violations.map(v => ({
        path: label, id: v.id, nodes: v.nodes.map(n => ({ target: n.target, summary: n.failureSummary })),
      })));
    };
    for (const path of ['/', '/new', '/new/describe', '/new/import', '/plan', '/plans', '/history', '/sync', '/settings', '/settings/invitations']) {
      await ready(page, path);
      await scan(path);
    }
    // Swap and guide for a real slot, reached the way people reach them. Detail history is covered in history.spec.ts.
    await ready(page, '/?w=0&d=0');
    await page.getByRole('button', { name: 'Swap', exact: true }).click();
    await expect(page.getByRole('list', { name: 'Exercises' })).toBeVisible();
    await scan('/swap');
    await ready(page, '/?w=0&d=0');
    await page.getByRole('button', { name: 'Guide', exact: true }).click();
    await expect(page).toHaveURL(/\/guide\?/);
    await expect(page.locator('main h1').first()).toBeVisible();
    await scan('/guide');
    // Open dialogs.
    await ready(page, '/?w=0&d=0');
    await page.getByRole('button', { name: 'Open menu' }).click();
    await expect(page.getByRole('navigation', { name: 'Menu' })).toBeVisible();
    await scan('/ with menu open');
    await page.keyboard.press('Escape');
    await ready(page, '/settings');
    await page.getByRole('button', { name: /^Wipe all data/ }).click();
    await expect(page.getByRole('dialog', { name: 'Wipe all data?' })).toBeVisible();
    await scan('/settings with confirm open');
    await page.getByRole('button', { name: 'Cancel' }).click();
    expect(violations).toEqual([]);
  });
}

test('interactive controls on Session and Plan are at least 44px', async ({ page }) => {
  const short: string[] = [];
  const check = async (label: string, loc: Locator, square = false) => {
    const n = await loc.count();
    if (n === 0) short.push(`${label}: none found`);
    for (let i = 0; i < n; i++) {
      const el = loc.nth(i);
      if (!(await el.isVisible())) continue;
      // Centre it so points just outside the box are inside the viewport (elementFromPoint returns null off-screen).
      await el.evaluate(b => b.scrollIntoView({ block: 'center' }));
      const box = (await el.boundingBox())!;
      if (await el.evaluate(b => b.matches('button.secondary'))) {
        // B5 buttons are 40px tall; an ::after extends the hit area by about 4px each side. Hit-test just outside the box
        // so a clipped, covered or pointer-events:none pseudo-element (or a neighbour stealing the area) fails.
        const cx = box.x + box.width / 2;
        for (const y of [box.y - 2, box.y + box.height + 2]) {
          const owned = await el.evaluate((b, [px, py]) => b.contains(document.elementFromPoint(px, py)), [cx, y]);
          if (!owned) short.push(`${label}[${i}] ${(await el.textContent())?.trim().slice(0, 20)} hit area missing at y=${Math.round(y)}`);
        }
        continue;
      }
      if (box.height < 43.5 || (square && box.width < 43.5)) short.push(`${label}[${i}] ${(await el.textContent())?.trim().slice(0, 20)} ${Math.round(box.width)}x${Math.round(box.height)}`);
    }
  };
  await ready(page, '/?w=0&d=0');
  await check('set input', page.getByRole('spinbutton'));
  await check('Log', page.getByRole('button', { name: /^Log set \d+$/ }));
  await check('previous day', page.getByRole('button', { name: 'Previous day' }), true);
  await check('next day', page.getByRole('button', { name: 'Next day' }), true);
  await check('menu', page.getByRole('button', { name: 'Open menu' }), true);
  await check('calendar toggle', page.getByRole('button', { name: 'Open calendar' }));
  await check('sync indicator', page.locator('a[data-sync-state]'));
  await ready(page, '/plan');
  const row = page.getByRole('list', { name: 'Exercises' }).locator('button[aria-expanded]').nth(1);
  await row.click();
  await expect(row).toHaveAttribute('aria-expanded', 'true');
  await check('plan inputs', page.locator('main input:not([type=hidden]), main select'));
  await check('plan buttons', page.locator('main button'));
  expect(short).toEqual([]);
});

test.describe('Desktop layout', () => {
  test.use({ viewport: { width: 1280, height: 800 }, isMobile: false, hasTouch: false });

  test('desktop top bar replaces the menu and the session stays in a centred 640px column', async ({ page }) => {
    await ready(page, '/?w=0&d=0');
    const bar = page.getByRole('banner');
    const nav = bar.getByRole('navigation', { name: 'Main' });
    for (const name of ['New plan', 'Edit plan', 'Plans', 'History', 'Settings'])
      await expect(nav.getByRole('link', { name, exact: true })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Open menu' })).toBeHidden();
    const column = (await page.locator('main').first().boundingBox())!;
    expect(column.width).toBeLessThanOrEqual(640);
    expect(Math.abs(column.x + column.width / 2 - 640)).toBeLessThanOrEqual(2);
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBeTruthy();
    await nav.getByRole('link', { name: 'History', exact: true }).click();
    await expect(page).toHaveURL(/\/history$/);
    await expect(bar).toBeVisible();
    // Narrowing the window swaps the bar back for the menu button.
    await page.setViewportSize({ width: 393, height: 852 });
    await ready(page, '/?w=0&d=0');
    await expect(nav).toBeHidden();
    const menu = page.getByRole('button', { name: 'Open menu' });
    await menu.click();
    await expect(page.getByRole('navigation', { name: 'Menu' })).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(menu).toBeFocused();
  });
});
