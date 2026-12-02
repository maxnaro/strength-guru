import { get, writable, type Readable, type Writable } from "svelte/store";
import type { Training } from "$lib/data";
import type { accountDrafts } from "$lib/domain/drafts";
import { exportPlan, normalizePlan, type Row } from "$lib/domain/training";

/**
 * AI job workflow shared by /new, /new/describe, /new/import and /plan/review.
 *
 * Moved from TrainingApp's restoreWorkflows / submitJob / pollJob. Drafts keep
 * their keys: `request:<id>` holds a job body until the server accepts it,
 * `active:<id>` marks a submitted job that has not been started or discarded,
 * `generation:<tabId>` keeps the Describe form. sessionStorage `sg-workflow:<acct>`
 * and `sg-tab:<acct>` remember the tab's workflow. Edited reviews stay in
 * memory only (the spec): after a reload a finished job reopens from its result.
 * Older `review:<id>` drafts are still recovered and cleared.
 */
export type JobKind = "generate" | "csv" | "fix";
export type JobState = {
  status: "idle" | "sending" | "running" | "failed" | "review";
  progress?: string;
  error?: string;
  review?: Row;
  kind?: JobKind;
  /** The result came from a server dataset that has since been restored. */
  stale?: boolean;
};
export type GenerationForm = {
  description: string;
  experience: string;
  goal: string;
  sport: string;
  numWeeks: number;
  trainingDays: number;
  basis: string;
};

export interface Jobs {
  state: Readable<JobState>;
  /** The Describe form, saved per tab. */
  form: Writable<GenerationForm>;
  start(kind: JobKind, input: Row): Promise<void>;
  retry(): Promise<void>;
  cancel(): Promise<void>;
  /** Restores the tab's workflow (restoreWorkflows); call once per account. */
  restore(): Promise<void>;
  /** Stores the edited review draft (the same object the DraftEditor mutates). */
  saveReview(review: Row): Promise<void>;
  discard(): Promise<void>;
  /** Imports the review as a new plan, clears its drafts and opens the session. */
  importReview(): Promise<void>;
  fix(advisories: Row[]): Promise<void>;
  /** Stops polling; the account closed. */
  dispose(): void;
}

export type JobsContext = {
  training: Training;
  api<T = any>(path: string, method?: string, body?: unknown): Promise<T>;
  drafts: Pick<ReturnType<typeof accountDrafts>, "readDraft" | "writeDraft" | "listDrafts">;
  aiAvailable: Readable<boolean>;
  accountId: string;
  signal?: AbortSignal;
  navigate?: (path: string) => unknown;
  here?: () => string;
  session?: Pick<Storage, "getItem" | "setItem">;
};

export const LOCKED = "AI features are locked because server inference is unavailable.";
const RECOVER = "A saved job request needs recovery. Retry sends the same request ID.";
const POLL_MS = 2000;

export const defaultForm = (): GenerationForm => ({
  description: "",
  experience: "intermediate",
  goal: "mix",
  sport: "",
  numWeeks: 5,
  trainingDays: 4,
  basis: "",
});

const library = (tables: Row) =>
  (tables.exercises || []).map((e: Row) => ({ name: e.name, group: e.group }));

/** The generate job input; a base plan is always used as inspiration. */
export function generateInput(form: GenerationForm, tables: Row): Row {
  const prior = form.basis ? (tables.mesocycles || []).find((m: Row) => m.id === form.basis) : null;
  return {
    description: form.description.trim(),
    numWeeks: form.numWeeks,
    experienceLevel: form.experience,
    goal: form.goal,
    trainingDays: form.trainingDays,
    sportContext: form.sport,
    exerciseLibrary: library(tables),
    priorMeso: prior ? exportPlan(tables as any, prior) : null,
    basisMode: "inspiration",
  };
}

/** Where a job's progress is shown. */
export const jobPage = (kind?: JobKind) =>
  kind === "csv" ? "/new/import" : kind === "fix" ? "/plan/review" : "/new/describe";

const message = (e: unknown) => String(e instanceof Error ? e.message : e);

export function createJobs(ctx: JobsContext): Jobs {
  const { drafts } = ctx;
  const session = ctx.session ?? globalThis.sessionStorage;
  const here = ctx.here ?? (() => globalThis.location?.pathname ?? "/");
  const navigate = ctx.navigate ?? (() => {});
  const tabKey = `sg-tab:${ctx.accountId}`;
  const workflowKey = `sg-workflow:${ctx.accountId}`;

  const state = writable<JobState>({ status: "idle" });
  const form = writable<GenerationForm>(defaultForm());
  let tabId = "";
  let workflowId = "";
  /** A job body not yet acknowledged by the server. */
  let pending: Row | null = null;
  /** The server job being followed. */
  let jobId = "";
  let version = 0;
  let disposed = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let wake: (() => void) | undefined;
  let stopForm: (() => void) | undefined;

  const closed = () => disposed || !!ctx.signal?.aborted;
  const set = (patch: Partial<JobState>) => state.update((s) => ({ ...s, ...patch }));
  const busy = () => ["sending", "running"].includes(get(state).status);
  const starting = () => busy() || !!pending;
  function remember(id: string) {
    workflowId = id;
    session?.setItem(workflowKey, id);
  }
  function sleep() {
    return new Promise<void>((resolve) => {
      wake = resolve;
      timer = setTimeout(resolve, POLL_MS);
    });
  }
  function stop() {
    version++;
    clearTimeout(timer);
    wake?.();
  }
  async function clearDrafts(id: string) {
    if (!id) return;
    await Promise.all(["request", "active", "review"].map((k) => drafts.writeDraft(`${k}:${id}`, undefined)));
  }
  /** After a fix job ends without a result, the review it started from is still there. */
  function settle(patch: Partial<JobState>) {
    const review = get(state).review;
    state.set(review && get(state).kind === "fix" ? { status: "review", review, kind: "fix" } : { status: "idle", ...patch });
  }

  async function submit(body: Row, follow: boolean) {
    if (closed()) return;
    const mine = ++version;
    pending = body;
    jobId = "";
    remember(body.id);
    set({ status: "sending", kind: body.kind, progress: "Starting…", error: undefined });
    try {
      const j = await ctx.api<Row>("jobs", "POST", body);
      if (mine !== version) return;
      await drafts.writeDraft(`active:${body.id}`, j.id);
      await drafts.writeDraft(`request:${body.id}`, undefined);
      pending = null;
      await poll(j.id, follow, mine);
    } catch (e) {
      if (mine === version) set({ status: "failed", error: message(e) });
    }
  }

  async function poll(id: string, follow: boolean, mine = ++version) {
    if (mine !== version || closed()) return;
    jobId = id;
    set({ status: "running", error: undefined });
    while (mine === version && !closed()) {
      try {
        const job = await ctx.api<Row>(`jobs/${id}`);
        if (mine !== version || closed()) return;
        if (job.kind) set({ kind: job.kind });
        set({ progress: job.progress || "Working…" });
        if (job.state === "complete") {
          const epoch = get(ctx.training)?.epoch;
          state.set({
            status: "review",
            kind: get(state).kind,
            review: normalizePlan(job.result),
            stale: !!job.dataset_epoch && job.dataset_epoch !== epoch,
          });
          const path = here();
          if (follow && (path.startsWith("/new") || path.startsWith("/plan/review"))) navigate("/plan/review");
          return;
        }
        if (["failed", "cancelled", "unavailable"].includes(job.state))
          throw new Error(job.error || `Job ${job.state}`);
        await sleep();
      } catch (e) {
        if (mine === version) set({ status: "failed", error: message(e) });
        return;
      }
    }
  }

  async function start(kind: JobKind, input: Row) {
    if (closed()) return;
    if (!get(ctx.aiAvailable)) throw new Error(LOCKED);
    if (busy() || pending) throw new Error("An AI job is already running. Retry or cancel it first.");
    const body = { id: crypto.randomUUID(), epoch: get(ctx.training).epoch, kind, input };
    if (kind !== "fix") state.set({ status: "sending", kind });
    else set({ status: "sending", kind });
    pending = body;
    remember(body.id);
    try {
      await drafts.writeDraft(`request:${body.id}`, body);
    } catch (e) {
      // Without the saved request a lost response could not be retried safely.
      pending = null;
      settle({});
      throw e;
    }
    await submit(body, true);
  }

  async function restoreFallback() {
    const [requests, actives] = await Promise.all([drafts.listDrafts("request:"), drafts.listDrafts("active:")]);
    if (starting()) return;
    if (requests.length) return recover(requests[0].value);
    if (!actives.length) return;
    const workflows = new Map(actives.map((d) => [d.value, d.key.slice("active:".length)]));
    try {
      const list = await ctx.api<Row>("jobs");
      const js: Row[] = Array.isArray(list) ? list : list?.jobs || [];
      const job = js.find((j) => workflows.has(j.id) && ["queued", "running", "complete"].includes(j.state));
      if (job && !closed() && !starting()) {
        remember(workflows.get(job.id)!);
        set({ kind: job.kind });
        void poll(job.id, false);
      }
    } catch {
      // Offline: the job can still be found on a later visit.
    }
  }
  function recover(request: Row) {
    pending = request;
    remember(request.id);
    state.set({ status: "failed", kind: request.kind, error: RECOVER, review: request.kind === "fix" ? request.input?.data : undefined });
  }

  return {
    state: { subscribe: state.subscribe },
    form,
    start,
    async retry() {
      if (busy()) return;
      if (pending) return submit(pending, true);
      if (jobId) return poll(jobId, true);
      const saved = await drafts.readDraft<Row>(`request:${workflowId}`);
      if (saved) return submit(saved, true);
    },
    async cancel() {
      const sent = jobId;
      const workflow = workflowId;
      if (sent) {
        // Keep following the job until the server confirms the cancel, so a failed
        // request leaves it visible and a second Cancel retries the DELETE.
        try {
          await ctx.api(`jobs/${sent}`, "DELETE");
        } catch (e) {
          set({ error: message(e) });
          throw e;
        }
      }
      stop();
      pending = null;
      jobId = "";
      await clearDrafts(workflow);
      settle({});
    },
    async restore() {
      if (closed()) return;
      tabId = session?.getItem(tabKey) || crypto.randomUUID();
      session?.setItem(tabKey, tabId);
      workflowId = session?.getItem(workflowKey) || "";
      const [draft, request, generation, active] = workflowId
        ? await Promise.all([
            drafts.readDraft<Row>(`review:${workflowId}`),
            drafts.readDraft<Row>(`request:${workflowId}`),
            drafts.readDraft<Row>(`generation:${tabId}`),
            drafts.readDraft<string>(`active:${workflowId}`),
          ])
        : [undefined, undefined, await drafts.readDraft<Row>(`generation:${tabId}`), undefined];
      if (closed()) return;
      if (generation) {
        const { basisMode: _mode, ...saved } = generation;
        form.set({ ...defaultForm(), ...saved });
      }
      stopForm?.();
      stopForm = form.subscribe((f) => {
        void drafts.writeDraft(`generation:${tabId}`, { ...f, basisMode: "inspiration" }).catch(() => {});
      });
      // A job the user started while the drafts were loading wins.
      if (starting()) return;
      if (draft) state.set({ status: "review", review: draft });
      else if (request) recover(request);
      else if (active) void poll(active, false);
      else await restoreFallback();
    },
    async saveReview(review) {
      set({ status: "review", review, error: undefined });
    },
    async discard() {
      const id = workflowId;
      stop();
      pending = null;
      jobId = "";
      state.set({ status: "idle" });
      await clearDrafts(id);
    },
    async importReview() {
      const review = get(state).review;
      if (!review) throw new Error("There is no plan to start.");
      review.days?.forEach((d: Row, i: number) => (d.dayIdx = i));
      await ctx.training.command("importMesoFromPlan", { data: review });
      if (get(state).review === review) state.set({ status: "idle" });
      await clearDrafts(workflowId);
      navigate("/");
    },
    async fix(advisories) {
      const review = get(state).review;
      if (!review) throw new Error("There is no plan to fix.");
      const f = get(form);
      await start("fix", {
        data: review,
        advisories,
        experienceLevel: f.experience,
        goal: f.goal,
        sportContext: f.sport,
        description: f.description,
        exerciseLibrary: library(get(ctx.training).tables || {}),
      });
    },
    dispose() {
      disposed = true;
      stop();
      stopForm?.();
    },
  };
}

/** Decodes a CSV upload as UTF-8, falling back to windows-1252 for older spreadsheet exports. */
export function decodeCsv(bytes: ArrayBuffer): string {
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    return new TextDecoder("windows-1252").decode(bytes);
  }
}
