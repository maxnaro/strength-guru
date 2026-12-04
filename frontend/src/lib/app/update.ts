import { writable, type Readable } from "svelte/store";
import { appPath } from "./paths";

/**
 * Service-worker registration and update tracking, moved from TrainingApp.
 * `updateReady` turns true once a new worker is waiting; `applyUpdate` asks it
 * to activate and reloads on controllerchange (or reloads if none is waiting).
 */
export function createServiceWorkerUpdates(assertActive: () => void = () => {}) {
  const ready = writable(false);
  let worker: ServiceWorkerRegistration | undefined;

  function start(): () => void {
    if (!("serviceWorker" in navigator)) return () => {};
    navigator.serviceWorker
      .register(appPath("/sw.js"), { type: "module" })
      .then((r) => {
        worker = r;
        ready.set(!!r.waiting);
        r.addEventListener("updatefound", () => {
          r.installing?.addEventListener("statechange", () => {
            if (r.waiting) ready.set(true);
          });
        });
      })
      .catch(() => {});
    return () => {};
  }

  async function applyUpdate(): Promise<void> {
    worker = await navigator.serviceWorker.getRegistration();
    assertActive();
    if (worker?.waiting) {
      navigator.serviceWorker.addEventListener(
        "controllerchange",
        () => location.reload(),
        { once: true },
      );
      worker.waiting.postMessage("activate");
    } else location.reload();
  }

  return { updateReady: { subscribe: ready.subscribe } as Readable<boolean>, start, applyUpdate };
}
