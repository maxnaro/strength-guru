import { v5 as uuidv5 } from "uuid";
import type { AccountConnection } from "./account";

type Row = Record<string, any>;
type Tables = Record<string, Row[]>;
type CommandBody = {
  operationId: string;
  epoch: string;
  type: string;
  payload: Row;
  /** Absent for logged workouts and in commands from older versions. */
  resource?: string;
  expectedRevision: number;
  expectedProgramRevision?: number;
};
type Queued = {
  id: string;
  resource: string;
  body: CommandBody;
  state: "pending" | "conflict" | "accepted";
  sent: boolean;
  sessionId?: string;
  deletedWeeks?: string;
  error?: string;
  code?: string;
  response?: { result: any; resource: string; revision: number };
};
type Replica = {
  epoch?: string;
  cursor?: number;
  tables: Tables;
  revisions: Record<string, number>;
  outbox: Queued[];
  restorePending?: string;
  restoreToken?: string;
  results?: Row;
  resultSignatures?: Record<string, string>;
  resultEpochs?: Record<string, string>;
  resultBodies?: Record<string, CommandBody>;
  resultDeletedWeeks?: Record<string, string>;
  tableGeneration?: number;
  legacyAdopted?: boolean;
};
export type Conflict = Queued & {
  localValue: Row | null;
  serverValue: Row | null;
  result?: any;
};
export type TrainingState = {
  tables: Tables;
  ready: boolean;
  connected: boolean;
  pending: number;
  conflicts: Conflict[];
  error?: string;
  epoch?: string;
};

const keys: Record<string, string[]> = {
  mesocycles: ["id"],
  exercises: ["id"],
  exercise_slots: ["id"],
  week_targets: ["mesocycle_id", "week_idx", "slot_id"],
  program_days: ["mesocycle_id", "day_idx"],
  day_overrides: ["mesocycle_id", "week_idx", "day_idx"],
  session_logs: ["id"],
  set_entries: ["id"],
  settings: ["key"],
};
const logging = new Set([
  "getOrCreateSessionLog",
  "upsertSetEntry",
  "deleteSetEntry",
  "setWorkoutSupersets",
]);
/** A change the server turned down and that is no longer pending. */
export class RefusedChange extends Error {}
const refusable = new Set([
  "acceptDeload",
  "undoDeload",
  "deleteWeek",
  "rateWeek",
  "saveWeeklyReview",
]);
const namespace = "6ba7b811-9dad-11d1-80b4-00c04fd430c8";
const emptyTables = (): Tables =>
  Object.fromEntries(Object.keys(keys).map((k) => [k, []]));
const emptyReplica = (): Replica => ({
  tables: emptyTables(),
  revisions: {},
  outbox: [],
});
const clone = <T>(v: T): T => structuredClone(v);
const idForSession = (p: Row, suffix = 0) =>
  uuidv5(
    `strength-guru/session/${p.mesoId}/${p.weekIdx}/${p.dayIdx}${
      suffix === 0 ? "" : `/${suffix}`
    }`,
    namespace,
  );
function unusedSessionId(p: Row, sessionLogs: Row[]): string {
  const taken = new Set(sessionLogs.map((r) => r.id));
  for (let suffix = 0; ; suffix++) {
    const id = idForSession(p, suffix);
    if (!taken.has(id)) return id;
  }
}
const idForSet = (p: Row) =>
  uuidv5(
    `strength-guru/set/${p.sessionId}/${p.slotId}/${p.setIndex}`,
    namespace,
  );
function redirectToSession(
  queued: Queued[],
  old: string,
  actual: string,
  r: Replica,
) {
  const redirected = new Set<string>();
  for (const q of queued) {
    const [kind, sessionId, slotId, setIndex] = q.resource.split(":");
    if (kind !== "set" || sessionId !== old) continue;
    const p = q.body.payload;
    const target = `set:${actual}:${slotId}:${setIndex}`;
    if (q.body.type === "upsertSetEntry") {
      redirected.add(q.resource);
      p.sessionId = actual;
    } else {
      if (!redirected.has(q.resource)) continue;
      p.id = idForSet({ sessionId: actual, slotId, setIndex });
      p.resource = target;
    }
    q.resource = target;
    q.body.expectedRevision = r.revisions[target] || 0;
  }
}
const seconds = (date: string) => Math.floor(new Date(date).getTime() / 1000);
const rowSession = (r: Row) => ({
  id: r.id,
  mesocycleId: r.mesocycle_id,
  weekIdx: r.week_idx,
  dayIdx: r.day_idx,
  startedAt:
    r.started_at == null ? null : new Date(r.started_at * 1000).toISOString(),
});
function canonical(value: any): any {
  if (Array.isArray(value)) return value.map(canonical);
  if (value && typeof value === "object")
    return Object.fromEntries(
      Object.keys(value)
        .sort()
        .map((k) => [k, canonical(value[k])]),
    );
  return value;
}
const sameValue = (a: unknown, b: unknown) =>
  JSON.stringify(canonical(a)) === JSON.stringify(canonical(b));
const actionSignature = (type: string, payload: Row) =>
  JSON.stringify([type, canonical(payload)]);
const isPlanIndependentSetting = (key: string) =>
  key === "target_guidance" ||
  ["rest_", "exercise_kind:", "exercise_note:"].some((prefix) =>
    key.startsWith(prefix),
  );
const workoutSupersetsKey = (p: Row) =>
  `workout_supersets:${p.mesoId}:${p.weekIdx}:${p.dayIdx}`;
function resource(type: string, p: Row, tables: Tables): string {
  if (type === "getOrCreateSessionLog")
    return `session:${p.mesoId}:${p.weekIdx}:${p.dayIdx}`;
  if (type === "upsertSetEntry")
    return `set:${p.sessionId}:${p.slotId}:${p.setIndex}`;
  if (type === "deleteSetEntry") {
    const r = tables.set_entries.find((r) => r.id === p.id);
    return r
      ? `set:${r.session_id}:${r.slot_id}:${r.set_index}`
      : p.resource || `deleted:${p.id}`;
  }
  if (type === "setWorkoutSupersets") return workoutSupersetsKey(p);
  if (type === "rateWeek")
    return `setting:weekly-effort:${p.mesoId}:${p.weekIdx}`;
  if (type === "setSetting" && isPlanIndependentSetting(p.key))
    return `setting:${p.key}`;
  return "program";
}
function overlay(tables: Tables, q: Queued): any {
  const p = q.body.payload;
  if (q.body.type === "getOrCreateSessionLog") {
    let r = tables.session_logs.find(
      (r) =>
        r.mesocycle_id === p.mesoId &&
        r.week_idx === p.weekIdx &&
        r.day_idx === p.dayIdx,
    );
    if (!r) {
      r = {
        id: q.sessionId ?? idForSession(p),
        mesocycle_id: p.mesoId,
        week_idx: p.weekIdx,
        day_idx: p.dayIdx,
        started_at: seconds(p.startedAt),
      };
      tables.session_logs.push(r);
    }
    return rowSession(r);
  }
  if (q.body.type === "upsertSetEntry") {
    const idx = tables.set_entries.findIndex(
      (r) =>
        r.session_id === p.sessionId &&
        r.slot_id === p.slotId &&
        r.set_index === p.setIndex,
    );
    let r: Row;
    if (idx < 0) {
      r = {
        id: idForSet(p),
        session_id: p.sessionId,
        exercise_id: p.exerciseId,
        slot_id: p.slotId,
        set_index: p.setIndex,
      };
      tables.set_entries.push(r);
    } else {
      r = { ...tables.set_entries[idx] };
      tables.set_entries[idx] = r;
    }
    Object.assign(r, {
      weight: p.weight ?? null,
      reps: p.reps ?? null,
      rir: p.rir ?? null,
      done: p.done ? 1 : 0,
      logged_at: p.done ? seconds(p.loggedAt) : null,
    });
  }
  if (q.body.type === "deleteSetEntry")
    tables.set_entries = tables.set_entries.filter((r) => r.id !== p.id);
  if (q.body.type === "setWorkoutSupersets") {
    const key = workoutSupersetsKey(p);
    tables.settings = tables.settings.filter((r) => r.key !== key);
    if (p.groups)
      tables.settings.push({ key, value: JSON.stringify(p.groups) });
  }
  return null;
}
function view(r: Replica): Tables {
  const tables = {
    ...r.tables,
    session_logs: [...r.tables.session_logs],
    set_entries: [...r.tables.set_entries],
  };
  for (const q of r.outbox) if (logging.has(q.body.type)) overlay(tables, q);
  return tables;
}
function serverValue(r: Replica, q: Queued): Row | null {
  const p = q.body.payload;
  if (q.body.type === "getOrCreateSessionLog")
    return (
      r.tables.session_logs.find(
        (x) =>
          x.mesocycle_id === p.mesoId &&
          x.week_idx === p.weekIdx &&
          x.day_idx === p.dayIdx,
      ) || null
    );
  if (q.body.type === "upsertSetEntry")
    return (
      r.tables.set_entries.find(
        (x) =>
          x.session_id === p.sessionId &&
          x.slot_id === p.slotId &&
          x.set_index === p.setIndex,
      ) || null
    );
  if (q.body.type === "deleteSetEntry")
    return (
      r.tables.set_entries.find(
        (x) =>
          x.id === p.id ||
          (p.resource &&
            `set:${x.session_id}:${x.slot_id}:${x.set_index}` === p.resource),
      ) || null
    );
  if (q.body.type === "setWorkoutSupersets")
    return (
      r.tables.settings.find((x) => x.key === workoutSupersetsKey(p)) || null
    );
  return null;
}
function receipts(r: Replica): Conflict[] {
  return Object.keys(r.results || {}).map((id) => {
    const epoch = r.resultEpochs?.[id];
    const body = r.resultBodies?.[id] || {
      operationId: id,
      epoch: epoch || "",
      type: "unknown",
      payload: {},
      expectedRevision: 0,
    };
    const stale = !epoch || epoch !== r.epoch;
    return {
      id,
      resource: "program",
      body,
      state: "conflict",
      sent: true,
      code: stale ? "dataset_changed" : "result_unconfirmed",
      error: stale
        ? "This result belongs to a different server dataset. Export or discard it before repeating the action."
        : "A completed change has not been confirmed. Retry the original action to recover its result, or export and discard it.",
      localValue: body.payload,
      serverValue: null,
      result: r.results![id],
    };
  });
}
function savedSetting(type: string, p: Row): Row | undefined {
  if (type === "setSetting") return p;
  if (type === "rateWeek")
    return {
      key: `weekly-effort:${p.mesoId}:${p.weekIdx}`,
      value: p.effort,
    };
}
function settingStillHas(r: Replica, { key, value }: Row): boolean {
  return r.tables.settings.some(
    (row) => row.key === key && row.value === value,
  );
}
function clearRestore(r: Replica) {
  delete r.restorePending;
  delete r.restoreToken;
}
function removeResult(r: Replica, id: string) {
  delete r.results?.[id];
  delete r.resultSignatures?.[id];
  delete r.resultEpochs?.[id];
  delete r.resultBodies?.[id];
  delete r.resultDeletedWeeks?.[id];
}
/** Changes when a week is deleted, which moves the weeks after it. */
function deletedWeeks(r: Replica, mesoId: string): string {
  const key = `deleted_weeks:${mesoId}`;
  return r.tables.settings.find((row) => row.key === key)?.value ?? "";
}
function removeEarlierRatings(r: Replica, rating: CommandBody) {
  const key = savedSetting(rating.type, rating.payload)?.key;
  for (const [id, body] of Object.entries(r.resultBodies || {}))
    if (
      body.type === "rateWeek" &&
      r.resultEpochs?.[id] === rating.epoch &&
      savedSetting(body.type, body.payload)?.key === key &&
      (r.resultDeletedWeeks?.[id] ?? "") ===
        deletedWeeks(r, rating.payload.mesoId)
    )
      removeResult(r, id);
}
function isCompletePage(page: Row) {
  if (typeof page.epoch !== "string" || typeof page.cursor !== "number")
    return false;
  return page.snapshot
    ? Array.isArray(page.revisions) &&
        Object.keys(keys).every((table) => Array.isArray(page.snapshot[table]))
    : Array.isArray(page.changes);
}
const returnsRecord = new Set([
  "createExerciseSlot",
  "createMeso",
  "findOrCreateExerciseByName",
  "findOrCreateExerciseSlot",
  "getOrCreateSessionLog",
  "importMesoFromPlan",
]);
function isCompleteResponse(type: string, response: Row) {
  return (
    typeof response.revision === "number" &&
    "result" in response &&
    (!returnsRecord.has(type) || typeof response.result?.id === "string") &&
    (type !== "importHistory" || !!response.result)
  );
}
function applyPage(r: Replica, page: Row) {
  if (!isCompletePage(page))
    throw new Error("The server's reply was incomplete. Try again.");
  if (page.snapshot) {
    r.tables = emptyTables();
    for (const table of Object.keys(keys))
      r.tables[table] = page.snapshot[table] || [];
    r.revisions = Object.fromEntries(
      (page.revisions || []).map((x: Row) => [x.resource, x.revision]),
    );
  }
  const indexes = new Map<string, Map<string, number>>();
  const removed = new Set<string>();
  const keyOf = (table: string, row: Row) =>
    JSON.stringify(keys[table].map((k) => row[k]));
  for (const c of page.changes || []) {
    const row = JSON.parse(c.data);
    if (c.table === "sg_revisions") {
      if (c.deleted) delete r.revisions[row.resource];
      else r.revisions[row.resource] = row.revision;
      continue;
    }
    if (!keys[c.table]) throw new Error(`Unknown sync table ${c.table}`);
    const rows = r.tables[c.table];
    let index = indexes.get(c.table);
    if (!index) {
      index = new Map(rows.map((x, i) => [keyOf(c.table, x), i]));
      indexes.set(c.table, index);
    }
    const key = keyOf(c.table, row);
    const at = index.get(key);
    if (c.deleted) {
      if (at === undefined) continue;
      delete rows[at];
      index.delete(key);
      removed.add(c.table);
    } else if (at !== undefined) rows[at] = row;
    else index.set(key, rows.push(row) - 1);
  }
  for (const table of removed)
    r.tables[table] = r.tables[table].filter(() => true);
  r.epoch = page.epoch;
  r.cursor = page.cursor;
}
function sameSnapshot(a: Replica, b: Replica) {
  return a.tableGeneration === b.tableGeneration && a.epoch === b.epoch &&
    a.cursor === b.cursor && sameValue(a.revisions, b.revisions);
}
class ApiError extends Error {
  constructor(
    public code: string,
    message: string,
    public status: number,
  ) {
    super(message);
  }
}
async function request(path: string, method = "GET", body?: any, account?: AccountConnection): Promise<any> {
  const send = account?.fetch ?? fetch;
  const response = await send(`/api/v1/${path}`, {
    method,
    headers:
      body === undefined ? undefined : { "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(20000),
  });
  const json = await response.json().catch(() => {
    if (!response.ok) return {};
    throw new Error("The server's reply was incomplete. Try again.");
  });
  if (!response.ok)
    throw new ApiError(
      json.code || "server_error",
      json.message || `Request failed (${response.status})`,
      response.status,
    );
  return json;
}
let dbPromise: Promise<IDBDatabase> | undefined;
const tableCaches = new Map<string, { generation: number; tables: Tables }>();
function database(): Promise<IDBDatabase> {
  return (dbPromise ??= new Promise<IDBDatabase>((resolve, reject) => {
    const req = indexedDB.open("strength-guru-replica", 2);
    req.onupgradeneeded = (event) => {
      if (event.oldVersion === 0) req.result.createObjectStore("replica");
      const canonicalStore = req.result.createObjectStore("canonical");
      if (event.oldVersion > 0) {
        const metadata = req.transaction!.objectStore("replica");
        const previous = metadata.get("current");
        previous.onsuccess = () => {
          if (!previous.result) return;
          const { tables, ...rest } = previous.result;
          canonicalStore.put(tables || emptyTables(), "current");
          metadata.put({ ...rest, tableGeneration: 1 }, "current");
        };
      }
    };
    req.onsuccess = () => {
      req.result.onversionchange = () => {
        req.result.close();
        dbPromise = undefined;
        tableCaches.clear();
      };
      resolve(req.result);
    };
    req.onerror = () => reject(req.error);
    req.onblocked = () =>
      reject(new Error("Close other tabs to open local storage."));
  }).catch((e) => {
    dbPromise = undefined;
    throw e;
  }));
}
async function read(key = "current"): Promise<Replica> {
  const tableCache = tableCaches.get(key);
  const db = await database();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(["replica", "canonical"], "readonly");
    const req = tx.objectStore("replica").get(key);
    req.onsuccess = () => {
      if (!req.result) {
        resolve(emptyReplica());
        return;
      }
      const meta = req.result;
      if (tableCache && tableCache.generation === meta.tableGeneration) {
        resolve({ ...meta, tables: tableCache.tables });
        return;
      }
      const canonical = tx.objectStore("canonical").get(key);
      canonical.onsuccess = () => {
        if (!canonical.result) {
          reject(new Error("The local training snapshot is missing."));
          return;
        }
        tableCaches.set(key, {
          generation: meta.tableGeneration,
          tables: canonical.result,
        });
        resolve({ ...meta, tables: canonical.result });
      };
      canonical.onerror = () => reject(canonical.error);
    };
    req.onerror = () => reject(req.error);
    tx.onabort = () =>
      reject(tx.error || new Error("Unable to read workout data"));
  });
}
async function save(r: Replica, key: string): Promise<void> {
  const tableCache = tableCaches.get(key);
  const db = await database();
  return new Promise((resolve, reject) => {
    const canonicalChanged =
      !tableCache ||
      r.tableGeneration !== tableCache.generation ||
      r.tables !== tableCache.tables;
    const generation = canonicalChanged
      ? (r.tableGeneration || 0) + 1
      : r.tableGeneration!;
    const { tables, ...meta } = r;
    const tx = db.transaction(["replica", "canonical"], "readwrite");
    if (canonicalChanged) tx.objectStore("canonical").put(tables, key);
    tx.objectStore("replica").put(
      { ...meta, tableGeneration: generation },
      key,
    );
    tx.oncomplete = () => {
      r.tableGeneration = generation;
      tableCaches.set(key, { generation, tables });
      resolve();
    };
    tx.onabort = tx.onerror = () =>
      reject(tx.error || new Error("Unable to save workout data"));
  });
}
export class Training {
  private state: TrainingState = {
    tables: emptyTables(),
    ready: false,
    connected: false,
    pending: 0,
    conflicts: [],
  };
  private lastView?: { canonical: Tables; generation?: number; overlay: string };
  private listeners = new Set<(s: TrainingState) => void>();
  private channel?: BroadcastChannel;
  private init?: Promise<void>;
  private flight?: Promise<void>;
  private again = false;
  private actions = new Map<string, Promise<any>>();
  private timer?: ReturnType<typeof setInterval>;
  private closed = false;
  private readonly key: string;
  private readonly dataLock: string;
  private readonly syncLock: string;
  private readonly onOnline = () => { void this.sync().catch(() => {}); };
  private readonly onVisible = () => {
    if (document.visibilityState === "visible") this.onOnline();
  };
  constructor(private account?: AccountConnection) {
    this.key = account ? `account:${account.id}` : "current";
    this.dataLock = `strength-guru-replica-data:${this.key}`;
    this.syncLock = `strength-guru-replica-sync:${this.key}`;
    if (account && typeof BroadcastChannel !== "undefined") {
      this.channel = new BroadcastChannel(`strength-guru-replica:${this.key}`);
      this.channel.onmessage = () => { void this.publish().catch(() => {}); };
    }
  }
  close() {
    this.closed = true;
    clearInterval(this.timer);
    window.removeEventListener("online", this.onOnline);
    document.removeEventListener("visibilitychange", this.onVisible);
    this.channel?.close();
    this.channel = undefined;
    this.listeners.clear();
    tableCaches.delete(this.key);
  }
  private assertActive() {
    if (this.closed) throw new Error("The training account changed.");
    this.account?.assertActive();
  }
  private async read() {
    this.assertActive();
    const replica = await read(this.key);
    this.assertActive();
    return replica;
  }
  private request(path: string, method?: string, body?: any) {
    this.assertActive();
    return request(path, method, body, this.account);
  }
  subscribe(run: (s: TrainingState) => void): () => void {
    this.listeners.add(run);
    run(this.state);
    return () => this.listeners.delete(run);
  }
  private fail(error: unknown) {
    if (this.closed) return;
    this.state = {
      ...this.state,
      connected: false,
      error: error instanceof Error ? error.message : String(error),
    };
    for (const f of this.listeners) f(this.state);
  }
  private async publish(error?: string, connected = this.state.connected) {
    const r = await this.read();
    this.publishReplica(r, error, connected);
  }
  private publishReplica(
    r: Replica,
    error?: string,
    connected = this.state.connected,
  ) {
    error ??= r.restorePending
      ? "A restore is awaiting confirmation. Reconnect before making changes."
      : undefined;
    const savedReceipts = receipts(r);
    const conflicts: Conflict[] = r.outbox
      .filter((q) => q.state === "conflict")
      .map((q) => ({
        ...q,
        localValue: clone(q.body.payload),
        serverValue: clone(serverValue(r, q)),
      }));
    if (this.closed) return;
    // Only canonical rows and ordered logging overlays contribute to the view.
    const overlay = JSON.stringify(r.outbox.filter(q => logging.has(q.body.type))
      .map(q => [q.body.type, q.body.payload]));
    const previous = this.lastView;
    const tables = previous?.canonical === r.tables &&
      previous.generation === r.tableGeneration && previous.overlay === overlay
      ? this.state.tables : view(r);
    this.lastView = { canonical: r.tables, generation: r.tableGeneration, overlay };
    this.state = {
      tables,
      ready: !!r.epoch,
      connected,
      pending: r.outbox.length + savedReceipts.length,
      conflicts: [...conflicts, ...savedReceipts],
      epoch: r.epoch,
      ...(error ? { error } : {}),
    };
    for (const f of this.listeners) f(this.state);
  }
  private async changed(r: Replica) {
    this.assertActive();
    await save(r, this.key);
    this.publishReplica(r);
    this.channel?.postMessage("changed");
  }
  private async lock<T>(fn: () => Promise<T>): Promise<T> {
    if (!navigator.locks)
      throw new Error("This browser does not support safe multi-tab storage.");
    return navigator.locks.request(this.dataLock, () => {
      this.assertActive();
      return fn();
    });
  }
  initialize(): Promise<void> {
    return (this.init ??= (async () => {
      await this.publish();
      this.assertActive();
      void navigator.storage?.persist?.().catch(() => false);
      this.onOnline();
      this.timer = setInterval(this.onVisible, 15000);
      window.addEventListener("online", this.onOnline);
      document.addEventListener("visibilitychange", this.onVisible);
    })().catch((e) => {
      this.init = undefined;
      this.fail(e);
      throw e;
    }));
  }
  private async pull(r: Replica): Promise<void> {
    let page: Row;
    let detached = false;
    let copied = new Set<string>();
    do {
      const params = new URLSearchParams();
      if (r.epoch) params.set("epoch", r.epoch);
      if (r.cursor !== undefined) params.set("cursor", String(r.cursor));
      page = await this.request(`sync?${params}`);
      if (r.epoch && r.epoch !== page.epoch && r.outbox.length)
        throw new ApiError(
          "dataset_changed",
          "The server database was restored. Export or discard pending changes before reloading.",
          409,
        );
      if (page.snapshot) {
        detached = true;
        copied = new Set(Object.keys(keys));
      } else {
        for (const change of page.changes || []) {
          const table = change.table as string;
          if (table === "sg_revisions") continue;
          if (!keys[table]) throw new Error(`Unknown sync table ${table}`);
          if (!detached) {
            r.tables = { ...r.tables };
            detached = true;
          }
          if (!copied.has(table)) {
            r.tables[table] = [...r.tables[table]];
            copied.add(table);
          }
        }
      }
      applyPage(r, page);
    } while (page.hasMore);
  }
  private async pullAndCommit(): Promise<void> {
    const staged = await this.read();
    const originalEpoch = staged.epoch;
    const originalTables = staged.tables;
    // Fetch every page into a private view, then publish it in one commit.
    await this.pull(staged);
    await this.lock(async () => {
      const latest = await this.read();
      if (
        originalEpoch &&
        staged.epoch !== originalEpoch &&
        latest.outbox.length
      ) {
        throw new ApiError(
          "dataset_changed",
          "The server database was restored. Export or discard pending changes before reloading.",
          409,
        );
      }
      const restored = !!latest.restorePending &&
        staged.epoch !== latest.restorePending;
      if (!restored && staged.tables === originalTables &&
          sameSnapshot(latest, staged))
        return;
      latest.tables = staged.tables;
      latest.revisions = staged.revisions;
      latest.epoch = staged.epoch;
      latest.cursor = staged.cursor;
      if (restored) clearRestore(latest);
      await this.changed(latest);
    });
  }
  // Without a new epoch, only the server can tell whether an unanswered restore
  // is still running. Once cancelled it can no longer happen, so writes resume.
  private async settleRestore(): Promise<void> {
    const { restorePending, restoreToken } = await this.read();
    if (!restorePending || !restoreToken) return;
    await this.request("backups/cancel", "POST", { token: restoreToken });
    await this.pullAndCommit();
    await this.lock(async () => {
      const r = await this.read();
      if (r.restoreToken !== restoreToken) return;
      clearRestore(r);
      await this.changed(r);
    });
  }
  private async finalizeAccepted(): Promise<void> {
    await this.lock(async () => {
      const r = await this.read();
      const accepted = r.outbox.filter((x) => x.state === "accepted");
      if (!accepted.length) return;
      for (const q of accepted) {
        const response = q.response;
        if (!response)
          throw new Error("Missing acknowledgement for pending change.");
        if (q.body.type === "getOrCreateSessionLog" && response.result?.id) {
          const old = q.sessionId ?? idForSession(q.body.payload),
            actual = response.result.id;
          if (old !== actual)
            redirectToSession(
              r.outbox
                .slice(r.outbox.indexOf(q) + 1)
                .filter((next) => next.state === "pending" && !next.sent),
              old,
              actual,
              r,
            );
        }
        for (const next of r.outbox)
          if (
            next.state === "pending" &&
            !next.sent &&
            next.resource === q.resource &&
            next.body.expectedRevision === q.body.expectedRevision
          )
            next.body.expectedRevision = response.revision;
        if (q.body.type === "rateWeek") removeEarlierRatings(r, q.body);
        if (!logging.has(q.body.type)) {
          r.results = { ...(r.results || {}), [q.id]: response.result };
          r.resultSignatures = {
            ...(r.resultSignatures || {}),
            [q.id]: actionSignature(q.body.type, q.body.payload),
          };
          r.resultEpochs = { ...(r.resultEpochs || {}), [q.id]: q.body.epoch };
          r.resultBodies = { ...(r.resultBodies || {}), [q.id]: q.body };
          if (q.body.type === "rateWeek")
            r.resultDeletedWeeks = {
              ...(r.resultDeletedWeeks || {}),
              [q.id]: q.deletedWeeks ?? "",
            };
        }
        r.outbox = r.outbox.filter((x) => x.id !== q.id);
      }
      await this.changed(r);
    });
  }
  private async synchronize(): Promise<void> {
    try {
      await this.pullAndCommit();
      await this.settleRestore();
      await this.finalizeAccepted();
      while (true) {
        let resent = false;
        const q = await this.lock(async () => {
          const r = await this.read();
          const blocked = new Set<string>();
          let selected: Queued | undefined;
          for (const item of r.outbox) {
            if (item.state === "conflict") {
              blocked.add(item.resource);
              continue;
            }
            if (item.state !== "pending" || blocked.has(item.resource))
              continue;
            if (
              item.body.type === "upsertSetEntry" &&
              r.outbox.some(
                (x) =>
                  x.state === "conflict" &&
                  x.body.type === "getOrCreateSessionLog" &&
                  (x.sessionId ?? idForSession(x.body.payload)) ===
                    item.body.payload.sessionId,
              )
            )
              continue;
            selected = item;
            break;
          }
          if (!selected) return undefined;
          resent = !!selected.sent;
          selected.sent = true;
          await this.changed(r);
          return clone(selected);
        });
        if (!q) break;
        try {
          const response = await this.request("commands", "POST", q.body);
          if (!isCompleteResponse(q.body.type, response))
            throw new Error("The server's reply was incomplete. Try again.");
          await this.lock(async () => {
            const r = await this.read();
            const current = r.outbox.find((x) => x.id === q.id);
            if (current) {
              current.state = "accepted";
              current.response = response;
              await this.changed(r);
            }
          });
          await this.pullAndCommit();
          await this.finalizeAccepted();
        } catch (e) {
          const rolledBack = e instanceof ApiError && e.code === "request_failed";
          if (!(e instanceof ApiError) || e.code === "account_changed" ||
              (!rolledBack && ![400, 409].includes(e.status)))
            throw e;
          await this.lock(async () => {
            const r = await this.read();
            const current = r.outbox.find((x) => x.id === q.id);
            if (current && current.state !== "accepted") {
              // An earlier attempt whose reply was lost may still have been saved.
              if (rolledBack) current.sent = resent;
              else current.state = "conflict";
              current.error = e.message;
              current.code = e.code;
              await this.changed(r);
            }
          });
          // Restore errors cannot be resolved by trying other queued requests.
          if (rolledBack || e.code === "dataset_changed") throw e;
        }
      }
      await this.pullAndCommit();
      await this.publish(undefined, true);
    } catch (e) {
      if (!this.closed && !this.account?.signal.aborted)
        await this.publish(e instanceof Error ? e.message : String(e), false);
      throw e;
    }
  }
  sync(): Promise<void> {
    if (!navigator.locks) {
      const error = new Error(
        "This browser does not support safe multi-tab storage.",
      );
      this.fail(error);
      return Promise.reject(error);
    }
    if (this.flight) {
      this.again = true;
      return this.flight;
    }
    return (this.flight = navigator.locks
      .request(this.syncLock, async () => {
        do {
          this.again = false;
          await this.synchronize();
        } while (this.again);
      })
      .finally(() => {
        this.flight = undefined;
      }));
  }
  async command(type: string, payload: Row): Promise<any> {
    if (!logging.has(type)) {
      const p = clone(payload),
        signature = actionSignature(type, p);
      const running = this.actions.get(signature);
      if (running) return running;
      const action = this.programCommand(type, p, signature);
      this.actions.set(signature, action);
      try {
        return await action;
      } finally {
        if (this.actions.get(signature) === action)
          this.actions.delete(signature);
      }
    }
    const queued = await this.lock(async () => {
      const r = await this.read();
      if (r.restorePending)
        throw new Error(
          "A restore is awaiting confirmation. Reconnect before making changes.",
        );
      if (!r.epoch)
        throw new Error("Connect once to download your training data.");
      const p = clone(payload);
      const tables = view(r);
      if (type === "getOrCreateSessionLog") {
        const existing = tables.session_logs.find(
          (x) =>
            x.mesocycle_id === p.mesoId &&
            x.week_idx === p.weekIdx &&
            x.day_idx === p.dayIdx,
        );
        if (existing) return { result: rowSession(existing) };
        p.startedAt ??= new Date().toISOString();
      }
      if (type === "upsertSetEntry") p.loggedAt ??= new Date().toISOString();
      const res = resource(type, p, tables);
      if (type === "deleteSetEntry") p.resource = res;
      const body: CommandBody = {
        operationId: crypto.randomUUID(),
        epoch: r.epoch,
        type,
        payload: p,
        expectedRevision: r.revisions[res] || 0,
      };
      body.expectedProgramRevision = r.revisions.program || 0;
      const q: Queued = {
        id: body.operationId,
        resource: res,
        body,
        state: "pending",
        sent: false,
      };
      if (type === "getOrCreateSessionLog")
        q.sessionId = unusedSessionId(p, tables.session_logs);
      const result = overlay(tables, q);
      if (type === "getOrCreateSessionLog" && result?.id)
        q.sessionId = result.id;
      r.outbox.push(q);
      await this.changed(r);
      return { id: q.id, result };
    });
    if (!queued.id) return queued.result;
    queueMicrotask(() => {
      void this.sync().catch(() => {});
    });
    return queued.result;
  }
  private async programCommand(
    type: string,
    payload: Row,
    signature: string,
  ): Promise<any> {
    const find = (r: Replica): string | undefined => {
      const receipt = r as Replica & {
        resultSignatures?: Record<string, string>;
      };
      return (
        Object.keys(receipt.resultSignatures || {}).find(
          (id) => receipt.resultSignatures![id] === signature,
        ) ||
        r.outbox.find(
          (q) =>
            !logging.has(q.body.type) &&
            actionSignature(q.body.type, q.body.payload) === signature,
        )?.id
      );
    };
    const setting = savedSetting(type, payload);
    const isSavedSetting = (r: Replica, id: string) =>
      setting !== undefined &&
      Object.prototype.hasOwnProperty.call(r.results || {}, id);
    // Find outstanding work before syncing: background sync may have already
    // accepted it, but its result still belongs to this original action.
    let id = await this.lock(async () => {
      const r = await this.read();
      const existing = find(r);
      return existing && isSavedSetting(r, existing) ? undefined : existing;
    });
    if (!id) {
      await this.sync();
      id = await this.lock(async () => {
        const r = await this.read();
        const existing = find(r);
        if (existing) {
          if (
            !isSavedSetting(r, existing) ||
            r.resultEpochs?.[existing] !== r.epoch ||
            settingStillHas(r, setting!)
          )
            return existing;
          if (type !== "rateWeek") removeResult(r, existing);
        }
        if (r.restorePending)
          throw new Error(
            "A restore is awaiting confirmation. Reconnect before making changes.",
          );
        if (receipts(r).some((x) => x.code === "dataset_changed"))
          throw new Error(
            "Review and discard results from the previous server dataset before making program changes.",
          );
        if (r.outbox.length)
          throw new Error(
            "Resolve pending workout changes before editing programs.",
          );
        if (!r.epoch)
          throw new Error("Connect once to download your training data.");
        const res = resource(type, payload, r.tables);
        const body: CommandBody = {
          operationId: crypto.randomUUID(),
          epoch: r.epoch,
          type,
          payload,
          resource: res,
          expectedRevision: r.revisions[res] || 0,
        };
        r.outbox.push({
          id: body.operationId,
          resource: res,
          body,
          state: "pending",
          sent: false,
          ...(type === "rateWeek" && {
            deletedWeeks: deletedWeeks(r, payload.mesoId),
          }),
        });
        await this.changed(r);
        return body.operationId;
      });
    }
    // Check the current dataset before treating a saved result as success.
    await this.sync();
    if (refusable.has(type)) await this.throwRefusal(id!);
    const hasResult = await this.lock(async () => {
      const r = await this.read();
      return Object.prototype.hasOwnProperty.call(r.results || {}, id!);
    });
    if (!hasResult)
      throw new Error(
        "The change is pending. Reconnect to confirm its result.",
      );
    return this.lock(async () => {
      const r = (await this.read()) as Replica & {
        results?: Row;
        resultSignatures?: Record<string, string>;
      };
      if (!Object.prototype.hasOwnProperty.call(r.results || {}, id!))
        throw new Error("This change was already confirmed in another tab.");
      if (!r.resultEpochs?.[id!] || r.resultEpochs[id!] !== r.epoch)
        throw new Error(
          "This result belongs to a different server dataset. Export or discard it before repeating the action.",
        );
      const value = r.results![id!];
      removeResult(r, id!);
      await this.changed(r);
      return value;
    });
  }
  private async throwRefusal(id: string): Promise<void> {
    await this.lock(async () => {
      const r = await this.read();
      const refused = r.outbox.find(
        (q) => q.id === id && q.state === "conflict",
      );
      if (!refused) return;
      r.outbox = r.outbox.filter((q) => q.id !== id);
      await this.changed(r);
      throw new RefusedChange(refused.error);
    });
  }
  async legacyStatus(): Promise<"none" | "adoptable" | "export"> {
    const current = await this.read();
    if (current.legacyAdopted) return "none";
    const legacy = await read();
    if (!legacy.epoch) return "none";
    if (current.epoch) return "export";
    const page = await this.request("sync");
    return page.epoch === legacy.epoch ? "adoptable" : "export";
  }
  async migrateLegacy(adoptDrafts: () => Promise<void>): Promise<boolean> {
    const legacy = await read();
    return this.lock(async () => {
      const current = await this.read();
      if (current.legacyAdopted) return true;
      if (!legacy.epoch || current.epoch) return false;
      const page = await this.request("sync");
      if (legacy.epoch !== page.epoch) return false;
      this.assertActive();
      await adoptDrafts();
      this.assertActive();
      await this.changed({ ...legacy, legacyAdopted: true });
      return true;
    });
  }
  async exportPending(): Promise<string> {
    const r = await this.read();
    this.assertActive();
    return JSON.stringify([...r.outbox, ...receipts(r)], null, 2);
  }
  async restore(token: string): Promise<void> {
    if (!navigator.locks)
      throw new Error("This browser does not support safe multi-tab storage.");
    await navigator.locks.request(this.syncLock, async () => {
      await this.synchronize();
      await this.lock(async () => {
        const r = await this.read();
        if (r.outbox.length)
          throw new Error(
            "Resolve or export pending changes before restoring.",
          );
        if (Object.keys(r.results || {}).length)
          throw new Error(
            "Resolve or export and discard unconfirmed results before restoring.",
          );
        if (!r.epoch) throw new Error("Connect before restoring a backup.");
        const epoch = r.epoch;
        const alreadyPending = !!r.restorePending;
        // A lost restore response leaves writes paused until the new epoch is observed.
        r.restorePending = epoch;
        r.restoreToken = token;
        await this.changed(r);
        try {
          await this.request("backups/restore", "POST", {
            token,
            confirmed: true,
            expectedEpoch: epoch,
          });
        } catch (e) {
          if (
            !alreadyPending &&
            e instanceof ApiError &&
            e.status >= 400 &&
            e.status < 500 &&
            e.status !== 408 &&
            e.code !== "dataset_changed" && e.code !== "account_changed"
          ) {
            clearRestore(r);
            await this.changed(r);
          }
          throw e;
        }
        await this.pull(r);
        if (r.epoch === epoch)
          throw new Error(
            "Restore is awaiting confirmation. Reconnect before making changes.",
          );
        clearRestore(r);
        await this.changed(r);
      });
    });
    await this.sync();
  }
  async discard(id: string): Promise<void> {
    if (!navigator.locks)
      throw new Error("This browser does not support safe multi-tab storage.");
    await navigator.locks.request(this.syncLock, async () => {
      const q = (await this.read()).outbox.find((x) => x.id === id);
      if (!q) {
        await this.lock(async () => {
          const r = await this.read();
          removeResult(r, id);
          await this.changed(r);
        });
        return;
      }
      if (q.sent && q.state !== "conflict") {
        try {
          await this.synchronize();
        } catch (e) {
          if (!(e instanceof ApiError) || e.code !== "dataset_changed")
            throw new Error(
              "Reconnect to confirm whether this change was saved before discarding it.",
            );
        }
        if (!(await this.read()).outbox.some((x) => x.id === id))
          throw new Error("This change was already saved on the server.");
      }
      await this.lock(async () => {
        const r = await this.read();
        r.outbox = r.outbox.filter((x) => x.id !== id);
        await this.changed(r);
      });
    });
    await this.sync();
  }
  async keepLocal(id: string): Promise<void> {
    await this.sync();
    const retried = await this.lock(async () => {
      const r = await this.read();
      const q = r.outbox.find((x) => x.id === id);
      if (!q) throw new Error("Pending change not found.");
      if (
        q.code === "program_changed" ||
        q.code === "dataset_changed" ||
        q.code === "deleted_reference" ||
        q.code === "plan_changed" ||
        q.code === "upgrade_required" ||
        q.body.epoch !== r.epoch
      )
        throw new Error(
          "The program changed. Export or discard this edit and review the workout.",
        );
      if (
        logging.has(q.body.type) &&
        q.body.expectedProgramRevision !== (r.revisions.program || 0)
      )
        throw new Error(
          "The program changed. Export or discard this edit and review the workout.",
        );
      q.id = crypto.randomUUID();
      q.body.operationId = q.id;
      if (q.body.type === "setSetting") {
        q.resource = resource(q.body.type, q.body.payload, r.tables);
        q.body.resource = q.resource;
      }
      q.body.expectedRevision = r.revisions[q.resource] || 0;
      q.state = "pending";
      q.sent = false;
      delete q.error;
      delete q.code;
      await this.changed(r);
      return q.id;
    });
    await this.sync();
    await this.lock(async () => {
      const r = await this.read();
      const body = r.resultBodies?.[retried];
      if (!body || !savedSetting(body.type, body.payload)) return;
      if (r.resultEpochs?.[retried] !== r.epoch) return;
      removeResult(r, retried);
      await this.changed(r);
    });
  }
}
export async function exportLegacyReplica() {
  return read();
}

// Unscoped instance for the legacy replica tests.
export const training = new Training();
