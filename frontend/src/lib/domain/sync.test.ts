import { describe, expect, it } from "vitest";
import { describeOp, opTime, syncDetail } from "./sync";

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

describe("syncDetail", () => {
  const clean = { conflicts: [], connected: true, pending: 0 };
  const t = 1_000_000;
  it("puts conflicts first, even right after a sync", () => {
    expect(syncDetail({ ...clean, conflicts: [{}], pending: 1 }, t, t)).toBe("1 to review");
  });
  it("then offline, then pending", () => {
    expect(syncDetail({ ...clean, connected: false, pending: 2 }, t, t)).toBe("Offline · 2");
    expect(syncDetail({ ...clean, connected: false }, t, t)).toBe("Offline");
    expect(syncDetail({ ...clean, pending: 3 }, t, t)).toBe("3 pending");
  });
  it("shows the last sync only when nothing waits", () => {
    expect(syncDetail(clean, t, t + 30_000)).toBe("synced just now");
    expect(syncDetail(clean, t, t + 5 * 60_000)).toBe("synced 5 min ago");
    expect(syncDetail(clean, undefined, t)).toBe("synced");
  });
});
