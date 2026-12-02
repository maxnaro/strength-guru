// @vitest-environment jsdom
import { afterEach, describe, expect, it } from "vitest";
import { flushSync, mount, unmount } from "svelte";
import { writable } from "svelte/store";
import SyncIndicator from "./SyncIndicator.svelte";

let cmp: ReturnType<typeof mount> | undefined;
afterEach(() => {
  if (cmp) unmount(cmp);
  cmp = undefined;
  document.body.innerHTML = "";
});

function setup(state: { connected: boolean; pending: number; conflicts: unknown[] }) {
  const store = writable(state);
  cmp = mount(SyncIndicator, {
    target: document.body,
    context: new Map([["sg-app", { training: store }]]),
  });
  flushSync();
  const el = () => document.querySelector<HTMLAnchorElement>("a[data-sync-state]")!;
  return { store, el };
}

describe("SyncIndicator", () => {
  it("is quiet when synced", () => {
    const { el } = setup({ connected: true, pending: 0, conflicts: [] });
    expect(el().dataset.syncState).toBe("synced");
    expect(el().getAttribute("href")).toBe("/sync");
    expect(el().querySelector(".sr-only")?.textContent).toBe("Synced");
    expect(el().querySelector(".visible")).toBeNull();
  });
  it("shows pending count while connected", () => {
    const { el } = setup({ connected: true, pending: 2, conflicts: [] });
    expect(el().dataset.syncState).toBe("pending");
    expect(el().textContent).toContain("2 pending");
  });
  it("shows offline with pending count", () => {
    const { el } = setup({ connected: false, pending: 2, conflicts: [] });
    expect(el().dataset.syncState).toBe("offline");
    expect(el().textContent).toContain("Offline · 2");
  });
  it("shows plain offline", () => {
    const { el } = setup({ connected: false, pending: 0, conflicts: [] });
    expect(el().dataset.syncState).toBe("offline");
    expect(el().textContent?.trim()).toBe("Offline");
  });
  it("conflicts win and update live", () => {
    const { el, store } = setup({ connected: false, pending: 2, conflicts: [{}] });
    expect(el().dataset.syncState).toBe("conflict");
    expect(el().textContent).toContain("1 to review");
    store.set({ connected: true, pending: 0, conflicts: [] });
    flushSync();
    expect(el().dataset.syncState).toBe("synced");
  });
});
