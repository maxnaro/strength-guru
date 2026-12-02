import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { get, readable, writable } from "svelte/store";
import type { Training } from "$lib/data";
import { createJobs, decodeCsv, generateInput, type JobsContext } from "./jobs";

const plan = { name: "AI plan", numWeeks: 2, days: [{ label: "Upper", exercises: [] }], advisories: [{ message: "Add back work." }] };

function memoryStorage() {
  const m = new Map<string, string>();
  return { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v), m };
}

function setup(opts: { ai?: boolean; path?: string; jobs?: (path: string, method?: string, body?: any) => any } = {}) {
  const command = vi.fn(async (..._: any[]) => ({}));
  const store = writable<any>({ epoch: "e1", tables: { exercises: [{ name: "Bench", group: "chest" }], mesocycles: [] } });
  const training = { command, subscribe: store.subscribe } as unknown as Training;
  const drafts = new Map<string, any>();
  const calls: { path: string; method?: string; body?: any }[] = [];
  const api = vi.fn(async (path: string, method?: string, body?: any) => {
    calls.push({ path, method, body });
    if (opts.jobs) return opts.jobs(path, method, body);
    if (method === "POST") return { id: body.id, state: "queued" };
    return { id: path.slice(5), state: "complete", result: plan, dataset_epoch: "e1" };
  });
  const navigate = vi.fn();
  const session = memoryStorage();
  const ctx: JobsContext = {
    training,
    api: api as JobsContext["api"],
    accountId: "acct",
    aiAvailable: readable(opts.ai ?? true),
    drafts: {
      readDraft: async (k: string) => drafts.get(k),
      writeDraft: async (k: string, v: any) => void (v === undefined ? drafts.delete(k) : drafts.set(k, v)),
      listDrafts: async (prefix: string) =>
        [...drafts].filter(([k]) => k.startsWith(prefix)).map(([key, value]) => ({ key, value })),
    },
    navigate,
    here: () => opts.path ?? "/new/describe",
    session,
  };
  const jobs = createJobs(ctx);
  return { jobs, command, api, calls, drafts, navigate, session, ctx };
}

const flush = () => vi.advanceTimersByTimeAsync(0);

beforeEach(() => vi.useFakeTimers());
afterEach(() => vi.useRealTimers());

describe("review draft", () => {
  it("keeps the same review object and discards it", async () => {
    const { jobs } = setup();
    const review = { name: "Plan", days: [] };
    await jobs.saveReview(review);
    expect(get(jobs.state).review).toBe(review);
    expect(get(jobs.state).status).toBe("review");
    await jobs.discard();
    expect(get(jobs.state).review).toBeUndefined();
    expect(get(jobs.state).status).toBe("idle");
  });

  it("imports the review with day indices, clears drafts and opens the session", async () => {
    const { jobs, command, drafts, navigate } = setup();
    await jobs.restore();
    await jobs.start("csv", { csv: "a,b" });
    const id = [...drafts.keys()].find((k) => k.startsWith("active:"))!;
    expect(id).toBeDefined();
    await jobs.importReview();
    expect(command).toHaveBeenCalledWith("importMesoFromPlan", {
      data: expect.objectContaining({ name: "AI plan", days: [expect.objectContaining({ dayIdx: 0 })] }),
    });
    expect(get(jobs.state).review).toBeUndefined();
    expect(drafts.has(id)).toBe(false);
    expect(navigate).toHaveBeenLastCalledWith("/");
  });

  it("keeps the review when the import fails", async () => {
    const { jobs, command, navigate } = setup();
    command.mockRejectedValueOnce(new Error("offline"));
    await jobs.saveReview({ name: "Plan", days: [] });
    await expect(jobs.importReview()).rejects.toThrow("offline");
    expect(get(jobs.state).review).toBeDefined();
    expect(navigate).not.toHaveBeenCalled();
  });
});

describe("AI jobs", () => {
  it("submits a generate job, polls every 2 s and opens the review", async () => {
    let polls = 0;
    const { jobs, calls, drafts, navigate } = setup({
      jobs: (path, method, body) => {
        if (method === "POST") return { id: body.id, state: "queued" };
        polls++;
        return polls < 3
          ? { id: path.slice(5), state: "running", progress: `Step ${polls}` }
          : { id: path.slice(5), state: "complete", result: plan };
      },
    });
    await jobs.restore();
    const started = jobs.start("generate", { description: "Upper" });
    await flush();
    const post = calls.find((c) => c.method === "POST")!;
    expect(post.path).toBe("jobs");
    expect(post.body).toMatchObject({ epoch: "e1", kind: "generate", input: { description: "Upper" } });
    expect(drafts.get(`active:${post.body.id}`)).toBe(post.body.id);
    expect(drafts.has(`request:${post.body.id}`)).toBe(false);
    expect(get(jobs.state)).toMatchObject({ status: "running", progress: "Step 1", kind: "generate" });
    await vi.advanceTimersByTimeAsync(1999);
    expect(polls).toBe(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(polls).toBe(2);
    await vi.advanceTimersByTimeAsync(2000);
    await started;
    expect(get(jobs.state).status).toBe("review");
    expect(get(jobs.state).review).toMatchObject({ name: "AI plan", days: [{ dayIdx: 0, label: "Upper" }] });
    expect(navigate).toHaveBeenCalledWith("/plan/review");
  });

  it("does not navigate when the user left the job screens", async () => {
    const { jobs, navigate } = setup({ path: "/" });
    await jobs.start("csv", { csv: "x" });
    expect(get(jobs.state).status).toBe("review");
    expect(navigate).not.toHaveBeenCalled();
  });

  it("rejects new work while AI is unavailable", async () => {
    const { jobs, api } = setup({ ai: false });
    await expect(jobs.start("generate", {})).rejects.toThrow(/locked/);
    expect(api).not.toHaveBeenCalled();
  });

  it("retries a lost submission with the same request id and keeps one job", async () => {
    let fail = true;
    const { jobs, calls, drafts } = setup({
      jobs: (path, method, body) => {
        if (method === "POST") {
          if (fail) throw new Error("network down");
          return { id: body.id, state: "queued" };
        }
        return { id: path.slice(5), state: "complete", result: plan };
      },
    });
    await jobs.start("generate", { description: "x" });
    expect(get(jobs.state)).toMatchObject({ status: "failed", error: "network down" });
    const first = calls[0].body.id;
    expect(drafts.get(`request:${first}`)).toMatchObject({ id: first, kind: "generate" });
    await expect(jobs.start("generate", { description: "y" })).rejects.toThrow(/already/);
    fail = false;
    await jobs.retry();
    const posts = calls.filter((c) => c.method === "POST");
    expect(posts.map((p) => p.body.id)).toEqual([first, first]);
    expect(get(jobs.state).status).toBe("review");
  });

  it("reports a failed job and resumes polling on retry", async () => {
    let state = "failed";
    const { jobs, calls } = setup({
      jobs: (path, method, body) =>
        method === "POST"
          ? { id: body.id, state: "queued" }
          : { id: path.slice(5), state, error: "Model crashed", result: plan },
    });
    await jobs.start("csv", { csv: "x" });
    expect(get(jobs.state)).toMatchObject({ status: "failed", error: "Model crashed" });
    state = "complete";
    await jobs.retry();
    expect(calls.filter((c) => c.method === "POST")).toHaveLength(1);
    expect(get(jobs.state).status).toBe("review");
  });

  it("cancels a running job on the server and clears its drafts", async () => {
    const { jobs, calls, drafts } = setup({
      jobs: (path, method, body) =>
        method === "POST" ? { id: body.id, state: "queued" } : { id: path.slice(5), state: "running" },
    });
    void jobs.start("generate", { description: "x" });
    await flush();
    const id = calls[0].body.id;
    await jobs.cancel();
    expect(calls.at(-1)).toMatchObject({ path: `jobs/${id}`, method: "DELETE" });
    expect(get(jobs.state).status).toBe("idle");
    expect([...drafts.keys()].filter((k) => k.includes(id))).toEqual([]);
    const count = calls.length;
    await vi.advanceTimersByTimeAsync(10_000);
    expect(calls.length).toBe(count);
  });

  it("keeps following the job when the cancel request fails, and retries the DELETE", async () => {
    let deleteFails = true;
    const { jobs, calls } = setup({
      jobs: (path, method, body) => {
        if (method === "POST") return { id: body.id, state: "queued" };
        if (method === "DELETE") {
          if (deleteFails) throw new Error("offline");
          return { ok: true };
        }
        return { id: path.slice(5), state: "running" };
      },
    });
    void jobs.start("generate", { description: "x" });
    await flush();
    const id = calls[0].body.id;
    await expect(jobs.cancel()).rejects.toThrow("offline");
    expect(get(jobs.state)).toMatchObject({ status: "running", error: "offline" });
    const before = calls.filter((c) => c.path === `jobs/${id}` && !c.method).length;
    await vi.advanceTimersByTimeAsync(2000);
    expect(calls.filter((c) => c.path === `jobs/${id}` && !c.method).length).toBeGreaterThan(before);
    deleteFails = false;
    await jobs.cancel();
    expect(calls.filter((c) => c.method === "DELETE").map((c) => c.path)).toEqual([`jobs/${id}`, `jobs/${id}`]);
    expect(get(jobs.state).status).toBe("idle");
  });

  it("stops polling when disposed", async () => {
    const { jobs, calls } = setup({
      jobs: (path, method, body) =>
        method === "POST" ? { id: body.id, state: "queued" } : { id: path.slice(5), state: "running" },
    });
    void jobs.start("generate", { description: "x" });
    await flush();
    jobs.dispose();
    const count = calls.length;
    await vi.advanceTimersByTimeAsync(10_000);
    expect(calls.length).toBe(count);
  });

  it("fixes the review with its warnings and keeps it when the fix fails", async () => {
    const { jobs, calls } = setup({
      jobs: (_path, method) => {
        if (method === "POST") throw new Error("busy");
      },
    });
    const review = { name: "Mine", days: [], advisories: [{ message: "Add back work." }] };
    await jobs.saveReview(review);
    await jobs.fix([review.advisories[0]]);
    expect(calls[0].body).toMatchObject({ kind: "fix", input: { data: review, advisories: [{ message: "Add back work." }], goal: "mix" } });
    expect(get(jobs.state)).toMatchObject({ status: "failed", review });
    await jobs.cancel();
    expect(get(jobs.state)).toMatchObject({ status: "review", review });
  });
});

describe("restore", () => {
  it("resumes the tab's saved job and form without navigating", async () => {
    const { jobs, drafts, session, navigate } = setup({ path: "/new" });
    session.setItem("sg-tab:acct", "tab1");
    session.setItem("sg-workflow:acct", "w1");
    drafts.set("active:w1", "w1");
    drafts.set("generation:tab1", { description: "Saved", numWeeks: 8 });
    await jobs.restore();
    await flush();
    expect(get(jobs.state)).toMatchObject({ status: "review", review: { name: "AI plan" } });
    expect(get(jobs.form)).toMatchObject({ description: "Saved", numWeeks: 8, goal: "mix" });
    expect(navigate).not.toHaveBeenCalled();
  });

  it("follows a job whose server id differs from the request id across a reload", async () => {
    const first = setup({
      jobs: (path, method) =>
        method === "POST" ? { id: "server-1", state: "queued" } : { id: path.slice(5), state: "complete", result: plan },
    });
    await first.jobs.restore();
    await first.jobs.start("csv", { csv: "x" });
    const request = first.calls[0].body.id;
    expect(first.drafts.get(`active:${request}`)).toBe("server-1");
    expect(first.session.getItem("sg-workflow:acct")).toBe(request);
    first.jobs.dispose();
    const second = setup();
    for (const [k, v] of first.drafts) second.drafts.set(k, v);
    for (const [k, v] of first.session.m) second.session.setItem(k, v);
    await second.jobs.restore();
    await flush();
    expect(second.calls.at(-1)!.path).toBe("jobs/server-1");
    expect(get(second.jobs.state).status).toBe("review");
    await second.jobs.discard();
    expect([...second.drafts.keys()].filter((k) => k.startsWith("active:"))).toEqual([]);
  });

  it("does not overwrite a job started while restoring", async () => {
    const { jobs, drafts, session } = setup({
      jobs: (path, method, body) =>
        method === "POST" ? { id: body.id, state: "queued" } : { id: path.slice(5), state: "running" },
    });
    session.setItem("sg-workflow:acct", "w3");
    drafts.set("request:w3", { id: "w3", epoch: "e1", kind: "csv", input: { csv: "x" } });
    const restoring = jobs.restore();
    void jobs.start("generate", { description: "new" });
    await restoring;
    await flush();
    expect(get(jobs.state)).toMatchObject({ status: "running", kind: "generate" });
  });

  it("recovers an unsent request so retry sends the same id", async () => {
    const { jobs, drafts, session, calls } = setup();
    session.setItem("sg-workflow:acct", "w2");
    drafts.set("request:w2", { id: "w2", epoch: "e1", kind: "csv", input: { csv: "x" } });
    await jobs.restore();
    expect(get(jobs.state)).toMatchObject({ status: "failed", kind: "csv", error: expect.stringMatching(/same request ID/) });
    await jobs.retry();
    expect(calls[0]).toMatchObject({ path: "jobs", method: "POST", body: { id: "w2" } });
  });

  it("finds an unreviewed job from another tab through the job list", async () => {
    const { jobs, drafts } = setup({
      jobs: (path) =>
        path === "jobs"
          ? { jobs: [{ id: "old", state: "complete" }, { id: "j9", state: "complete" }] }
          : { id: path.slice(5), state: "complete", result: plan },
    });
    drafts.set("active:j9", "j9");
    await jobs.restore();
    await flush();
    expect(get(jobs.state).status).toBe("review");
  });

  it("persists the generation form for the tab", async () => {
    const { jobs, drafts, session } = setup();
    await jobs.restore();
    jobs.form.update((f) => ({ ...f, description: "New" }));
    await flush();
    const tab = session.getItem("sg-tab:acct");
    expect(drafts.get(`generation:${tab}`)).toMatchObject({ description: "New", basisMode: "inspiration" });
  });
});

describe("generateInput", () => {
  it("always uses a base plan as inspiration", () => {
    const tables = {
      exercises: [{ name: "Bench", group: "chest" }],
      mesocycles: [{ id: "m1", name: "Base", num_weeks: 6 }],
      program_days: [],
      week_targets: [],
      exercise_slots: [],
      day_overrides: [],
    } as any;
    const input = generateInput(
      { description: " Upper ", experience: "advanced", goal: "strength", sport: "", numWeeks: 5, trainingDays: 3, basis: "m1" },
      tables,
    );
    expect(input).toMatchObject({
      description: "Upper",
      numWeeks: 5,
      trainingDays: 3,
      experienceLevel: "advanced",
      goal: "strength",
      basisMode: "inspiration",
      exerciseLibrary: [{ name: "Bench", group: "chest" }],
      priorMeso: { name: "Base" },
    });
  });
});

describe("decodeCsv", () => {
  it("reads UTF-8 and falls back to windows-1252", () => {
    expect(decodeCsv(new TextEncoder().encode("Café").buffer as ArrayBuffer)).toBe("Café");
    expect(decodeCsv(new Uint8Array([0x43, 0x61, 0x66, 0xe9]).buffer)).toBe("Café");
  });
});
