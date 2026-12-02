import { describe, expect, it, vi } from 'vitest';
import { DraftEditor, ReplicaEditor } from './plan-adapters';
import { progression, type Row, type Tables } from './training';

const draft = (): Row => ({
  name: 'AI',
  numWeeks: 3,
  deloadWeeks: [2],
  days: [
    {
      label: 'Upper',
      exercises: [
        { name: 'Bench', muscleGroup: 'chest', weekTargets: [0, 1, 2].map((w) => ({ weekIdx: w, reps: [8 + w, 8 + w], rir: [2, 2] })) },
        { name: 'Row', muscleGroup: 'back', weekTargets: [0, 1, 2].map((w) => ({ weekIdx: w, reps: [10], rir: [1] })) },
      ],
    },
    { label: 'Legs', exercises: [{ name: 'Squat', muscleGroup: 'quads', weekTargets: [0, 1, 2].map((w) => ({ weekIdx: w, reps: [5, 5, 5], rir: [2, 2, 2] })) }] },
  ],
});
const make = () => {
  const review = draft();
  const onChange = vi.fn();
  return { review, onChange, ed: new DraftEditor(review, onChange) };
};

describe('DraftEditor', () => {
  it('draft setTarget week changes only that week', async () => {
    const { ed } = make();
    await ed.setTarget(0, 'd0e0', 1, [12, 12, 12], [3, 3, 3], 'week');
    const w = ed.view().days[0].exercises[0].weeks;
    expect(w[0].reps).toEqual([8, 8]);
    expect(w[1].reps).toEqual([12, 12, 12]);
    expect(w[2].reps).toEqual([10, 10]);
  });
  it('draft setTarget forward changes that week and later', async () => {
    const { ed } = make();
    await ed.setTarget(0, 'd0e0', 1, [12], [3], 'forward');
    const w = ed.view().days[0].exercises[0].weeks;
    expect(w.map((x) => x.reps)).toEqual([[8, 8], [12], [12]]);
  });
  it('draft fillDown copies the week to later weeks', async () => {
    const { ed } = make();
    await ed.fillDown(0, 'd0e0', 0);
    expect(ed.view().days[0].exercises[0].weeks.map((x) => x.reps)).toEqual([[8, 8], [8, 8], [8, 8]]);
  });
  it('draft swapDays swaps exercises and labels', async () => {
    const { ed } = make();
    await ed.swapDays(0, 1);
    const v = ed.view();
    expect(v.days[0].label).toBe('Legs');
    expect(v.days[0].exercises.map((e) => e.name)).toEqual(['Squat']);
    expect(v.days[1].label).toBe('Upper');
    expect(v.days[1].exercises).toHaveLength(2);
  });
  it('draft setNumWeeks extends by copying last week', async () => {
    const { ed } = make();
    await ed.setNumWeeks(5);
    const w = ed.view().days[0].exercises[0].weeks;
    expect(w).toHaveLength(5);
    expect(w[4].reps).toEqual([10, 10]);
    await ed.setNumWeeks(2);
    expect(ed.view().days[0].exercises[0].weeks).toHaveLength(2);
    expect(ed.view().deloadWeeks).toEqual([]);
  });
  it('draft applyProgression matches progression()', async () => {
    const { ed } = make();
    const sets = [{ startReps: 8, endReps: 12, startRir: 3, endRir: 1 }];
    await ed.applyProgression(0, 'd0e1', sets);
    const exp = progression(sets, 3, [2]);
    expect(ed.view().days[0].exercises[1].weeks).toEqual(exp.map((t) => ({ weekIdx: t.weekIdx, reps: t.reps, rir: t.rir })));
  });
  it('draft deleteWeek and toggleDeload reindex', async () => {
    const { ed } = make();
    await ed.deleteWeek(0);
    expect(ed.view().numWeeks).toBe(2);
    expect(ed.view().deloadWeeks).toEqual([1]);
    await ed.toggleDeload(1);
    expect(ed.view().deloadWeeks).toEqual([]);
  });
  it('draft add, move, remove, duplicate, clear and rename', async () => {
    const { ed } = make();
    await ed.addExercise(1, { name: 'Lunge', group: 'quads' });
    expect(ed.view().days[1].exercises.map((e) => e.name)).toEqual(['Squat', 'Lunge']);
    await ed.moveExercise(1, 'd1e1', 0);
    expect(ed.view().days[1].exercises.map((e) => e.name)).toEqual(['Lunge', 'Squat']);
    await ed.removeExercise(1, 'd1e0');
    expect(ed.view().days[1].exercises.map((e) => e.name)).toEqual(['Squat']);
    await ed.duplicateDay(0, 1);
    expect(ed.view().days[1].exercises.map((e) => e.name)).toEqual(['Bench', 'Row']);
    await ed.clearDay(0);
    expect(ed.view().days[0].exercises).toEqual([]);
    await ed.renameDay(0, 'Pull');
    expect(ed.view().days[0].label).toBe('Pull');
    await ed.rename('New');
    expect(ed.view().name).toBe('New');
  });
  it('draft resetDay clears exercises and label', async () => {
    const { ed, onChange, review } = make();
    await ed.resetDay(0);
    expect(review.days[0].exercises).toEqual([]);
    expect(review.days[0].label).toBeNull();
    expect(ed.view().days[0].exercises).toEqual([]);
    expect(onChange).toHaveBeenCalledTimes(1);
  });
  it('draft swapDays(a, a) is a no-op', async () => {
    const { ed, onChange } = make();
    await ed.swapDays(0, 0);
    expect(onChange).not.toHaveBeenCalled();
    expect(ed.view().days[0].exercises).toHaveLength(2);
  });
  it('draft calls onChange', async () => {
    const { ed, onChange, review } = make();
    await ed.rename('X');
    await ed.clearDay(0);
    expect(onChange).toHaveBeenCalledTimes(2);
    expect(onChange).toHaveBeenLastCalledWith(review);
  });
});

const meso = { id: 'm', name: 'Block', num_weeks: 3, deload_weeks: '2' };
const tables = (): Tables => ({
  exercises: [{ id: 'e1', name: 'Bench', group: 'chest' }, { id: 'e2', name: 'Row', group: 'back' }],
  exercise_slots: [{ id: 's1', exercise_id: 'e1' }, { id: 's2', exercise_id: 'e2' }],
  day_overrides: [{ mesocycle_id: 'm', week_idx: -1, day_idx: 0, exercise_ids_csv: 's1,s2' }],
  program_days: [],
  week_targets: [{ mesocycle_id: 'm', week_idx: 0, slot_id: 's1', reps: '10,9', rir: '3,2' }],
});
const rig = (impl?: (type: string, payload: unknown) => any) => {
  const calls: [string, any][] = [];
  const command = vi.fn(async (type: string, payload: any) => {
    calls.push([type, payload]);
    if (impl) return impl(type, payload);
    if (type === 'findOrCreateExerciseByName') return { id: 'e9' };
    if (type === 'createExerciseSlot') return { id: 's9' };
  });
  return { calls, command, ed: new ReplicaEditor(tables, () => meso, command) };
};

describe('ReplicaEditor', () => {
  it('replica meso-level commands', async () => {
    const { ed, calls } = rig();
    await ed.rename('B2');
    await ed.setNumWeeks(4);
    await ed.toggleDeload(1);
    await ed.deleteWeek(2);
    await ed.setCurrentWeek!(1);
    expect(calls).toEqual([
      ['renameMeso', { id: 'm', name: 'B2', newName: 'B2' }],
      ['setMesoNumWeeks', { id: 'm', numWeeks: 4 }],
      ['toggleDeloadWeek', { mesoId: 'm', weekIdx: 1 }],
      ['deleteWeek', { mesoId: 'm', weekIdx: 2 }],
      ['setMesoCurrentWeek', { id: 'm', targetWeekIdx: 1 }],
    ]);
  });
  it('replica day commands', async () => {
    const { ed, calls } = rig();
    await ed.renameDay(0, ' Push ');
    await ed.renameDay(1, null);
    await ed.swapDays(0, 2);
    await ed.duplicateDay(0, 3);
    await ed.clearDay(0);
    expect(calls).toEqual([
      ['upsertProgramDay', { mesoId: 'm', dayIdx: 0, label: 'Push' }],
      ['upsertProgramDay', { mesoId: 'm', dayIdx: 1, label: null }],
      ['swapDays', { mesoId: 'm', fromIdx: 0, toIdx: 2, dayA: 0, dayB: 2 }],
      ['duplicateDay', { mesoId: 'm', fromIdx: 0, toIdx: 3, dayA: 0, dayB: 3 }],
      ['clearDay', { mesoId: 'm', dayIdx: 0 }],
    ]);
  });
  it('replica resetDay sends clearProgramDay', async () => {
    const { ed, calls } = rig();
    await ed.resetDay(2);
    expect(calls).toEqual([['clearProgramDay', { mesoId: 'm', dayIdx: 2 }]]);
  });
  it('replica swapDays(a, a) and deleteWeek on last week send nothing', async () => {
    const { ed, calls } = rig();
    await ed.swapDays(1, 1);
    const one = new ReplicaEditor(tables, () => ({ ...meso, num_weeks: 1 }), ed['command']);
    await one.deleteWeek(0);
    expect(calls).toEqual([]);
  });
  it('replica addExercise issues findOrCreate, createExerciseSlot, setDayOverride', async () => {
    const { ed, calls } = rig();
    await ed.addExercise(0, { name: ' Fly ', group: 'chest' });
    expect(calls).toEqual([
      ['findOrCreateExerciseByName', { name: 'Fly', group: 'chest' }],
      ['createExerciseSlot', { mesoId: 'm', exerciseId: 'e9' }],
      ['setWeekForwardOverride', { mesoId: 'm', fromWeek: 0, numWeeks: 3, dayIdx: 0, slotIds: ['s1', 's2', 's9'] }],
      ['setDayOverride', { mesoId: 'm', weekIdx: -1, dayIdx: 0, slotIds: ['s1', 's2', 's9'] }],
    ]);
  });
  it('replica removeExercise and moveExercise set new slot order', async () => {
    const a = rig();
    await a.ed.removeExercise(0, 's1');
    expect(a.calls.at(-1)).toEqual(['setDayOverride', { mesoId: 'm', weekIdx: -1, dayIdx: 0, slotIds: ['s2'] }]);
    const b = rig();
    await b.ed.moveExercise(0, 's1', 1);
    expect(b.calls.at(-1)).toEqual(['setDayOverride', { mesoId: 'm', weekIdx: -1, dayIdx: 0, slotIds: ['s2', 's1'] }]);
  });
  it('replica edits the week-1 list the view shows, not the most common list', async () => {
    const t = tables();
    t.day_overrides = [
      { mesocycle_id: 'm', week_idx: 0, day_idx: 0, exercise_ids_csv: 's2,s1' },
      { mesocycle_id: 'm', week_idx: 1, day_idx: 0, exercise_ids_csv: 's1,s2' },
      { mesocycle_id: 'm', week_idx: 2, day_idx: 0, exercise_ids_csv: 's1,s2' },
    ];
    const calls: [string, any][] = [];
    const ed = new ReplicaEditor(() => t, () => meso, async (type, payload) => {
      calls.push([type, payload]);
      return { id: type === 'createExerciseSlot' ? 's9' : 'e9' };
    });
    expect(ed.view().days[0].exercises.map((e) => e.key)).toEqual(['s2', 's1']);
    await ed.addExercise(0, { name: 'Fly', group: 'chest' });
    expect(calls.at(-1)).toEqual(['setDayOverride', { mesoId: 'm', weekIdx: -1, dayIdx: 0, slotIds: ['s2', 's1', 's9'] }]);
  });
  it('replica customListWeeks lists later weeks with their own exercise list', () => {
    const t = tables();
    t.day_overrides = [
      { mesocycle_id: 'm', week_idx: -1, day_idx: 0, exercise_ids_csv: 's1,s2' },
      { mesocycle_id: 'm', week_idx: 0, day_idx: 0, exercise_ids_csv: 's1,s2' },
      { mesocycle_id: 'm', week_idx: 1, day_idx: 0, exercise_ids_csv: 's1,s2' },
      { mesocycle_id: 'm', week_idx: 2, day_idx: 0, exercise_ids_csv: 's2' },
      { mesocycle_id: 'm', week_idx: 2, day_idx: 1, exercise_ids_csv: 's2' },
      { mesocycle_id: 'other', week_idx: 1, day_idx: 0, exercise_ids_csv: 's2' },
    ];
    const ed = new ReplicaEditor(() => t, () => meso, async () => {});
    expect(ed.customListWeeks(0)).toEqual([2]);
    expect(ed.customListWeeks(1)).toEqual([2]);
    expect(ed.customListWeeks(3)).toEqual([]);
  });
  it('replica setTarget week and forward, fillDown', async () => {
    const { ed, calls } = rig();
    await ed.setTarget(0, 's1', 1, [8], [2], 'week');
    await ed.setTarget(0, 's1', 1, [8], [2], 'forward');
    await ed.fillDown(0, 's1', 0);
    const p = (w: number, reps: number[], rir: number[]) => ({ mesoId: 'm', weekIdx: w, fromWeekIdx: w, numWeeks: 3, slotId: 's1', reps, rir });
    expect(calls).toEqual([
      ['upsertWeekTarget', p(1, [8], [2])],
      ['applyWeekTargetForward', p(1, [8], [2])],
      ['applyWeekTargetForward', p(0, [10, 9], [3, 2])],
    ]);
  });
  it('replica applyProgression', async () => {
    const { ed, calls } = rig();
    const sets = [{ startReps: 8, endReps: 12, startRir: 3, endRir: 1 }];
    await ed.applyProgression(0, 's1', sets);
    expect(calls).toEqual([['applyExerciseProgression', { mesoId: 'm', numWeeks: 3, slotId: 's1', sets, deloadWeeks: [2] }]]);
  });
  it('replica swapExerciseAllWeeks follows the program-scope sequence', async () => {
    const { ed, calls } = rig();
    await ed.swapExerciseAllWeeks!(0, 's1', { id: 'e5' });
    expect(calls).toEqual([
      ['createExerciseSlot', { mesoId: 'm', exerciseId: 'e5' }],
      ['applyWeekTargetForward', { mesoId: 'm', weekIdx: 0, fromWeekIdx: 0, numWeeks: 3, slotId: 's9', reps: [10, 9], rir: [3, 2] }],
      ['setWeekForwardOverride', { mesoId: 'm', weekIdx: 0, fromWeek: 0, numWeeks: 3, dayIdx: 0, slotIds: ['s9', 's2'] }],
      ['setDayOverride', { mesoId: 'm', weekIdx: -1, dayIdx: 0, slotIds: ['s9', 's2'] }],
    ]);
  });
  it('replica propagates command errors', async () => {
    const msg = 'Resolve pending workout changes before editing programs.';
    const { ed } = rig(() => {
      throw new Error(msg);
    });
    await expect(ed.rename('x')).rejects.toThrow(msg);
    await expect(ed.addExercise(0, { name: 'a', group: 'chest' })).rejects.toThrow(msg);
  });
});
