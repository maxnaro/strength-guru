import { get, writable, type Readable } from "svelte/store";
import type { Training } from "$lib/data";
import type { Row } from "$lib/domain/training";

/**
 * AI job workflow state shared by /new and /plan/review.
 *
 * Task 9 implements the review draft (saveReview, discard, importReview).
 * Task 11 fills in the job methods (generate, importCsv, fix, resume) and the
 * remaining state fields; the review draft stays in memory only, as the spec
 * says (a finished job reopens its review from the job result after reload).
 */
export type JobState = {
  review: Row | null;
  busy: boolean;
  status: string;
  error: string;
};

export interface Jobs {
  state: Readable<JobState>;
  /** Stores the edited review draft (the same object the DraftEditor mutates). */
  saveReview(review: Row): void;
  /** Drops the review draft. */
  discard(): void;
  /** Imports the review draft as a new plan and clears it. */
  importReview(): Promise<void>;
  generate(input: Row): Promise<void>;
  importCsv(csv: string): Promise<void>;
  fix(review: Row, warnings: Row[]): Promise<void>;
  resume(id: string): Promise<void>;
}

export type JobsContext = { training: Training };

const notImplemented = (name: string) => async () => {
  throw new Error(`${name} is not available yet.`);
};

export function createJobs(ctx: JobsContext): Jobs {
  const state = writable<JobState>({ review: null, busy: false, status: "", error: "" });
  return {
    state: { subscribe: state.subscribe },
    saveReview(review) {
      state.update((s) => ({ ...s, review }));
    },
    discard() {
      state.update((s) => ({ ...s, review: null }));
    },
    async importReview() {
      const review = get(state).review;
      if (!review) throw new Error("There is no plan to start.");
      review.days?.forEach((d: Row, i: number) => (d.dayIdx = i));
      await ctx.training.command("importMesoFromPlan", { data: review });
      state.update((s) => (s.review === review ? { ...s, review: null } : s));
    },
    generate: notImplemented("Generating a plan"),
    importCsv: notImplemented("Importing a plan"),
    fix: notImplemented("Fixing with AI"),
    resume: notImplemented("Resuming an AI job"),
  };
}
