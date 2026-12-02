<script lang="ts">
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

<a class="sync" href="/sync" data-sync-state={view.state}>
  {#if view.text}<span class="visible">{view.text}</span>{:else}<span class="sr-only">Synced</span>{/if}
</a>

<style>
  .sync {
    position: fixed;
    top: 10px;
    right: max(64px, calc(50vw - 256px));
    z-index: 5;
    display: inline-flex;
    align-items: center;
    min-height: 44px;
    color: var(--ink);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 15px;
    text-transform: uppercase;
    text-decoration: none;
  }
  .sync[data-sync-state="synced"] {
    min-height: 0;
    width: 0;
    overflow: hidden;
  }
  .sync[data-sync-state="conflict"] {
    color: var(--signal);
  }
</style>
