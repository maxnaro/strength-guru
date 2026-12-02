import { describe, expect, it, vi } from "vitest";
import { get } from "svelte/store";
import type { Training } from "$lib/data";
import { createJobs } from "./jobs";

const setup = () => {
  const command = vi.fn(async () => ({}));
  const jobs = createJobs({ training: { command } as unknown as Training });
  return { jobs, command };
};

describe("createJobs", () => {
  it("keeps the same review object and discards it", () => {
    const { jobs } = setup();
    const review = { name: "Plan", days: [] };
    jobs.saveReview(review);
    expect(get(jobs.state).review).toBe(review);
    jobs.discard();
    expect(get(jobs.state).review).toBeNull();
  });

  it("imports the review with day indices and clears it", async () => {
    const { jobs, command } = setup();
    const review = { name: "Plan", days: [{ label: "A" }, { label: "B" }] };
    jobs.saveReview(review);
    await jobs.importReview();
    expect(command).toHaveBeenCalledWith("importMesoFromPlan", {
      data: { name: "Plan", days: [{ label: "A", dayIdx: 0 }, { label: "B", dayIdx: 1 }] },
    });
    expect(get(jobs.state).review).toBeNull();
  });

  it("keeps the review when the import fails", async () => {
    const { jobs, command } = setup();
    command.mockRejectedValueOnce(new Error("offline"));
    jobs.saveReview({ name: "Plan", days: [] });
    await expect(jobs.importReview()).rejects.toThrow("offline");
    expect(get(jobs.state).review).not.toBeNull();
  });

  it("rejects job methods until they are implemented", async () => {
    const { jobs } = setup();
    await expect(jobs.fix({}, [])).rejects.toThrow(/not available yet/);
  });
});
