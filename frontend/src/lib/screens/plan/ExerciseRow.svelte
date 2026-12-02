<script lang="ts">
  import { untrack } from "svelte";
  import { weeklySets, type PlanExercise } from "$lib/domain/plan-model";
  import type { ProgressionSet } from "$lib/domain/plan-adapters";
  import Button from "$lib/ui/Button.svelte";
  import Spark from "$lib/ui/Spark.svelte";
  import type { Target } from "./cells";
  import Progression from "./Progression.svelte";
  import WeekTable from "./WeekTable.svelte";

  let {
    exercise,
    numWeeks,
    deloads,
    open,
    first,
    last,
    replica,
    ontoggle,
    onset,
    onfill,
    onprogress,
    onmove,
    onremove,
    onswap,
  }: {
    exercise: PlanExercise;
    numWeeks: number;
    deloads: number[];
    open: boolean;
    first: boolean;
    last: boolean;
    /** Swap in all weeks is only offered for the active plan. */
    replica: boolean;
    ontoggle: () => void;
    onset: (weekIdx: number, t: Target) => Promise<boolean>;
    onfill: (fromWeek: number) => void;
    onprogress: (sets: ProgressionSet[]) => void;
    onmove: (by: -1 | 1) => void;
    onremove: () => void;
    onswap: () => void;
  } = $props();
  const uid = $props.id();

  let fromWeek = $state(0);
  // A row opens with Fill down starting at week 1.
  $effect(() => {
    if (open) untrack(() => (fromWeek = 0));
  });
</script>

<li class:open>
  <button type="button" class="row" aria-expanded={open} aria-controls="{uid}-body" onclick={ontoggle}>
    <span class="name">{exercise.name}</span>
    <Spark values={weeklySets(exercise, numWeeks)} pale={deloads} />
  </button>
  {#if open}
    <div id="{uid}-body" class="body">
      <WeekTable {exercise} {numWeeks} {deloads} bind:fromWeek {onset} />
      <div class="fill">
        <Button variant="secondary" disabled={fromWeek >= numWeeks - 1} onclick={() => onfill(fromWeek)}
          >Fill down</Button
        >
        <span class="hint">From week {fromWeek + 1}</span>
      </div>
      <Progression week1={exercise.weeks.find((w) => w.weekIdx === 0)} onapply={onprogress} />
      <div class="actions">
        <Button variant="secondary" disabled={first} onclick={() => onmove(-1)}>Move up</Button>
        <Button variant="secondary" disabled={last} onclick={() => onmove(1)}>Move down</Button>
        {#if replica}<Button variant="secondary" onclick={onswap}>Swap in all weeks</Button>{/if}
        <Button variant="secondary" onclick={onremove}>Remove exercise</Button>
      </div>
    </div>
  {/if}
</li>

<style>
  li {
    border-bottom: 1px solid var(--rule);
  }
  li.open {
    background: var(--tint);
  }
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    min-height: 52px;
    padding: 8px 14px;
    background: transparent;
    color: var(--ink);
    border: 0;
    text-align: left;
    cursor: pointer;
  }
  .name {
    flex: 1;
    min-width: 0;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 18px;
    letter-spacing: 0.02em;
    text-transform: uppercase;
    overflow-wrap: anywhere;
  }
  .body {
    padding: 0 14px 14px;
  }
  .fill,
  .actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 12px;
    margin-top: 12px;
  }
  .hint {
    color: var(--dim);
    font-size: 13px;
  }
</style>
