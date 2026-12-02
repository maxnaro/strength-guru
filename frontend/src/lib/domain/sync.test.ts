import { describe, expect, it } from "vitest";
import { describeOp, opTime } from "./sync";

describe("describeOp", () => {
  const ex = [{ id: "e1", name: "Zercher Squat" }];
  it("names a set with load", () => {
    expect(
      describeOp({ id: "a", body: { type: "upsertSetEntry", payload: { exerciseId: "e1", weight: 100, reps: 8 } } }, ex),
    ).toBe("Set · Zercher Squat 100×8");
  });
  it("humanises other types", () => {
    expect(describeOp({ id: "a", body: { type: "createMesocycle" } })).toBe("Create Mesocycle");
    expect(describeOp({ id: "a", body: { type: "deleteSetEntry" } })).toBe("Delete set");
  });
  it("reads the time or returns empty", () => {
    expect(opTime({ id: "a", body: { payload: {} } })).toBe("");
    expect(opTime({ id: "a", body: { payload: { loggedAt: "2026-01-02T03:04:00Z" } } })).not.toBe("");
  });
});
