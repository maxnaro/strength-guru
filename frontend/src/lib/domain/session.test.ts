import { expect, it } from 'vitest';
import { dayTitle, firstOpenSet, nearestSession, previousSetIndex, sessionView } from './session';
import type { Tables } from './training';

const meso = { id: 'm', num_weeks: 2 };
const base = (): Tables => ({
  exercises: [
    { id: 'e1', name: 'Bench', group: 'chest' },
    { id: 'e2', name: 'Row', group: 'back' },
  ],
  exercise_slots: [
    { id: 's1', exercise_id: 'e1' },
    { id: 's2', exercise_id: 'e2' },
  ],
  day_overrides: [
    { mesocycle_id: 'm', week_idx: -1, day_idx: 1, exercise_ids_csv: 's1,s2' },
    { mesocycle_id: 'm', week_idx: -1, day_idx: 0, exercise_ids_csv: '' },
  ],
  program_days: [{ mesocycle_id: 'm', day_idx: 1, label: 'Push' }],
  week_targets: [
    { mesocycle_id: 'm', week_idx: 0, slot_id: 's1', reps: '10,9,8,7', rir: '3,2,1,0' },
    { mesocycle_id: 'm', week_idx: 0, slot_id: 's2', reps: '12,12', rir: '2,2' },
  ],
  session_logs: [{ id: 'cur', mesocycle_id: 'm', week_idx: 0, day_idx: 1 }],
  set_entries: [
    { session_id: 'old', exercise_id: 'e1', slot_id: 'x', set_index: 0, done: 1, weight: 50, reps: 5, rir: 4, logged_at: 100 },
    { session_id: 'old', exercise_id: 'e1', slot_id: 'x', set_index: 0, done: 1, weight: 60, reps: 6, rir: 3, logged_at: 200 },
    { session_id: 'cur', exercise_id: 'e1', slot_id: 's1', set_index: 0, done: 1, weight: 70, reps: 11, rir: 1, logged_at: 300 },
  ],
});

it('prefills from entry, then earlier set, then previous session, then target', () => {
  const t = base();
  // drop current set 0 from the previous lookup: previous = latest set 0 overall
  const [s1, s2] = sessionView(t, meso, 0, 1, {});
  expect(s1.sets[0].prefill).toEqual({ weight: 70, reps: 11, rir: 1 }); // entry
  expect(s1.sets[1].prefill).toEqual({ weight: 70, reps: 11, rir: 1 }); // earlier set
  t.set_entries = t.set_entries.filter((e) => e.session_id !== 'cur');
  expect(sessionView(t, meso, 0, 1, {})[0].sets[2].prefill).toEqual({ weight: 60, reps: 6, rir: 3 }); // previous
  expect(s2.sets[1].prefill).toEqual({ weight: 0, reps: 12, rir: 2 }); // target
});

it('defaults when no target and no history', () => {
  const t = base();
  t.week_targets = [];
  t.set_entries = [];
  const [s1] = sessionView(t, meso, 0, 1, {});
  expect(s1.total).toBe(3);
  expect(s1.sets[0]).toMatchObject({ targetReps: null, targetRir: null, prefill: { weight: 0, reps: 8, rir: 2 } });
});

it('extra sets append', () => {
  const [s1, s2] = sessionView(base(), meso, 0, 1, { s1: 1 });
  expect(s1.total).toBe(5);
  expect(s1.sets).toHaveLength(5);
  expect(s2.total).toBe(2);
});

it('firstOpenSet skips done sets and completed exercises', () => {
  const t = base();
  t.set_entries = [0, 1, 2, 3].map((i) => ({ session_id: 'cur', exercise_id: 'e1', slot_id: 's1', set_index: i, done: 1, weight: 1, reps: 1, rir: 1, logged_at: i }))
    .concat([{ session_id: 'cur', exercise_id: 'e2', slot_id: 's2', set_index: 0, done: 1, weight: 1, reps: 1, rir: 1, logged_at: 9 }]);
  expect(firstOpenSet(sessionView(t, meso, 0, 1, {}))).toEqual({ slotId: 's2', index: 1 });
});

it('firstOpenSet null when all done', () => {
  const t = base();
  t.set_entries = [
    ...[0, 1, 2, 3].map((i) => ({ session_id: 'cur', exercise_id: 'e1', slot_id: 's1', set_index: i, done: 1, weight: 1, reps: 1, rir: 1, logged_at: i })),
    ...[0, 1].map((i) => ({ session_id: 'cur', exercise_id: 'e2', slot_id: 's2', set_index: i, done: true, weight: 1, reps: 1, rir: 1, logged_at: i })),
  ];
  expect(firstOpenSet(sessionView(t, meso, 0, 1, {}))).toBeNull();
});

it('nearestSession returns first training day', () => {
  expect(nearestSession(base(), meso)).toEqual({ week: 0, day: 1 });
});

it('previousSetIndex picks latest done set 0; dayTitle falls back to weekday', () => {
  expect(previousSetIndex(base()).get('e1')?.weight).toBe(70);
  expect(dayTitle(base(), meso, 1)).toBe('Push');
  expect(dayTitle(base(), meso, 2)).toBe('Wednesday');
});

it('keeps logged sets beyond the target visible without extra sets', () => {
  const t = base();
  t.set_entries.push({ session_id: 'cur', exercise_id: 'e2', slot_id: 's2', set_index: 3, done: 1, weight: 40, reps: 10, rir: 1, logged_at: 400 });
  const s2 = sessionView(t, meso, 0, 1, {})[1];
  expect(s2.total).toBe(4);
  expect(s2.sets[3]).toMatchObject({ done: true, entry: { weight: 40 } });
  expect(s2.planned).toBe(2);
  // An extra set on top of logged ones still adds a row.
  expect(sessionView(t, meso, 0, 1, { s2: 3 })[1].total).toBe(5);
});

it('an empty reps target still gives one set', () => {
  const t = base();
  t.week_targets[1].reps = '';
  t.week_targets[1].rir = '';
  const s2 = sessionView(t, meso, 0, 1, {})[1];
  expect(s2.total).toBe(1);
  expect(s2.sets).toHaveLength(1);
  expect(firstOpenSet([s2])).toEqual({ slotId: 's2', index: 0 });
});
