// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from "vitest";
import { flushSync, mount, unmount } from "svelte";
import NameDialog from "./NameDialog.svelte";

let cmp: ReturnType<typeof mount> | undefined;

function setup(value = "Plan") {
  const onsave = vi.fn();
  const oncancel = vi.fn();
  HTMLDialogElement.prototype.showModal ||= function (this: HTMLDialogElement) { this.setAttribute("open", ""); };
  HTMLDialogElement.prototype.close ||= function (this: HTMLDialogElement) { this.removeAttribute("open"); };
  cmp = mount(NameDialog, { target: document.body, props: { open: true, title: "Rename", value, onsave, oncancel } });
  flushSync();
  const input = document.querySelector("input")!;
  const button = (name: string) =>
    [...document.querySelectorAll("button")].find((b) => b.textContent?.trim() === name)!;
  return { onsave, oncancel, input, button };
}

describe("NameDialog", () => {
  afterEach(() => { if (cmp) unmount(cmp); cmp = undefined; document.body.innerHTML = ""; });

  it("saves the trimmed value", () => {
    const { onsave, input, button } = setup();
    input.value = "  New name  ";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    flushSync();
    button("Save").click();
    expect(onsave).toHaveBeenCalledWith("New name");
  });

  it("blocks an empty name", () => {
    const { onsave, input, button } = setup();
    input.value = "   ";
    input.dispatchEvent(new Event("input", { bubbles: true }));
    flushSync();
    expect(button("Save").disabled).toBe(true);
    button("Save").click();
    expect(onsave).not.toHaveBeenCalled();
  });

  it("cancel calls oncancel", () => {
    const { oncancel, onsave, button } = setup();
    button("Cancel").click();
    expect(oncancel).toHaveBeenCalled();
    expect(onsave).not.toHaveBeenCalled();
  });
});
