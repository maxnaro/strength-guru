import {
  days as dayNames,
  groupName,
  label,
  list,
  normalizePlan,
  plan,
  target,
  todayKey,
  volumeLimits,
  type Row,
  type Tables,
} from "./training";

export type WeekTarget = { weekIdx: number; reps: number[]; rir: number[] };
export type PlanExercise = {
  key: string;
  exerciseId: string | null;
  name: string;
  group: string;
  weeks: WeekTarget[];
};
export type PlanDay = {
  dayIdx: number;
  label: string;
  exercises: PlanExercise[];
};
export type PlanView = {
  name: string;
  numWeeks: number;
  deloadWeeks: number[];
  currentWeek: number | null;
  days: PlanDay[];
  experience: string;
  goal: string;
};

const nums = (v: any): number[] =>
  list(v).filter((n) => Number.isFinite(n));

/** Draft (AI-generated) plan. Input is re-normalized, so raw or normalized both work. */
export function fromDraft(review: Row): PlanView {
  const p = normalizePlan(review);
  return {
    name: p.name,
    numWeeks: p.numWeeks,
    deloadWeeks: nums(review.deloadWeeks),
    currentWeek: null,
    experience: review.experience || "intermediate",
    goal: review.goal || "hypertrophy",
    days: p.days.map((d: Row, dayIdx: number) => ({
      dayIdx,
      label: d.label,
      exercises: d.exercises.map((e: Row, i: number) => ({
        key: `d${dayIdx}e${i}`,
        exerciseId: null,
        name: e.name || "",
        group: e.muscleGroup,
        weeks: e.weekTargets.map((w: Row, weekIdx: number) => ({
          weekIdx,
          reps: nums(w.reps),
          rir: nums(w.rir),
        })),
      })),
    })),
  };
}

/** Active plan from stored tables. Exercises per day come from week 0 (day overrides apply). */
export function fromReplica(t: Tables, meso: Row): PlanView {
  const numWeeks = Math.max(0, Number(meso.num_weeks) || 0);
  return {
    name: meso.name || "",
    numWeeks,
    deloadWeeks: nums(meso.deload_weeks),
    currentWeek: todayKey(meso)?.week ?? null,
    experience: meso.experience || "intermediate",
    goal: meso.goal || "hypertrophy",
    days: dayNames.map((_, dayIdx) => ({
      dayIdx,
      label: label(t, meso.id, dayIdx) || dayNames[dayIdx],
      exercises: plan(t, meso.id, 0, dayIdx).map((e) => ({
        key: e.slotId,
        exerciseId: e.id ?? null,
        name: e.name || "",
        group: groupName(e.group),
        weeks: Array.from({ length: numWeeks }, (_, weekIdx) => {
          const tg = target(t, meso.id, weekIdx, e.slotId);
          return {
            weekIdx,
            reps: nums(tg?.reps),
            rir: nums(tg?.rir),
          };
        }),
      })),
    })),
  };
}

/**
 * Sets per muscle for a week. Lists every muscle with volume limits (so zero
 * sets show as "low") plus any other group that has sets. Groups without
 * limits get min 0, max Infinity and a null flag. "rest" is skipped.
 */
export function setsPerMuscle(p: PlanView, weekIdx = 0) {
  const sets: Record<string, number> = {};
  for (const d of p.days)
    for (const e of d.exercises) {
      const g = groupName(e.group);
      if (g === "rest") continue;
      const n = e.weeks.find((w) => w.weekIdx === weekIdx)?.reps.length ?? 0;
      sets[g] = (sets[g] || 0) + n;
    }
  const limits = volumeLimits(p.experience, p.goal);
  const muscles = [
    ...Object.keys(limits),
    ...Object.keys(sets).filter((g) => !(g in limits) && sets[g] > 0),
  ];
  return muscles.map((muscle) => {
    const n = sets[muscle] || 0;
    const l = limits[muscle];
    const min = l?.min ?? 0,
      max = l?.max ?? Infinity;
    const flag: "low" | "high" | null = !l
      ? null
      : n < min
        ? "low"
        : n > max
          ? "high"
          : null;
    return { muscle, sets: n, min, max, flag };
  });
}

export function weeklySets(e: PlanExercise, numWeeks: number): number[] {
  return Array.from(
    { length: Math.max(0, numWeeks) },
    (_, w) => e.weeks.find((t) => t.weekIdx === w)?.reps.length ?? 0,
  );
}


/**
 * Weeks after `fromWeek` whose target differs from `fromWeek`'s: the targets
 * a "this week onward" edit would overwrite. A missing week counts as empty.
 */
export function laterTargetWeeks(
  e: PlanExercise,
  fromWeek: number,
  numWeeks: number,
): number[] {
  const key = (w: number) => {
    const t = e.weeks.find((x) => x.weekIdx === w);
    return JSON.stringify([t?.reps ?? [], t?.rir ?? []]);
  };
  const from = key(fromWeek);
  const out: number[] = [];
  for (let w = fromWeek + 1; w < numWeeks; w++) if (key(w) !== from) out.push(w);
  return out;
}
