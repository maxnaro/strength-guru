// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from "vitest";
import { flushSync, mount, unmount } from "svelte";
import { writable } from "svelte/store";
import { DraftEditor } from "$lib/domain/plan-adapters";
import PlanEditor from "./PlanEditor.svelte";

let cmp: ReturnType<typeof mount> | undefined;
afterEach(() => { if (cmp) unmount(cmp); cmp = undefined; document.body.innerHTML = ""; });

const review = () => ({
  name: "Draft block",
  numWeeks: 3,
  deloadWeeks: [2],
  days: [
    { label: "Push", exercises: [{ name: "Bench", muscleGroup: "chest", weekTargets: [0, 1, 2].map((w) => ({ weekIdx: w, reps: [8, 8], rir: [2, 2] })) }] },
    { label: "Rest", exercises: [] },
  ],
});

function setup() {
  HTMLDialogElement.prototype.showModal ||= function (this: HTMLDialogElement) { this.setAttribute("open", ""); };
  HTMLDialogElement.prototype.close ||= function (this: HTMLDialogElement) { this.removeAttribute("open"); };
  const store = writable({ tables: { exercises: [] }, pending: 0, connected: true, conflicts: [] });
  const training = { subscribe: store.subscribe, command: vi.fn() };
  const run = async (fn: () => Promise<unknown>) => { try { await fn(); return true; } catch { return false; } };
  const draft = review();
  const onChange = vi.fn();
  const editor = new DraftEditor(draft, onChange);
  const onstart = vi.fn(), ondiscard = vi.fn(), onfix = vi.fn();
  cmp = mount(PlanEditor, {
    target: document.body,
    props: { editor, mode: "review", warnings: [{ message: "Low back volume." }], onstart, ondiscard, onfix },
    context: new Map([["sg-app", { training, run }]]),
  });
  flushSync();
  const button = (name: string) =>
    [...document.querySelectorAll("button")].find((b) => (b.getAttribute("aria-label") ?? b.textContent?.trim()) === name)!;
  return { draft, onChange, onstart, ondiscard, onfix, button };
}

describe("PlanEditor in review mode", () => {
  it("shows the draft, warnings and the review actions", () => {
    const { button, onstart, ondiscard, onfix } = setup();
    expect(document.querySelector("h1")!.textContent).toBe("Review plan");
    expect(document.body.textContent).toContain("3 weeks · 1 day · 1 exercise · W3 deload");
    expect(document.body.textContent).toContain("1 warning");
    button("View").click();
    flushSync();
    button("Fix: Low back volume.").click();
    expect(onfix).toHaveBeenCalledWith([{ message: "Low back volume." }]);
    button("Discard").click();
    button("Start plan").click();
    expect(ondiscard).toHaveBeenCalled();
    expect(onstart).toHaveBeenCalled();
  });

  it("edits the draft in place without an overwrite prompt", async () => {
    const { button, draft, onChange } = setup();
    button("Bench").click();
    flushSync();
    const cell = document.querySelector<HTMLInputElement>('input[aria-label="Week 2 reps"]')!;
    cell.value = "10";
    cell.dispatchEvent(new Event("change", { bubbles: true }));
    await vi.waitFor(() => expect(draft.days[0].exercises[0].weekTargets[1].reps).toEqual([10, 10]));
    expect(onChange).toHaveBeenCalledWith(draft);
    document.querySelector<HTMLInputElement>('input[aria-label="Week 2 reps"]')!.dispatchEvent(new Event("focus"));
    flushSync();
    button("Fill down").click();
    await vi.waitFor(() => expect(draft.days[0].exercises[0].weekTargets[2].reps).toEqual([10, 10]));
    expect(document.querySelector("dialog[open]")).toBeNull();
    await vi.waitFor(() => expect(document.querySelector<HTMLInputElement>('input[aria-label="Week 3 reps"]')!.value).toBe("10"));
  });
});
