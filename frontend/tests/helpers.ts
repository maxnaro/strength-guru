import { expect, type APIRequestContext, type Page } from '@playwright/test';
/**
 * Opens a path and waits until the first sync of this page load has finished.
 * "synced" needs `connected`, which the store sets only after a completed push and pull,
 * so a cached replica alone cannot satisfy it. It also means nothing is pending.
 */
export async function ready(page: Page, path = '/') {
  await page.goto(path);
  await expect(page.locator('[data-sync-state="synced"]')).toBeAttached();
  await expect(page.locator('main h1').first()).toBeVisible();
}
export async function offlineReady(page: Page) {
  await expect.poll(() => page.evaluate(() => Boolean(navigator.serviceWorker.controller)), {
    message: 'Wait for the service worker to control the page',
  }).toBe(true);
}
export async function monday(page: Page) {
  await page.goto('/?w=0&d=0');
  await expect(page.locator('main h1').first()).toContainText('Mon');
}
export async function replica(page: Page): Promise<any> {
  return page.evaluate(() => new Promise((resolve, reject) => {
    // Opening the existing version avoids changing storage while observing it.
    const session = JSON.parse(localStorage.getItem('strength-guru-account-session')!);
    const key = `account:${session.session.accountId}`;
    const request = indexedDB.open('strength-guru-replica');
    request.onsuccess = () => {
      const db = request.result;
      const split = db.objectStoreNames.contains('canonical');
      const tx = db.transaction(split ? ['replica', 'canonical'] : ['replica'], 'readonly');
      const meta = tx.objectStore('replica').get(key);
      const tables = split ? tx.objectStore('canonical').get(key) : undefined;
      tx.oncomplete = () => { resolve(split ? { ...meta.result, tables: tables!.result } : meta.result); db.close(); };
      tx.onabort = tx.onerror = () => { reject(tx.error); db.close(); };
    };
    request.onerror = () => reject(request.error);
  }));
}

/** Restores the seeded demo program on the server, for specs that edit or log. */
export async function reseed(request: APIRequestContext, baseURL: string) {
  const state = await (await request.get('/api/v1/sync')).json();
  const program = state.revisions.find((r: any) => r.resource === 'program')?.revision || 0;
  const reset = await request.post('/api/v1/commands', {
    headers: { origin: new URL(baseURL).origin },
    data: { operationId: crypto.randomUUID(), epoch: state.epoch, type: 'forceReseed', payload: {}, expectedRevision: program },
  });
  expect(reset.ok(), await reset.text()).toBeTruthy();
}
