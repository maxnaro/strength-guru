<script lang="ts">
  import type { Row } from "$lib/domain/training";
  import { LOCKED } from "$lib/app/jobs";
  import Button from "$lib/ui/Button.svelte";

  let {
    warnings,
    onfix,
    fixLocked = false,
  }: {
    warnings: Row[];
    onfix?: (warnings: Row[]) => void;
    /** AI inference is unavailable, so Fix is disabled and the lock is explained. */
    fixLocked?: boolean;
  } = $props();
  const uid = $props.id();

  let open = $state(false);
  let dismissed = $state<Row[]>([]);
  const shown = $derived(warnings.filter((w) => !dismissed.includes(w)));
</script>

{#if shown.length}
  <section class="warnings" aria-label="Plan warnings">
    <div class="bar">
      <span class="count"
        ><span class="mark" aria-hidden="true">&#9650;</span>
        {shown.length} warning{shown.length === 1 ? "" : "s"}</span
      >
      <button
        type="button"
        class="view"
        aria-expanded={open}
        aria-controls="{uid}-list"
        onclick={() => (open = !open)}>{open ? "Hide" : "View"}</button
      >
    </div>
    {#if open}
      {#if onfix && fixLocked}<p class="lock" id="{uid}-lock" role="status">{LOCKED}</p>{/if}
      <ul id="{uid}-list">
        {#each shown as w, i (i)}
          <li>
            <p>{w.message}</p>
            <div class="actions">
              {#if onfix}<Button
                  variant="secondary"
                  label="Fix: {w.message}"
                  disabled={fixLocked}
                  onclick={() => onfix([w])}>Fix</Button
                >{/if}
              <Button
                variant="secondary"
                label="Dismiss: {w.message}"
                onclick={() => (dismissed = [...dismissed, w])}>Dismiss</Button
              >
            </div>
          </li>
        {/each}
      </ul>
    {/if}
  </section>
{/if}

<style>
  .warnings {
    margin: 10px 14px 0;
    background: var(--tint);
    border-left: 4px solid var(--ink);
  }
  .bar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding-left: 12px;
  }
  .count {
    font-family: var(--cond);
    font-weight: 600;
    font-size: 16px;
    text-transform: uppercase;
    letter-spacing: 0.04em;
  }
  .mark {
    color: var(--signal);
    font-size: 12px;
  }
  .view {
    min-width: 64px;
    min-height: 44px;
    background: transparent;
    color: var(--ink);
    border: 0;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 16px;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    text-decoration: underline;
    cursor: pointer;
  }
  ul {
    margin: 0;
    padding: 0 12px 12px;
    list-style: none;
  }
  li {
    padding: 10px 0;
    border-top: 1px solid var(--rule);
  }
  p {
    margin: 0 0 10px;
  }
  .lock {
    padding: 0 12px;
    color: var(--dim);
  }
  .actions {
    display: flex;
    gap: 12px;
  }
</style>
