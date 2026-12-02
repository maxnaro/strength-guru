// @vitest-environment jsdom
import { afterEach, describe, expect, it } from "vitest";
import { flushSync, mount, unmount } from "svelte";
import Chart from "./Chart.svelte";

// jsdom has no ResizeObserver (bind:clientWidth); the chart then uses its 300 px fallback width.
globalThis.ResizeObserver ??= class { observe() {} unobserve() {} disconnect() {} } as any;

let cmp: ReturnType<typeof mount> | undefined;
afterEach(() => { if (cmp) unmount(cmp); cmp = undefined; document.body.innerHTML = ""; });
const d = (day: number) => new Date(2026, 10, day, 12);

describe("Chart", () => {
  it("says so when there are no points", () => {
    cmp = mount(Chart, { target: document.body, props: { points: [], kind: "line", height: 120, label: "e1RM" } });
    flushSync();
    expect(document.body.textContent).toContain("No data in range");
    expect(document.querySelector("svg")).toBeNull();
  });

  it("summarises the series in its aria-label", () => {
    const points = [{ x: d(3), y: 100, deload: false }, { x: d(10), y: 105, deload: false }];
    cmp = mount(Chart, { target: document.body, props: { points, kind: "line", height: 120, label: "e1RM", unit: "kg" } });
    flushSync();
    const svg = document.querySelector('svg[role="img"]')!;
    expect(svg.getAttribute("aria-label")).toMatch(/^e1RM from .*2026 to .*2026, now 105 kg$/);
    expect(document.querySelectorAll("rect.mark")).toHaveLength(1);
  });

  it("starts bars at zero and marks deload bars", () => {
    const points = [{ x: d(3), y: 40, deload: false }, { x: d(10), y: 20, deload: true }];
    cmp = mount(Chart, { target: document.body, props: { points, kind: "bar", height: 120, label: "Volume" } });
    flushSync();
    const bars = [...document.querySelectorAll<SVGRectElement>("rect.bar")];
    const baseline = 10 + (120 - 10 - 20); // top pad + plot height
    for (const b of bars) expect(Number(b.getAttribute("y")) + Number(b.getAttribute("height"))).toBeCloseTo(baseline);
    expect(Number(bars[0].getAttribute("height"))).toBeCloseTo(90);
    expect(Number(bars[1].getAttribute("height"))).toBeCloseTo(45);
    expect(bars.map((b) => b.classList.contains("pale"))).toEqual([false, true]);
  });

  it("moves the tooltip with the arrow keys and names deloads", () => {
    const points = [{ x: d(3), y: 40, deload: false }, { x: d(10), y: 20, deload: true }];
    cmp = mount(Chart, { target: document.body, props: { points, kind: "bar", height: 120, label: "Volume", unit: "kg" } });
    flushSync();
    const svg = document.querySelector("svg")!;
    svg.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    flushSync();
    expect(document.querySelector(".tip")!.textContent).toMatch(/20 kg · deload$/);
    svg.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowLeft", bubbles: true }));
    flushSync();
    expect(document.querySelector(".tip")!.textContent).toMatch(/40 kg$/);
  });
});
