/** Parsing and display for the editable WK / SETS / REPS / RIR table. */
export type Field = "sets" | "reps" | "rir";
export type Target = { reps: number[]; rir: number[] };

/** One number when every set matches, otherwise the per-set list. */
export function show(xs: number[]): string {
  if (!xs.length) return "";
  return xs.every((x) => x === xs[0]) ? String(xs[0]) : xs.join(",");
}

export function cell(t: Target, field: Field): string {
  return field === "sets" ? String(t.reps.length) : show(field === "reps" ? t.reps : t.rir);
}

/** Whole numbers 0–99 separated by commas, dots or spaces; null when invalid. */
export function parseList(text: string): number[] | null {
  const parts = text.trim().split(/[\s,.;/]+/).filter(Boolean);
  if (!parts.length || parts.some((p) => !/^\d{1,2}$/.test(p))) return null;
  return parts.map(Number);
}

function resize(xs: number[], n: number, fallback: number): number[] {
  return Array.from({ length: n }, (_, i) => xs[i] ?? xs.at(-1) ?? fallback);
}

/**
 * Applies a cell edit. SETS resizes both lists (repeating the last set).
 * A single REPS or RIR value applies to every set; a list sets each set and
 * changes the set count to its length. Returns null for invalid input.
 */
export function edit(t: Target, field: Field, text: string): Target | null {
  const xs = parseList(text);
  if (!xs) return null;
  if (field === "sets") {
    if (xs.length !== 1 || xs[0] < 1 || xs[0] > 20) return null;
    return { reps: resize(t.reps, xs[0], 8), rir: resize(t.rir, xs[0], 2) };
  }
  const n = xs.length > 1 ? xs.length : Math.max(1, t.reps.length);
  const values = xs.length > 1 ? xs : resize(xs, n, 0);
  return field === "reps"
    ? { reps: values, rir: resize(t.rir, n, 2) }
    : { reps: resize(t.reps, n, 8), rir: values };
}
