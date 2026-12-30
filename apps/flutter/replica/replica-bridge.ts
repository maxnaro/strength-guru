import { AccountApiError, AccountConnection, accountApi, cachedSession, type CachedSession } from "./lib/data/account";
import { exportLegacyReplica, RefusedChange, Training, type TrainingState } from "./lib/data/index";
import { accountDrafts, adoptLegacyDrafts, legacyDrafts } from "./lib/domain/drafts";

const logoutKey = "strength-guru-logout-pending";

class BridgeAccount extends AccountConnection {
  constructor(id: string, cache: CachedSession, private notifyInvalidated: () => void) {
    super(id, cache, () => {
      this.close();
      notifyInvalidated();
    });
  }

  verifiedSession(): CachedSession {
    this.signal.throwIfAborted();
    const latest = cachedSession();
    if (localStorage.getItem(logoutKey) || latest?.session.accountId !== this.id) {
      if (!this.signal.aborted) {
        this.close();
        this.notifyInvalidated();
      }
    } else {
      this.update(latest);
    }
    super.assertActive();
    return latest!;
  }

  override assertActive() {
    this.verifiedSession();
  }
}

export function open(
  accountId: string,
  changed: (state: string) => void,
  invalidated: () => void,
) {
  const initial = cachedSession();
  if (!initial || initial.session.accountId !== accountId || localStorage.getItem(logoutKey))
    throw new Error("Sign in before opening training data.");
  const account = new BridgeAccount(accountId, initial, invalidated);
  const replica = new Training(account);
  const drafts = accountDrafts(accountId);
  let lastTables: TrainingState["tables"] | undefined;
  let lastEpoch: string | undefined;
  let draftTabId = "";
  let announcedReady = false;
  const unsubscribe = replica.subscribe(({ tables, ...state }) => {
    const nextTables =
      state.ready && (tables !== lastTables || state.epoch !== lastEpoch)
        ? tables
        : undefined;
    lastTables = state.ready ? tables : undefined;
    lastEpoch = state.epoch;
    changed(JSON.stringify({ ...state, tables: nextTables }));
    if (state.ready && !announcedReady) {
      announcedReady = true;
      window.dispatchEvent(new Event("sg-replica-ready"));
    }
  });
  const assertActive = () => account.verifiedSession();
  const legacyStatus = async () => {
    if (!assertActive().session.legacyOwner) return "none";
    try {
      const status = await replica.legacyStatus();
      assertActive();
      return status;
    } catch {
      assertActive();
      const legacy = await exportLegacyReplica();
      assertActive();
      return legacy.epoch ? "export" : "none";
    }
  };

  return {
    async initialize() {
      assertActive();
      await replica.initialize();
    },
    async sync() {
      assertActive();
      await replica.sync();
    },
    async command(type: string, payload: string) {
      assertActive();
      try {
        const result = await replica.command(type, JSON.parse(payload));
        return JSON.stringify({ result: result ?? null });
      } catch (error) {
        if (!(error instanceof RefusedChange)) throw error;
        return JSON.stringify({ refusal: error.message });
      }
    },
    async exportPending() {
      assertActive();
      return replica.exportPending();
    },
    async discard(id: string) {
      assertActive();
      await replica.discard(id);
    },
    async keepLocal(id: string) {
      assertActive();
      await replica.keepLocal(id);
    },
    async restore(token: string) {
      assertActive();
      await replica.restore(token);
    },
    legacyStatus,
    async adoptLegacy() {
      if (await legacyStatus() !== "adoptable") return false;
      assertActive();
      return replica.migrateLegacy(() => adoptLegacyDrafts(accountId));
    },
    async exportLegacy() {
      if (!assertActive().session.legacyOwner) throw new Error("Legacy owner required.");
      const data = { replica: await exportLegacyReplica(), drafts: await legacyDrafts() };
      assertActive();
      return JSON.stringify(data);
    },
    async readDraft(key: string) {
      assertActive();
      const value = await drafts.readDraft(key);
      assertActive();
      return JSON.stringify(value ?? null);
    },
    async writeDraft(key: string, value: string | null) {
      assertActive();
      await drafts.writeDraft(key, value === null ? undefined : JSON.parse(value));
    },
    async listDrafts(prefix: string) {
      assertActive();
      const values = await drafts.listDrafts(prefix);
      assertActive();
      return JSON.stringify(values);
    },
    generationDraftKey() {
      assertActive();
      const key = `sg-tab:${accountId}`;
      draftTabId ||= sessionStorage.getItem(key) || crypto.randomUUID();
      sessionStorage.setItem(key, draftTabId);
      return `generation:${draftTabId}`;
    },
    async recoverArchivedJobs(json: string) {
      assertActive();
      const count = await drafts.recoverArchivedJobs(JSON.parse(json));
      assertActive();
      return count;
    },
    async submitJob(workflowId: string) {
      assertActive();
      const body = await drafts.readDraft(`request:${workflowId}`);
      assertActive();
      if (body === undefined) {
        const active = await drafts.readDraft<string>(`active:${workflowId}`);
        assertActive();
        if (active) return JSON.stringify({ id: active });
        throw new Error("The saved job request could not be found.");
      }
      let job;
      try {
        job = await accountApi(account, "jobs", "POST", body);
      } catch (error) {
        if (!(error instanceof AccountApiError)) throw error;
        const { code, message, status } = error;
        return JSON.stringify({ error: { code, message, status } });
      }
      assertActive();
      await drafts.writeDraft(`active:${workflowId}`, job.id);
      assertActive();
      await drafts.writeDraft(`request:${workflowId}`, undefined);
      return JSON.stringify({ id: job.id });
    },
    close() {
      unsubscribe();
      replica.close();
      account.close();
    },
  };
}
