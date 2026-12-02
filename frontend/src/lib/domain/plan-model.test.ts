import { expect, it } from 'vitest';
import { fromDraft, fromReplica, laterTargetWeeks, setsPerMuscle, weeklySets, type PlanExercise } from './plan-model';
import { validateVolume, volumeLimits, normalizePlan, type Tables } from './training';

const meso = { id: 'm', name: 'Block', num_weeks: 3, deload_weeks: '2' };
const tables = (): Tables => ({
  exercises: [
    { id: 'e1', name: 'Bench', group: 'chest' },
    { id: 'e2', name: 'Row', group: 'back' },
  ],
  exercise_slots: [
    { id: 's1', exercise_id: 'e1' },
    { id: 's2', exercise_id: 'e2' },
  ],
  day_overrides: [
    { mesocycle_id: 'm', week_idx: -1, day_idx: 0, exercise_ids_csv: 's1' },
    { mesocycle_id: 'm', week_idx: 0, day_idx: 0, exercise_ids_csv: 's1,s2' },
    { mesocycle_id: 'm', week_idx: -1, day_idx: 2, exercise_ids_csv: 's2' },
  ],
  program_days: [{ mesocycle_id: 'm', day_idx: 0, label: 'Push' }],
  week_targets: [
    { mesocycle_id: 'm', week_idx: 0, slot_id: 's1', reps: '10,9,8,7', rir: '3,2,1,0' },
    { mesocycle_id: 'm', week_idx: 1, slot_id: 's1', reps: '10,9,8', rir: '3,2,1' },
    { mesocycle_id: 'm', week_idx: 0, slot_id: 's2', reps: '12,12', rir: '2,2' },
  ],
});

const draft = () =>
  normalizePlan({
    name: 'AI',
    numWeeks: 2,
    experience: 'beginner',
    goal: 'strength',
    days: [
      { label: 'Upper', exercises: [{ name: 'Bench', muscleGroup: 'chest', weekTargets: [{ weekIdx: 0, reps: [8, 8, 8], rir: [2, 2, 2] }] }] },
      { exercises: [] },
    ],
  });

it('fromDraft maps days, exercises and week targets', () => {
  const p = fromDraft(draft());
  expect(p).toMatchObject({ name: 'AI', numWeeks: 2, experience: 'beginner', goal: 'strength', currentWeek: null });
  expect(p.days.map((d) => [d.dayIdx, d.label, d.exercises.length])).toEqual([[0, 'Upper', 1], [1, 'Tuesday', 0]]);
  const e = p.days[0].exercises[0];
  expect(e).toMatchObject({ key: 'd0e0', exerciseId: null, name: 'Bench', group: 'chest' });
  expect(e.weeks).toHaveLength(2);
  expect(e.weeks[1]).toEqual({ weekIdx: 1, reps: [8, 8, 8], rir: [2, 2, 2] });
});

it('fromReplica applies day override for week 0', () => {
  const p = fromReplica(tables(), meso);
  expect(p).toMatchObject({ name: 'Block', numWeeks: 3, deloadWeeks: [2], experience: 'intermediate', goal: 'hypertrophy' });
  expect(p.days).toHaveLength(7);
  expect(p.days[0]).toMatchObject({ label: 'Push' });
  expect(p.days[0].exercises.map((e) => e.key)).toEqual(['s1', 's2']); // week-0 override
  expect(p.days[1]).toMatchObject({ label: 'Tuesday', exercises: [] });
  const bench = p.days[0].exercises[0];
  expect(bench).toMatchObject({ exerciseId: 'e1', name: 'Bench', group: 'chest' });
  expect(bench.weeks.map((w) => w.reps)).toEqual([[10, 9, 8, 7], [10, 9, 8], []]);
});

it('setsPerMuscle sums sets per group and flags low/high against volumeLimits', () => {
  const p = fromReplica(tables(), meso);
  const rows = setsPerMuscle(p, 0);
  const by = Object.fromEntries(rows.map((r) => [r.muscle, r]));
  expect(by.chest).toEqual({ muscle: 'chest', sets: 4, min: 8, max: 22, flag: 'low' });
  expect(by.back).toMatchObject({ sets: 4, flag: 'low' });
  expect(by.quads).toMatchObject({ sets: 0, flag: 'low' });
  // push chest over MRV
  p.days[0].exercises[0].weeks[0].reps = Array(25).fill(8);
  expect(setsPerMuscle(p, 0).find((r) => r.muscle === 'chest')).toMatchObject({ sets: 25, flag: 'high' });
  p.days[0].exercises[0].weeks[0].reps = Array(10).fill(8);
  expect(setsPerMuscle(p, 0).find((r) => r.muscle === 'chest')).toMatchObject({ sets: 10, flag: null });
  // week argument
  expect(setsPerMuscle(p, 1).find((r) => r.muscle === 'chest')!.sets).toBe(3);
});

it('setsPerMuscle handles unknown groups and empty plans without NaN', () => {
  const p = fromDraft(normalizePlan({ numWeeks: 0, days: [{ exercises: [{ name: 'X', muscleGroup: 'weird' }] }] }));
  const rows = setsPerMuscle(p);
  expect(rows.every((r) => Number.isFinite(r.sets))).toBe(true);
  expect(rows.find((r) => r.muscle === 'other')).toMatchObject({ min: 0, max: Infinity, flag: null });
  expect(weeklySets(p.days[0].exercises[0], 0)).toEqual([]);
});

it('weeklySets has one entry per week, zeros where no target', () => {
  const e: PlanExercise = {
    key: 'k', exerciseId: null, name: 'x', group: 'chest',
    weeks: [{ weekIdx: 0, reps: [8, 8], rir: [] }, { weekIdx: 2, reps: [8], rir: [] }],
  };
  expect(weeklySets(e, 4)).toEqual([2, 0, 1, 0]);
});

it('volumeLimits matches previous validateVolume thresholds', () => {
  expect(volumeLimits('intermediate', 'hypertrophy').chest).toEqual({ min: 8, max: 22 });
  expect(volumeLimits('beginner', 'hypertrophy').back).toEqual({ min: 7, max: 18 });
  expect(volumeLimits('advanced', 'strength').quads).toEqual({ min: 9, max: 25 });
  const data = { numWeeks: 1, days: [{ dayIdx: 0, exercises: [{ muscleGroup: 'chest', weekTargets: [{ weekIdx: 0, reps: Array(30).fill(8), rir: [] }] }] }] };
  const msgs = validateVolume(data).map((m) => m.message);
  expect(msgs).toContain('Chest: 30 sets — above MRV (~22).');
  expect(msgs).toContain('No Back work.');
});

it('laterTargetWeeks lists later weeks whose targets differ from the source week', () => {
  const e: PlanExercise = {
    key: 'k', exerciseId: null, name: 'Row', group: 'back',
    weeks: [
      { weekIdx: 0, reps: [8, 8], rir: [2, 2] },
      { weekIdx: 1, reps: [8, 8], rir: [2, 2] },
      { weekIdx: 2, reps: [8, 8], rir: [1, 1] },
      { weekIdx: 4, reps: [9, 8], rir: [2, 2] },
    ],
  };
  expect(laterTargetWeeks(e, 0, 5)).toEqual([2, 3, 4]);
  expect(laterTargetWeeks(e, 2, 5)).toEqual([3, 4]);
  expect(laterTargetWeeks(e, 4, 5)).toEqual([]);
});
