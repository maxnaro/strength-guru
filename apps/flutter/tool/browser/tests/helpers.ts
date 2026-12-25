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

const weekdays = { Mon: 'Monday', Tue: 'Tuesday' };

export const anyDay = /^WEEK \d+ · |^[A-Z][a-z]{2} · Week \d+/;

export const dayName = (day: keyof typeof weekdays, week: number) =>
  new RegExp(`^WEEK ${week} · ${weekdays[day]}|^${day} · Week ${week}(?!\\d)`);

export const firstSavedSet = /^Set 1 saved|^Set 1, /;

export async function expectSynced(page: Page) {
  if (page.viewportSize()!.width >= 900) {
    await expect(page.getByRole('button', { name: 'Synced', exact: true })).toBeAttached();
    return;
  }
  await expect(page.getByRole('button', { name: anyDay }).first()).toBeAttached();
  await expect(page.getByRole('button', { name: /^(Offline|\d+ pending|\d+ conflicts?)$/ })).toHaveCount(0);
}
