import {
  dateValue,
  days,
  entries,
  label,
  plan,
  target,
  truth,
  type Row,
  type Tables,
} from "./training";

export type Prefill = { weight: number; reps: number; rir: number };
export type SetView = {
  index: number;
  entry: Row | null;
  done: boolean;
  prefill: Prefill;
  targetReps: number | null;
  targetRir: number | null;
};
export type SessionExercise = {
  exercise: Row;
  slotId: string;
  sets: SetView[];
  done: number;
  total: number;
  /** Sets the plan asks for, before extra sets and logged sets beyond the target. */
  planned: number;
};

/** Latest done set-0 entry per exercise, by logged_at. */
export function previousSetIndex(t: Tables): Map<string, Row> {
  const result = new Map<string, Row>();
  for (const row of t.set_entries || []) {
    if (!truth(row.done) || row.set_index !== 0) continue;
    const prev = result.get(row.exercise_id);
    if (
      !prev ||
      dateValue(row.logged_at).getTime() > dateValue(prev.logged_at).getTime()
    )
      result.set(row.exercise_id, row);
  }
  return result;
}

export function sessionView(
  t: Tables,
  meso: Row,
  week: number,
  day: number,
  extra: Record<string, number>,
): SessionExercise[] {
  const logged = entries(t, meso.id, week, day);
  const previous = previousSetIndex(t);
  return plan(t, meso.id, week, day).map((exercise) => {
    const slotId: string = exercise.slotId;
    const tgt = target(t, meso.id, week, slotId);
    const slotEntries = logged.filter((e) => e.slot_id === slotId);
    const prev = previous.get(exercise.id);
    // Without a target row the default is 3 sets. Logged sets beyond the plan (extra sets
    // from an earlier visit, or a plan later cut short) stay visible, and an exercise
    // always has at least one set so it can be opened.
    const planned = tgt ? tgt.reps.length : 3;
    const lastLogged = Math.max(
      -1,
      ...slotEntries.map((e) => Number(e.set_index)).filter(Number.isInteger),
    );
    const total = Math.max(planned + (extra[slotId] ?? 0), lastLogged + 1, 1);
    const sets: SetView[] = Array.from({ length: total }, (_, index) => {
      const entry = slotEntries.find((e) => e.set_index === index) ?? null;
      const recent = slotEntries
        .filter((e) => e.set_index < index && truth(e.done))
        .sort((a, b) => a.set_index - b.set_index)
        .at(-1);
      const targetReps = tgt?.reps[index] ?? null;
      const targetRir = tgt?.rir[index] ?? null;
      return {
        index,
        entry,
        done: !!entry && truth(entry.done),
        prefill: {
          weight: entry?.weight ?? recent?.weight ?? prev?.weight ?? 0,
          reps: entry?.reps ?? recent?.reps ?? prev?.reps ?? targetReps ?? 8,
          rir: entry?.rir ?? recent?.rir ?? prev?.rir ?? targetRir ?? 2,
        },
        targetReps,
        targetRir,
      };
    });
    return {
      exercise,
      slotId,
      sets,
      done: sets.filter((s) => s.done).length,
      total,
      planned,
    };
  });
}

export function firstOpenSet(
  view: SessionExercise[],
): { slotId: string; index: number } | null {
  for (const ex of view) {
    const open = ex.sets.find((s) => !s.done);
    if (open) return { slotId: ex.slotId, index: open.index };
  }
  return null;
}

export function dayTitle(t: Tables, meso: Row, day: number): string {
  return label(t, meso.id, day) || days[day];
}

export function nearestSession(
  t: Tables,
  meso: Row,
): { week: number; day: number } | null {
  const weeks = Number(meso.num_weeks) || 0;
  if (weeks <= 0) return null;
  for (let week = 0; week < weeks; week++)
    for (let day = 0; day < days.length; day++)
      if (plan(t, meso.id, week, day).length) return { week, day };
  return { week: weeks - 1, day: days.length - 1 };
}
