import { afterEach, expect, it, vi } from "vitest";
import { writeDraft } from "./drafts";

afterEach(() => vi.unstubAllGlobals());

it("rejects a draft write whose transaction is aborted", async () => {
  const tx: any = { objectStore: () => ({ put() {} }), error: new Error("QuotaExceededError") };
  const open: any = { result: { transaction: () => tx } };
  vi.stubGlobal("indexedDB", {
    open: () => {
      queueMicrotask(() => open.onsuccess());
      return open;
    },
  });

  const write = writeDraft("rest-timer", { totalSeconds: 180 });
  await vi.waitFor(() => expect(tx.oncomplete).toBeTypeOf("function"));
  tx.onabort?.();
  await expect(write).rejects.toThrow("QuotaExceededError");
}, 2000);
