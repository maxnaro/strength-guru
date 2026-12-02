import { describe, expect, it } from "vitest";
import { legacySessionQuery, legacyTarget } from "./legacy";

describe("legacy session routes", () => {
  it("maps week, day and slot and keeps other params", () => {
    expect(legacyTarget(new URL("http://x/log?meso=m1&week=2&day=3&slot=s:1"))).toBe(
      "/?meso=m1&w=2&d=3&set=s%3A1",
    );
  });
  it("lands on the root without params", () => {
    expect(legacyTarget(new URL("http://x/today"))).toBe("/");
  });
  it("ignores queries that need no mapping", () => {
    expect(legacySessionQuery(new URLSearchParams("w=1&d=2"))).toBeNull();
  });
});
