import { describe, expect, it } from 'vitest'
import { exerciseSessions, historyIndex, series, stats } from './history'
import type { Tables } from './training'

const at = (y: number, m: number, d: number, h = 12) => new Date(y, m - 1, d, h).getTime()
const set = (sid: string, ex: string, i: number, weight: number, reps: number, rir: number | null, ts: number, done = 1) => ({
  session_id: sid, exercise_id: ex, slot_id: 's', set_index: i, done, weight, reps, rir, logged_at: ts,
})

const fixture = (): Tables => ({
  exercises: [
    { id: 'e1', name: 'Bench', group: 'chest' },
    { id: 'e2', name: 'Row', group: 'back' },
    { id: 'e3', name: 'Squat', group: 'quads' },
  ],
  mesocycles: [
    { id: 'm1', name: 'A', start_date: at(2026, 10, 5), is_active: 0, num_weeks: 8, deload_weeks: '3,8' },
    { id: 'm2', name: 'B', start_date: at(2026, 11, 2), is_active: 1, num_weeks: 8, deload_weeks: '' },
  ],
  session_logs: [
    { id: 'a', mesocycle_id: 'm1', week_idx: 0, day_idx: 0 },
    { id: 'b', mesocycle_id: 'm1', week_idx: 3, day_idx: 0 }, // deload (week 3)
    { id: 'c', mesocycle_id: 'm2', week_idx: 0, day_idx: 0 },
    { id: 'gone', mesocycle_id: 'deleted', week_idx: 3, day_idx: 0 },
  ],
  set_entries: [
    set('a', 'e1', 0, 100, 8, 3, at(2026, 10, 5)),
    set('a', 'e1', 1, 0, 12, 3, at(2026, 10, 5)), // zero weight excluded
    set('a', 'e1', 2, 200, 5, 0, at(2026, 10, 5), 0), // not done
    set('b', 'e1', 0, 120, 5, null, at(2026, 10, 26)),
    set('c', 'e1', 0, 110, 8, 2, at(2026, 11, 2)),
    set('c', 'e2', 0, 60, 10, 1, at(2026, 11, 2)),
    set('b', 'e2', 0, 80, 5, 1, at(2026, 10, 26)),
    set('gone', 'e3', 0, 150, 5, 2, at(2026, 11, 20)),
  ],
})
const now = new Date(2026, 11, 2, 12)

describe('history', () => {
  it('e1rm excludes deload and zero-weight sets', () => {
    const t = fixture()
    const s = exerciseSessions(t, 'e1')
    expect(s.map((x) => x.sessionId)).toEqual(['c', 'b', 'a'])
    expect(s.find((x) => x.sessionId === 'b')!.deload).toBe(true)
    expect(s.find((x) => x.sessionId === 'a')!.sets).toHaveLength(2)
    const pts = series(s, 'e1rm', 'all', now)
    expect(pts).toHaveLength(2)
    expect(pts[0].y).toBeCloseTo(100 * (1 + 11 / 30), 2) // 136.67
    expect(pts[1].y).toBeCloseTo(110 * (1 + 10 / 30), 2) // 146.67
    expect(pts.every((p) => Number.isFinite(p.y))).toBe(true)
  })

  it('heaviest is a step series', () => {
    const s = exerciseSessions(fixture(), 'e1')
    const pts = series(s, 'heaviest', 'all', now)
    expect(pts.map((p) => p.y)).toEqual([100, 120, 120])
    expect(pts.map((p) => p.deload)).toEqual([false, true, false])
  })

  it('volume groups by Monday week', () => {
    // Sun 29 Nov 23:00 and Mon 30 Nov 00:30 are different weeks; Mon+Wed share one.
    const t: Tables = {
      exercises: [{ id: 'e1', name: 'Bench', group: 'chest' }],
      mesocycles: [],
      session_logs: [1, 2, 3, 4].map((n) => ({ id: 's' + n, mesocycle_id: 'x', week_idx: 0, day_idx: n })),
      set_entries: [
        set('s1', 'e1', 0, 100, 5, 0, new Date(2026, 10, 29, 23).getTime()),
        set('s2', 'e1', 0, 100, 5, 0, new Date(2026, 10, 30, 0, 30).getTime()),
        set('s3', 'e1', 0, 50, 10, 0, new Date(2026, 11, 2, 9).getTime()),
        set('s3', 'e1', 1, 50, 10, 0, new Date(2026, 11, 2, 9).getTime()),
        set('s4', 'e1', 0, 10, 1, 0, new Date(2026, 10, 25, 9).getTime()),
      ],
    }
    const s = exerciseSessions(t, 'e1')
    const vol = series(s, 'volume', 'all', now)
    expect(vol.map((p) => p.y)).toEqual([510, 1500])
    expect(vol.map((p) => p.x.getTime())).toEqual([
      new Date(2026, 10, 23).getTime(),
      new Date(2026, 10, 30).getTime(),
    ])
    expect(series(s, 'sets', 'all', now).map((p) => p.y)).toEqual([2, 3])
  })

  it('changePct null with one point', () => {
    expect(stats([{ x: now, y: 100, deload: false }])).toEqual({ now: 100, best: 100, changePct: null })
    expect(stats([])).toEqual({ now: null, best: null, changePct: null })
    expect(stats([{ x: now, y: 100, deload: false }, { x: now, y: 110, deload: false }]).changePct).toBe(10)
  })

  it('single session and deload-only', () => {
    const t = fixture()
    // e2: one normal session + one deload; e3: deleted meso -> single non-deload session
    const e2 = series(exerciseSessions(t, 'e2'), 'e1rm', 'all', now)
    expect(e2).toHaveLength(1)
    expect(stats(e2).changePct).toBeNull()
    t.set_entries = t.set_entries.filter((e) => !(e.exercise_id === 'e2' && e.session_id === 'c'))
    const deloadOnly = series(exerciseSessions(t, 'e2'), 'e1rm', 'all', now)
    expect(deloadOnly).toHaveLength(0)
    expect(stats(deloadOnly)).toEqual({ now: null, best: null, changePct: null })
    const idx = historyIndex(t, 'all', now).find((r) => r.exerciseId === 'e2')!
    expect(idx.e1rm).toBeNull()
    expect(idx.changePct).toBeNull()
    expect(idx.stalled).toBe(false)
    expect(idx.spark).toEqual([])
  })

  it('stalled after three flat weeks', () => {
    const mk = (weights: number[]): Tables => ({
      exercises: [{ id: 'e1', name: 'Bench', group: 'chest' }],
      mesocycles: [],
      session_logs: weights.map((_, i) => ({ id: 's' + i, mesocycle_id: 'x', week_idx: i, day_idx: 0 })),
      set_entries: weights.map((w, i) => set('s' + i, 'e1', 0, w, 5, 0, at(2026, 11, 2 + 7 * (i - 4)))),
    })
    const stalled = (w: number[]) => historyIndex(mk(w), 'all', now)[0].stalled
    expect(stalled([100, 110, 105, 110, 108])).toBe(true) // last 3 max 110 <= 110
    expect(stalled([100, 110, 105, 111, 108])).toBe(false)
    expect(stalled([100, 100, 100])).toBe(false) // nothing before
    expect(historyIndex(mk([100, 110, 105, 110, 108]), 'all', now)[0].spark).toHaveLength(5)
  })

  it('index shows the latest e1RM when nothing falls in the range', () => {
    const t = fixture()
    const all = historyIndex(t, 'all', now).find((r) => r.exerciseId === 'e1')!
    const later = new Date(now.getTime() + 2 * 365 * 24 * 3600 * 1000)
    const old = historyIndex(t, '9w', later).find((r) => r.exerciseId === 'e1')!
    expect(old.e1rm).toBe(all.e1rm)
    expect(old.e1rm).not.toBeNull()
    expect(old.changePct).toBeNull()
    expect(old.spark).toEqual([])
  })

  it('merges across plans by exercise_id', () => {
    const s = exerciseSessions(fixture(), 'e1')
    expect(new Set(s.map((x) => x.mesoId))).toEqual(new Set(['m1', 'm2']))
    expect(series(s, 'e1rm', 'block', now, { id: 'm2' })).toHaveLength(1)
    expect(series(s, 'e1rm', '9w', now)).toHaveLength(2)
    expect(series(s, 'e1rm', '9w', new Date(2026, 11, 2, 12 + 24 * 70))).toHaveLength(0)
    const idx = historyIndex(fixture(), 'all', now)
    expect(idx.map((r) => r.exerciseId)).toEqual(['e1', 'e2', 'e3'])
    expect(idx[0].changePct).toBe(7)
    expect(idx[0].group).toBe('chest')
  })

  it('missing meso treated as non-deload', () => {
    const s = exerciseSessions(fixture(), 'e3')
    expect(s).toHaveLength(1)
    expect(s[0].deload).toBe(false)
    const pts = series(s, 'e1rm', 'all', now)
    expect(pts).toHaveLength(1)
    expect(pts[0].y).toBeCloseTo(150 * (1 + 7 / 30), 2)
  })
})
