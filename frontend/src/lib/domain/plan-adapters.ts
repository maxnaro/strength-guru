import { fromDraft, fromReplica, type PlanView } from "./plan-model";
import {
  days as dayNames,
  groupName,
  importTarget,
  list,
  normalizePlan,
  plan,
  progression,
  target,
  type Row,
  type Tables,
} from "./training";

export type ProgressionSet = {
  startReps: number;
  endReps: number;
  startRir: number;
  endRir: number;
};

export interface PlanEditor {
  readonly kind: "draft" | "replica";
  view(): PlanView;
  rename(name: string): Promise<void>;
  setNumWeeks(n: number): Promise<void>;
  toggleDeload(weekIdx: number): Promise<void>;
  deleteWeek(weekIdx: number): Promise<void>;
  setCurrentWeek?(weekIdx: number): Promise<void>;
  /** Later weeks (0-based) whose own exercise list for the day a day-list edit would replace. */
  customListWeeks?(dayIdx: number): number[];
  renameDay(dayIdx: number, label: string | null): Promise<void>;
  swapDays(a: number, b: number): Promise<void>;
  duplicateDay(from: number, to: number): Promise<void>;
  clearDay(dayIdx: number): Promise<void>;
  resetDay(dayIdx: number): Promise<void>;
  addExercise(
    dayIdx: number,
    exercise: { name: string; group: string },
  ): Promise<void>;
  removeExercise(dayIdx: number, key: string): Promise<void>;
  moveExercise(dayIdx: number, key: string, toIndex: number): Promise<void>;
  setTarget(
    dayIdx: number,
    key: string,
    weekIdx: number,
    reps: number[],
    rir: number[],
    scope: "week" | "forward",
  ): Promise<void>;
  fillDown(dayIdx: number, key: string, fromWeek: number): Promise<void>;
  applyProgression(
    dayIdx: number,
    key: string,
    sets: ProgressionSet[],
  ): Promise<void>;
  swapExerciseAllWeeks?(dayIdx: number, key: string, exercise: Row): Promise<void>;
}

const clone = <T>(v: T): T => JSON.parse(JSON.stringify(v));

function moved<T>(xs: T[], from: number, to: number): T[] {
  const a = [...xs];
  const [x] = a.splice(from, 1);
  a.splice(Math.max(0, Math.min(a.length, to)), 0, x);
  return a;
}

/** Edits the in-memory AI draft (normalizePlan shape). Keys are `d<day>e<index>`. */
export class DraftEditor implements PlanEditor {
  readonly kind = "draft" as const;

  constructor(
    private review: Row,
    private onChange: (review: Row) => void,
  ) {
    Object.assign(review, normalizePlan(review));
  }

  view() {
    return fromDraft(this.review);
  }

  private done() {
    this.onChange(this.review);
  }
  private day(i: number): Row {
    const d = this.review.days[i];
    if (!d) throw new Error(`Unknown day ${i}`);
    return d;
  }
  private index(dayIdx: number, key: string) {
    const m = /^d(\d+)e(\d+)$/.exec(key);
    const i = m && Number(m[1]) === dayIdx ? Number(m[2]) : -1;
    if (!this.day(dayIdx).exercises[i]) throw new Error(`Unknown exercise ${key}`);
    return i;
  }
  private exercise(dayIdx: number, key: string): Row {
    return this.day(dayIdx).exercises[this.index(dayIdx, key)];
  }
  private deloads(): number[] {
    return list(this.review.deloadWeeks);
  }

  async rename(name: string) {
    this.review.name = name;
    this.done();
  }

  async setNumWeeks(n: number) {
    const numWeeks = Math.max(1, Math.floor(n));
    for (const d of this.review.days)
      for (const e of d.exercises) {
        const ts: Row[] = e.weekTargets;
        e.weekTargets = Array.from({ length: numWeeks }, (_, w) => ({
          weekIdx: w,
          reps: [...(ts[w] ?? ts.at(-1))?.reps],
          rir: [...(ts[w] ?? ts.at(-1))?.rir],
        }));
      }
    this.review.numWeeks = numWeeks;
    this.review.deloadWeeks = this.deloads().filter((w) => w < numWeeks);
    this.done();
  }

  async toggleDeload(weekIdx: number) {
    const ds = this.deloads();
    this.review.deloadWeeks = (
      ds.includes(weekIdx) ? ds.filter((w) => w !== weekIdx) : [...ds, weekIdx]
    ).sort((a, b) => a - b);
    this.done();
  }

  async deleteWeek(weekIdx: number) {
    if (this.review.numWeeks <= 1) return;
    for (const d of this.review.days)
      for (const e of d.exercises)
        e.weekTargets = e.weekTargets
          .filter((_: Row, w: number) => w !== weekIdx)
          .map((t: Row, w: number) => ({ ...t, weekIdx: w }));
    this.review.numWeeks -= 1;
    this.review.deloadWeeks = this.deloads()
      .filter((w) => w !== weekIdx)
      .map((w) => (w > weekIdx ? w - 1 : w));
    this.done();
  }

  async renameDay(dayIdx: number, label: string | null) {
    this.day(dayIdx).label = label?.trim() || dayNames[dayIdx];
    this.done();
  }

  async swapDays(a: number, b: number) {
    if (a === b) return;
    const da = this.day(a),
      db = this.day(b);
    [da.label, db.label] = [db.label, da.label];
    [da.exercises, db.exercises] = [db.exercises, da.exercises];
    this.done();
  }

  async resetDay(dayIdx: number) {
    const d = this.day(dayIdx);
    d.exercises = [];
    d.label = null;
    this.done();
  }

  async duplicateDay(from: number, to: number) {
    const src = this.day(from);
    const dst = this.day(to);
    dst.label = src.label;
    dst.exercises = clone(src.exercises);
    this.done();
  }

  async clearDay(dayIdx: number) {
    this.day(dayIdx).exercises = [];
    this.done();
  }

  async addExercise(dayIdx: number, exercise: { name: string; group: string }) {
    const group = groupName(exercise.group);
    this.day(dayIdx).exercises.push({
      name: exercise.name,
      muscleGroup: group,
      weekTargets: Array.from({ length: this.review.numWeeks }, (_, w) => ({
        weekIdx: w,
        reps: [8, 8, 8],
        rir: [2, 2, 2],
      })),
    });
    this.done();
  }

  async removeExercise(dayIdx: number, key: string) {
    const i = this.index(dayIdx, key);
    this.day(dayIdx).exercises.splice(i, 1);
    this.done();
  }

  async moveExercise(dayIdx: number, key: string, toIndex: number) {
    const d = this.day(dayIdx);
    d.exercises = moved(d.exercises, this.index(dayIdx, key), toIndex);
    this.done();
  }

  async setTarget(
    dayIdx: number,
    key: string,
    weekIdx: number,
    reps: number[],
    rir: number[],
    scope: "week" | "forward",
  ) {
    const e = this.exercise(dayIdx, key);
    const last = scope === "forward" ? this.review.numWeeks : weekIdx + 1;
    for (let w = weekIdx; w < last; w++) {
      const t = { weekIdx: w, reps: [...reps], rir: [...rir] };
      const i = e.weekTargets.findIndex((x: Row) => x.weekIdx === w);
      if (i >= 0) e.weekTargets[i] = t;
      else e.weekTargets.push(t);
    }
    this.done();
  }

  async fillDown(dayIdx: number, key: string, fromWeek: number) {
    const e = this.exercise(dayIdx, key);
    const t = importTarget(e, fromWeek);
    await this.setTarget(dayIdx, key, fromWeek, t.reps, t.rir, "forward");
  }

  async applyProgression(dayIdx: number, key: string, sets: ProgressionSet[]) {
    const e = this.exercise(dayIdx, key);
    e.weekTargets = progression(sets, this.review.numWeeks, this.deloads());
    this.done();
  }
}

type Command = (type: string, payload: unknown) => Promise<any>;

/** Persists every edit through the program commands. Errors propagate unchanged. */
export class ReplicaEditor implements PlanEditor {
  readonly kind = "replica" as const;

  constructor(
    private t: () => Tables,
    private meso: () => Row,
    private command: Command,
  ) {}

  view() {
    return fromReplica(this.t(), this.meso());
  }

  private get id(): string {
    return this.meso().id;
  }
  private get numWeeks(): number {
    return this.meso().num_weeks;
  }
  // The list the view shows (week 1, day overrides applied), so edits act on what the user sees.
  private slotIds(dayIdx: number): string[] {
    return plan(this.t(), this.id, 0, dayIdx).map((e) => e.slotId);
  }
  customListWeeks(dayIdx: number): number[] {
    const base = this.slotIds(dayIdx).join(",");
    const weeks = new Set<number>();
    for (const o of this.t().day_overrides || [])
      if (
        o.mesocycle_id === this.id &&
        o.day_idx === dayIdx &&
        o.week_idx > 0 &&
        o.week_idx < this.numWeeks &&
        plan(this.t(), this.id, o.week_idx, dayIdx)
          .map((e) => e.slotId)
          .join(",") !== base
      )
        weeks.add(o.week_idx);
    return [...weeks].sort((a, b) => a - b);
  }
  private async setSlots(dayIdx: number, slotIds: string[]) {
    await this.command("setWeekForwardOverride", {
      mesoId: this.id,
      fromWeek: 0,
      numWeeks: this.numWeeks,
      dayIdx,
      slotIds,
    });
    await this.command("setDayOverride", {
      mesoId: this.id,
      weekIdx: -1,
      dayIdx,
      slotIds,
    });
  }

  async rename(name: string) {
    await this.command("renameMeso", {
      id: this.id,
      name,
      newName: name,
    });
  }
  async setNumWeeks(n: number) {
    await this.command("setMesoNumWeeks", { id: this.id, numWeeks: n });
  }
  async toggleDeload(weekIdx: number) {
    await this.command("toggleDeloadWeek", { mesoId: this.id, weekIdx });
  }
  async deleteWeek(weekIdx: number) {
    if (this.numWeeks <= 1) return;
    await this.command("deleteWeek", { mesoId: this.id, weekIdx });
  }
  async setCurrentWeek(weekIdx: number) {
    await this.command("setMesoCurrentWeek", {
      id: this.id,
      targetWeekIdx: weekIdx,
    });
  }
  async renameDay(dayIdx: number, label: string | null) {
    await this.command("upsertProgramDay", {
      mesoId: this.id,
      dayIdx,
      label: label?.trim() || null,
    });
  }
  async swapDays(a: number, b: number) {
    if (a === b) return;
    await this.command("swapDays", {
      mesoId: this.id,
      fromIdx: a,
      toIdx: b,
      dayA: a,
      dayB: b,
    });
  }
  async duplicateDay(from: number, to: number) {
    await this.command("duplicateDay", {
      mesoId: this.id,
      fromIdx: from,
      toIdx: to,
      dayA: from,
      dayB: to,
    });
  }
  async clearDay(dayIdx: number) {
    await this.command("clearDay", { mesoId: this.id, dayIdx });
  }
  async resetDay(dayIdx: number) {
    await this.command("clearProgramDay", { mesoId: this.id, dayIdx });
  }

  async addExercise(dayIdx: number, exercise: { name: string; group: string }) {
    const e = await this.command("findOrCreateExerciseByName", {
      name: exercise.name.trim(),
      group: exercise.group,
    });
    const slot = await this.command("createExerciseSlot", {
      mesoId: this.id,
      exerciseId: e.id,
    });
    await this.setSlots(dayIdx, [...this.slotIds(dayIdx), slot.id]);
  }
  async removeExercise(dayIdx: number, key: string) {
    await this.setSlots(
      dayIdx,
      this.slotIds(dayIdx).filter((id) => id !== key),
    );
  }
  async moveExercise(dayIdx: number, key: string, toIndex: number) {
    const ids = this.slotIds(dayIdx);
    const from = ids.indexOf(key);
    if (from < 0 || toIndex < 0 || toIndex >= ids.length) return;
    await this.setSlots(dayIdx, moved(ids, from, toIndex));
  }

  async setTarget(
    _dayIdx: number,
    key: string,
    weekIdx: number,
    reps: number[],
    rir: number[],
    scope: "week" | "forward",
  ) {
    await this.command(
      scope === "forward" ? "applyWeekTargetForward" : "upsertWeekTarget",
      {
        mesoId: this.id,
        weekIdx,
        fromWeekIdx: weekIdx,
        numWeeks: this.numWeeks,
        slotId: key,
        reps,
        rir,
      },
    );
  }
  async fillDown(dayIdx: number, key: string, fromWeek: number) {
    const tg = target(this.t(), this.id, fromWeek, key);
    await this.setTarget(
      dayIdx,
      key,
      fromWeek,
      tg?.reps ?? [],
      tg?.rir ?? [],
      "forward",
    );
  }
  async applyProgression(
    _dayIdx: number,
    key: string,
    sets: ProgressionSet[],
  ) {
    await this.command("applyExerciseProgression", {
      mesoId: this.id,
      numWeeks: this.numWeeks,
      slotId: key,
      sets,
      deloadWeeks: this.view().deloadWeeks,
    });
  }

  async swapExerciseAllWeeks(dayIdx: number, key: string, exercise: Row) {
    const slot = await this.command("createExerciseSlot", {
      mesoId: this.id,
      exerciseId: exercise.id,
    });
    const t = target(this.t(), this.id, 0, key);
    if (t)
      await this.command("applyWeekTargetForward", {
        mesoId: this.id,
        weekIdx: 0,
        fromWeekIdx: 0,
        numWeeks: this.numWeeks,
        slotId: slot.id,
        reps: t.reps,
        rir: t.rir,
      });
    const ids = this.slotIds(dayIdx).map((id) => (id === key ? slot.id : id));
    await this.command("setWeekForwardOverride", {
      mesoId: this.id,
      weekIdx: 0,
      fromWeek: 0,
      numWeeks: this.numWeeks,
      dayIdx,
      slotIds: ids,
    });
    await this.command("setDayOverride", {
      mesoId: this.id,
      weekIdx: -1,
      dayIdx,
      slotIds: ids,
    });
  }
}
