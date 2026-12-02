// @vitest-environment jsdom
import { afterEach, describe, expect, it } from "vitest";
import { flushSync, mount, unmount } from "svelte";
import Spark from "./Spark.svelte";

let cmp: ReturnType<typeof mount> | undefined;
afterEach(() => { if (cmp) unmount(cmp); cmp = undefined; document.body.innerHTML = ""; });

describe("Spark", () => {
  it("draws one bar per value, scaled to the largest, with pale indices marked", () => {
    cmp = mount(Spark, { target: document.body, props: { values: [2, 4, 0], pale: [1] } });
    flushSync();
    const bars = [...document.querySelectorAll("rect")];
    expect(bars).toHaveLength(3);
    expect(bars.map((b) => b.getAttribute("x"))).toEqual(["0", "11", "22"]);
    expect(bars.map((b) => Number(b.getAttribute("height")))).toEqual([11, 22, 1]);
    expect(bars.map((b) => b.classList.contains("pale"))).toEqual([false, true, false]);
    expect(document.querySelector("svg")!.getAttribute("height")).toBe("22");
    expect(document.querySelector("svg")!.getAttribute("aria-hidden")).toBe("true");
  });
});
