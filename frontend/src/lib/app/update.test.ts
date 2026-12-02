// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from "vitest";
import { get } from "svelte/store";
import { createServiceWorkerUpdates } from "./update";

function fakeWorker(waiting: unknown = null) {
  const listeners: Record<string, () => void> = {};
  const reg: any = {
    waiting,
    installing: null,
    addEventListener: (n: string, f: () => void) => (listeners[n] = f),
  };
  return { reg, listeners };
}
function install(reg: any) {
  const sw: any = {
    register: vi.fn().mockResolvedValue(reg),
    getRegistration: vi.fn().mockResolvedValue(reg),
    addEventListener: vi.fn(),
  };
  Object.defineProperty(navigator, "serviceWorker", { value: sw, configurable: true });
  return sw;
}
const tick = () => new Promise((r) => setTimeout(r));
afterEach(() => vi.restoreAllMocks());

describe("service worker updates", () => {
  it("is ready when a worker is already waiting", async () => {
    install(fakeWorker({ postMessage: vi.fn() }).reg);
    const u = createServiceWorkerUpdates();
    u.start();
    await tick();
    expect(get(u.updateReady)).toBe(true);
  });
  it("becomes ready when an installing worker finishes", async () => {
    const { reg, listeners } = fakeWorker();
    install(reg);
    const u = createServiceWorkerUpdates();
    u.start();
    await tick();
    expect(get(u.updateReady)).toBe(false);
    let state: () => void = () => {};
    reg.installing = { addEventListener: (_: string, f: () => void) => (state = f) };
    listeners.updatefound();
    reg.waiting = {};
    state();
    expect(get(u.updateReady)).toBe(true);
  });
  it("applyUpdate activates the waiting worker and reloads on controllerchange", async () => {
    const postMessage = vi.fn();
    const sw = install(fakeWorker({ postMessage }).reg);
    const u = createServiceWorkerUpdates();
    await u.applyUpdate();
    expect(postMessage).toHaveBeenCalledWith("activate");
    expect(sw.addEventListener).toHaveBeenCalledWith("controllerchange", expect.any(Function), { once: true });
  });
});
