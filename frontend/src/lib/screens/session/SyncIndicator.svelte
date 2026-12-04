<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { getAppContext } from "$lib/app/context";
  const { training } = getAppContext();

  const view = $derived.by(() => {
    const s = $training;
    if (s.conflicts.length > 0)
      return { state: "conflict", text: `${s.conflicts.length} to review` };
    if (s.pending > 0)
      return s.connected
        ? { state: "pending", text: `${s.pending} pending` }
        : { state: "offline", text: `Offline · ${s.pending}` };
    if (!s.connected) return { state: "offline", text: "Offline" };
    return { state: "synced", text: "" };
  });
</script>

<a class="sync" href={appPath("/sync")} data-sync-state={view.state}>
  {#if view.text}
    {#if view.state === "conflict"}<span class="mark" aria-hidden="true">&#9650;</span>{/if}
    <span class="visible">{view.text}</span>
  {:else}
    <span class="sr-only">Synced</span>
  {/if}
</a>

<style>
  .sync {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    min-width: 44px;
    min-height: 44px;
    padding: 0 6px;
    color: var(--ink);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 15px;
    text-transform: uppercase;
    text-decoration: none;
    white-space: nowrap;
  }
  .mark {
    color: var(--signal);
    font-size: 12px;
  }
</style>
