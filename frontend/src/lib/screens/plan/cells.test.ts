import { describe, expect, it } from "vitest";
import { cell, edit, parseList, show } from "./cells";

describe("plan table cells", () => {
  it("shows one value when sets match and a list otherwise", () => {
    expect(show([10, 10, 10])).toBe("10");
    expect(show([6, 12, 12])).toBe("6,12,12");
    expect(show([])).toBe("");
    expect(cell({ reps: [8, 8], rir: [2, 1] }, "sets")).toBe("2");
    expect(cell({ reps: [8, 8], rir: [2, 1] }, "rir")).toBe("2,1");
  });

  it("parses whole-number lists and rejects anything else", () => {
    expect(parseList(" 6, 12 12.10 ")).toEqual([6, 12, 12, 10]);
    expect(parseList("")).toBeNull();
    expect(parseList("8.5")).toEqual([8, 5]);
    expect(parseList("-1")).toBeNull();
    expect(parseList("abc")).toBeNull();
    expect(parseList("100")).toBeNull();
  });

  it("resizes both lists when the set count changes", () => {
    const t = { reps: [6, 12], rir: [2, 1] };
    expect(edit(t, "sets", "4")).toEqual({ reps: [6, 12, 12, 12], rir: [2, 1, 1, 1] });
    expect(edit(t, "sets", "1")).toEqual({ reps: [6], rir: [2] });
    expect(edit(t, "sets", "0")).toBeNull();
    expect(edit(t, "sets", "2,3")).toBeNull();
    expect(edit({ reps: [], rir: [] }, "sets", "2")).toEqual({ reps: [8, 8], rir: [2, 2] });
  });

  it("applies a single value to every set and a list per set", () => {
    const t = { reps: [6, 12, 12], rir: [2, 2, 2] };
    expect(edit(t, "reps", "11")).toEqual({ reps: [11, 11, 11], rir: [2, 2, 2] });
    expect(edit(t, "rir", "1")).toEqual({ reps: [6, 12, 12], rir: [1, 1, 1] });
    expect(edit(t, "reps", "5,8")).toEqual({ reps: [5, 8], rir: [2, 2] });
    expect(edit(t, "rir", "3,2,1,0")).toEqual({ reps: [6, 12, 12, 12], rir: [3, 2, 1, 0] });
    expect(edit({ reps: [], rir: [] }, "reps", "10")).toEqual({ reps: [10], rir: [2] });
    expect(edit(t, "reps", "x")).toBeNull();
  });
});
