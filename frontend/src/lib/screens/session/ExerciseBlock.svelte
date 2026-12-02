<script lang="ts">
  import Button from "$lib/ui/Button.svelte";
  import { formatReps, formatRir } from "$lib/domain/training";
  import type { Prefill, SessionExercise, SetView } from "$lib/domain/session";
  import SetTable from "./SetTable.svelte";

  let {
    item,
    open,
    activeIndex,
    invalid,
    draft,
    onopen,
    onchange,
    onedit,
    onlog,
    onswap,
    onguide,
    onadd,
  }: {
    item: SessionExercise;
    open: boolean;
    activeIndex: number | null;
    invalid: string;
    draft: (set: SetView) => Prefill;
    onopen: () => void;
    onchange: (index: number, patch: Partial<Prefill>) => void;
    onedit: (index: number) => void;
    onlog: () => void;
    onswap: () => void;
    onguide: () => void;
    onadd: () => void;
  } = $props();

  const reps = $derived(item.sets.flatMap((s) => (s.targetReps == null ? [] : [s.targetReps])));
  const rir = $derived(item.sets.flatMap((s) => (s.targetRir == null ? [] : [s.targetRir])));
</script>

<section class:open>
  <h2>
    <button type="button" class="head" aria-expanded={open} onclick={() => !open && onopen()}>
      <span class="name">{item.exercise.name}</span>
      <span class="count">{item.done}/{item.total}</span>
    </button>
  </h2>
  {#if open}
    {#if reps.length}<p class="target">{formatReps(reps)} &middot; {formatRir(rir)}</p>{/if}
    <SetTable sets={item.sets} {activeIndex} {draft} {onchange} {onedit} />
    {#if invalid}<p class="invalid" role="alert">{invalid}</p>{/if}
    {#if activeIndex !== null}
      <div class="log"><Button onclick={onlog}>Log set {activeIndex + 1}</Button></div>
    {/if}
    <div class="actions">
      <div class="left">
        <Button variant="secondary" onclick={onswap}>Swap</Button>
        <Button variant="secondary" onclick={onguide}>Guide</Button>
      </div>
      <Button variant="secondary" onclick={onadd}>+ Set</Button>
    </div>
  {/if}
</section>

<style>
  section {
    padding: 0 14px;
    border-top: 1.5px solid var(--rule);
  }
  section.open {
    padding-bottom: 16px;
  }
  .head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    width: 100%;
    min-height: 44px;
    padding: 8px 0;
    background: transparent;
    border: 0;
    color: var(--ink);
    font: 700 19px/1.1 var(--cond);
    text-align: left;
    text-transform: uppercase;
    cursor: pointer;
  }
  .count {
    font-weight: 600;
    font-size: 16px;
  }
  .target {
    margin: 0 0 6px;
    color: var(--dim);
    font: 600 15px/1.2 var(--cond);
    text-transform: uppercase;
  }
  .invalid {
    margin: 8px 0;
    padding: 8px 10px;
    background: var(--tint);
    border-left: 4px solid var(--ink);
    font-weight: 500;
  }
  .log {
    margin-top: 12px;
  }
  .actions {
    display: flex;
    justify-content: space-between;
    margin-top: 14px;
  }
  .left {
    display: flex;
    gap: 10px;
  }
</style>
