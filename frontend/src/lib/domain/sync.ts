import type { Row } from "./training";

export type QueuedOp = { id: string; body?: { type?: string; payload?: Row }; type?: string };

const names: Record<string, string> = {
  getOrCreateSessionLog: "Session",
  upsertSetEntry: "Set",
  deleteSetEntry: "Delete set",
};

/** Readable type for a queued operation, e.g. "Set · Zercher Squat 100×8". */
export function describeOp(op: QueuedOp, exercises: Row[] = []): string {
  const type = op.body?.type || op.type || "Change";
  const p = op.body?.payload || {};
  const head = names[type] || type.replace(/([a-z])([A-Z])/g, "$1 $2").replace(/^./, (c) => c.toUpperCase());
  if (type === "upsertSetEntry") {
    const name = exercises.find((e) => e.id === p.exerciseId)?.name;
    const load = p.weight != null && p.reps != null ? `${p.weight}×${p.reps}` : "";
    return [head, [name, load].filter(Boolean).join(" ")].filter(Boolean).join(" · ");
  }
  return head;
}

/** Time a queued operation was made, when its payload records one. */
export function opTime(op: QueuedOp): string {
  const p = op.body?.payload || {};
  const raw = p.loggedAt ?? p.startedAt;
  if (raw == null) return "";
  const d = new Date(typeof raw === "number" && raw < 1e11 ? raw * 1000 : raw);
  return Number.isNaN(d.getTime())
    ? ""
    : d.toLocaleString(undefined, { month: "short", day: "numeric", hour: "2-digit", minute: "2-digit" });
}

/** Operations whose local copy cannot be kept: the server data they refer to changed. */
export const keepBlocked = ["program_changed", "dataset_changed", "deleted_reference", "result_unconfirmed"];

export const updateWarning =
  "Sync or export and resolve pending changes before updating. Your unsynced changes stay on this device after the reload.";

/**
 * Right-hand text for the Settings "Sync now" row. Anything still waiting outranks the time of
 * the last sync, because a sync can finish while a conflict or a queued change remains.
 */
export function syncDetail(
  s: { conflicts: unknown[]; connected: boolean; pending: number },
  lastSync: number | undefined,
  now: number,
): string {
  if (s.conflicts.length > 0) return `${s.conflicts.length} to review`;
  if (!s.connected) return s.pending > 0 ? `Offline · ${s.pending}` : "Offline";
  if (s.pending > 0) return `${s.pending} pending`;
  if (lastSync === undefined) return "synced";
  const minutes = Math.floor((now - lastSync) / 60000);
  return `synced ${minutes < 1 ? "just now" : `${minutes} min ago`}`;
}
