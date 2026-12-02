import { getContext, setContext } from "svelte";
import { writable, type Readable, type Writable } from "svelte/store";
import type { Training } from "$lib/data";
import {
  accountApi,
  type AccountConnection,
  type AccountSession,
} from "$lib/data/account";
import type { accountDrafts } from "$lib/domain/drafts";
import type { Jobs } from "./jobs";

export interface AppContext {
  training: Training;
  account: AccountConnection;
  session: AccountSession;
  api<T = any>(path: string, method?: string, body?: unknown): Promise<T>;
  run(fn: () => Promise<unknown>): Promise<boolean>;
  error: Writable<string>;
  aiAvailable: Readable<boolean>;
  updateReady: Readable<boolean>;
  applyUpdate(): void;
  drafts: ReturnType<typeof accountDrafts>;
  /** AI job workflow and review draft, created once per signed-in account by Frame. */
  jobs: Jobs;
  signOut(): Promise<void>;
}

const KEY = "sg-app";

export function setAppContext(ctx: AppContext): void {
  setContext(KEY, ctx);
}

export function getAppContext(): AppContext {
  const ctx = getContext<AppContext | undefined>(KEY);
  if (!ctx) throw new Error("App context is not available outside the signed-in layout.");
  return ctx;
}

export function createApi(account: AccountConnection): AppContext["api"] {
  return (path, method, body) => accountApi(account, path, method, body);
}

/** Runs an action; a thrown error goes to the error store and the result is false. */
export function createRun(
  account: AccountConnection,
  error: Writable<string>,
): AppContext["run"] {
  return async (fn) => {
    error.set("");
    try {
      account.assertActive();
      await fn();
      account.assertActive();
      return true;
    } catch (e) {
      error.set(String(e instanceof Error ? e.message : e));
      return false;
    }
  };
}

/**
 * AI availability from `ai/status`: checked on start, every 15 s while the
 * page is visible and online, on reconnect, and false as soon as we go offline.
 */
export function createAiAvailability(api: AppContext["api"]) {
  const store = writable(false);
  let version = 0;
  let pending = false;
  async function refresh() {
    if (pending) return;
    pending = true;
    const mine = ++version;
    try {
      const health = await api("ai/status");
      if (mine === version) store.set(health?.aiAvailable === true);
    } catch {
      if (mine === version) store.set(false);
    } finally {
      if (mine === version) pending = false;
    }
  }
  function offline() {
    version++;
    pending = false;
    store.set(false);
  }
  function poll() {
    if (document.visibilityState === "visible" && navigator.onLine) void refresh();
  }
  function start() {
    if (navigator.onLine) void refresh();
    else offline();
    const timer = setInterval(poll, 15_000);
    window.addEventListener("online", refresh);
    window.addEventListener("offline", offline);
    document.addEventListener("visibilitychange", poll);
    return () => {
      version++;
      clearInterval(timer);
      window.removeEventListener("online", refresh);
      window.removeEventListener("offline", offline);
      document.removeEventListener("visibilitychange", poll);
    };
  }
  return { aiAvailable: { subscribe: store.subscribe } as Readable<boolean>, start };
}

