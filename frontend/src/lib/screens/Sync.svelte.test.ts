// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from "vitest";
import { flushSync, mount, tick, unmount } from "svelte";
import { writable } from "svelte/store";
import Sync from "./Sync.svelte";

HTMLDialogElement.prototype.showModal ??= function (this: HTMLDialogElement) { this.setAttribute("open", ""); };
HTMLDialogElement.prototype.close ??= function (this: HTMLDialogElement) { this.removeAttribute("open"); };

let cmp: ReturnType<typeof mount> | undefined;
afterEach(() => {
  if (cmp) unmount(cmp);
  cmp = undefined;
  document.body.innerHTML = "";
});

async function setup(pending: number, ready = true) {
  const applyUpdate = vi.fn();
  const training = Object.assign(
    writable({ connected: true, pending, conflicts: [] as unknown[], tables: { exercises: [] } }),
    { exportPending: async () => "[]", sync: async () => {}, keepLocal: async () => {}, discard: async () => {} },
  );
  cmp = mount(Sync, {
    target: document.body,
    context: new Map([
      ["sg-app", { training, run: async (f: () => Promise<unknown>) => (await f(), true), updateReady: writable(ready), applyUpdate }],
    ]),
  });
  flushSync();
  await tick();
  const btn = (t: string) =>
    [...document.querySelectorAll("button")].find((b) => b.textContent?.trim() === t) as HTMLButtonElement;
  return { applyUpdate, btn };
}

describe("Sync apply update", () => {
  it("applies directly when nothing is pending", async () => {
    const { applyUpdate, btn } = await setup(0);
    btn("Apply app update").click();
    expect(applyUpdate).toHaveBeenCalledOnce();
  });
  it("confirms first when changes are pending", async () => {
    const { applyUpdate, btn } = await setup(2);
    btn("Apply app update").click();
    flushSync();
    expect(applyUpdate).not.toHaveBeenCalled();
    expect(document.body.textContent).toContain("Sync or export and resolve pending changes");
    btn("Apply update").click();
    expect(applyUpdate).toHaveBeenCalledOnce();
  });
  it("hides the button when no update is ready", async () => {
    const { btn } = await setup(0, false);
    expect(btn("Apply app update")).toBeUndefined();
  });
});
