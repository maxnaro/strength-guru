import { expect, type APIRequestContext, type Page } from '@playwright/test';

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

export async function enableFlutterSemantics(page: Page) {
  await expect(page.locator('flutter-view')).toBeAttached();
  await page.locator('flt-semantics-placeholder, flt-semantics').first().waitFor({
    state: 'attached',
  });
  const placeholder = page.locator('flt-semantics-placeholder');
  if (await placeholder.count()) {
    await placeholder.evaluate(element => (element as HTMLElement).click());
  }
}
