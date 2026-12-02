// @vitest-environment jsdom
import { afterEach, expect, it } from "vitest";
import { flushSync, mount, unmount } from "svelte";
import { writable } from "svelte/store";
import ScreenHeader from "./ScreenHeader.svelte";

let cmp: ReturnType<typeof mount> | undefined;
afterEach(() => {
  if (cmp) unmount(cmp);
  cmp = undefined;
  document.body.innerHTML = "";
});

it("shows one sync indicator beside the title", () => {
  cmp = mount(ScreenHeader, {
    target: document.body,
    props: { title: "Sync" },
    context: new Map([["sg-app", { training: writable({ connected: true, pending: 0, conflicts: [] }) }]]),
  });
  flushSync();
  expect(document.querySelector("h1")?.textContent).toBe("Sync");
  expect(document.querySelectorAll("a[data-sync-state]")).toHaveLength(1);
});
