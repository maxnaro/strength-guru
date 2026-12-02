import {
  dateValue,
  estimate1Rm,
  list,
  truth,
  type Row,
  type Tables,
} from "./training";

export type HSet = { weight: number; reps: number; rir: number };
export type HSession = {
  sessionId: string;
  date: Date;
  mesoId: string;
  week: number;
  day: number;
  deload: boolean;
  sets: HSet[];
};
export type Metric = "e1rm" | "heaviest" | "volume" | "sets";
export type Range = "9w" | "block" | "3m" | "1y" | "all";
export type Point = { x: Date; y: number; deload: boolean };
export type HistoryRow = {
  exerciseId: string;
  name: string;
  group: string;
  e1rm: number | null;
  changePct: number | null;
  stalled: boolean;
  spark: number[];
  lastAt: Date;
};

const num = (v: any) => (Number.isFinite(Number(v)) ? Number(v) : 0);

/** Done sets of one exercise grouped by session, newest first. A session's date is its latest set's logged_at. */
export function exerciseSessions(t: Tables, exerciseId: string): HSession[] {
  const logs = new Map<string, Row>();
  for (const l of t.session_logs || []) logs.set(l.id, l);
  const mesos = new Map<string, Row>();
  for (const m of t.mesocycles || []) mesos.set(m.id, m);
  const groups = new Map<string, { time: number; sets: HSet[] }>();
  for (const e of t.set_entries || []) {
    if (e.exercise_id !== exerciseId || !truth(e.done)) continue;
    const time = dateValue(e.logged_at).getTime();
    const g = groups.get(e.session_id) ?? { time: -Infinity, sets: [] };
    g.time = Math.max(g.time, Number.isNaN(time) ? -Infinity : time);
    g.sets.push({ weight: num(e.weight), reps: num(e.reps), rir: num(e.rir) });
    groups.set(e.session_id, g);
  }
  const out: HSession[] = [];
  for (const [sessionId, g] of groups) {
    if (g.time === -Infinity) continue;
    const log = logs.get(sessionId);
    const meso = log ? mesos.get(log.mesocycle_id) : undefined;
    const week = log ? num(log.week_idx) : -1;
    out.push({
      sessionId,
      date: new Date(g.time),
      mesoId: log?.mesocycle_id ?? "",
      week,
      day: log ? num(log.day_idx) : -1,
      deload: meso ? list(meso.deload_weeks).includes(week) : false,
      sets: g.sets,
    });
  }
  return out.sort((a, b) => b.date.getTime() - a.date.getTime());
}

/** Monday 00:00 local time of the calendar week containing d. */
function mondayOf(d: Date): Date {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate() - ((d.getDay() + 6) % 7));
}

function cutoff(range: Range, now: Date): Date | null {
  if (range === "9w")
    return new Date(now.getFullYear(), now.getMonth(), now.getDate() - 63, now.getHours(), now.getMinutes(), now.getSeconds(), now.getMilliseconds());
  if (range === "3m") {
    const d = new Date(now);
    d.setMonth(d.getMonth() - 3);
    return d;
  }
  if (range === "1y") {
    const d = new Date(now);
    d.setFullYear(d.getFullYear() - 1);
    return d;
  }
  return null;
}

function inRange(s: HSession[], range: Range, now: Date, activeMeso?: Row) {
  const from = cutoff(range, now);
  return s
    .filter((x) => {
      if (range === "all") return true;
      if (range === "block") return !!activeMeso && x.mesoId === activeMeso.id;
      return x.date >= from! && x.date <= now;
    })
    .sort((a, b) => a.date.getTime() - b.date.getTime());
}

/** Chronological (oldest first) points for the metric within the range. */
export function series(
  sessions: HSession[],
  metric: Metric,
  range: Range,
  now: Date,
  activeMeso?: Row,
): Point[] {
  const rows = inRange(sessions, range, now, activeMeso);
  if (metric === "e1rm") {
    const pts: Point[] = [];
    for (const s of rows) {
      if (s.deload) continue;
      const vals = s.sets
        .filter((x) => x.weight > 0 && x.reps > 0)
        .map((x) => estimate1Rm(x.weight, x.reps, x.rir ?? 0, "epley"));
      if (vals.length) pts.push({ x: s.date, y: Math.max(...vals), deload: false });
    }
    return pts;
  }
  if (metric === "heaviest") {
    const pts: Point[] = [];
    let run = 0;
    for (const s of rows) {
      const w = Math.max(0, ...s.sets.filter((x) => x.reps > 0).map((x) => x.weight));
      if (w <= 0) continue;
      run = Math.max(run, w);
      pts.push({ x: s.date, y: run, deload: s.deload });
    }
    return pts;
  }
  const weeks = new Map<number, Point>();
  for (const s of rows) {
    const y =
      metric === "sets"
        ? s.sets.length
        : s.sets.reduce((a, x) => a + x.weight * x.reps, 0);
    const mon = mondayOf(s.date);
    const p = weeks.get(mon.getTime()) ?? { x: mon, y: 0, deload: false };
    p.y += y;
    p.deload = p.deload || s.deload;
    weeks.set(mon.getTime(), p);
  }
  return [...weeks.values()].sort((a, b) => a.x.getTime() - b.x.getTime());
}

export function stats(points: Point[]): {
  now: number | null;
  best: number | null;
  changePct: number | null;
} {
  if (!points.length) return { now: null, best: null, changePct: null };
  const first = points[0].y,
    last = points[points.length - 1].y;
  return {
    now: last,
    best: Math.max(...points.map((p) => p.y)),
    changePct:
      points.length < 2 || first === 0
        ? null
        : Math.round(((last - first) / first) * 100),
  };
}

function isStalled(points: Point[]): boolean {
  const byWeek = new Map<number, number>();
  for (const p of points) {
    const k = mondayOf(p.x).getTime();
    byWeek.set(k, Math.max(byWeek.get(k) ?? 0, p.y));
  }
  const maxes = [...byWeek.entries()].sort((a, b) => a[0] - b[0]).map((e) => e[1]);
  if (maxes.length < 4) return false; // need 3 recent weeks plus something earlier to compare
  const recent = Math.max(...maxes.slice(-3));
  const before = Math.max(...maxes.slice(0, -3));
  return recent <= before;
}

export function historyIndex(t: Tables, range: Range, now: Date): HistoryRow[] {
  const active = (t.mesocycles || []).find((m) => truth(m.is_active));
  const out: HistoryRow[] = [];
  for (const ex of t.exercises || []) {
    const sessions = exerciseSessions(t, ex.id);
    if (!sessions.length) continue;
    const pts = series(sessions, "e1rm", range, now, active);
    const st = stats(pts);
    out.push({
      exerciseId: ex.id,
      name: ex.name,
      group: ex.group,
      // Current e1RM is the latest one ever, so an exercise not done lately still shows it;
      // change, stalled and the sparkline stay within the range.
      e1rm: st.now ?? series(sessions, "e1rm", "all", now, active).at(-1)?.y ?? null,
      changePct: st.changePct,
      stalled: isStalled(pts),
      spark: pts.slice(-9).map((p) => p.y),
      lastAt: sessions[0].date,
    });
  }
  return out.sort((a, b) =>
    a.changePct === null || b.changePct === null
      ? (a.changePct === null ? 1 : 0) - (b.changePct === null ? 1 : 0)
      : b.changePct - a.changePct,
  );
}
