<script lang="ts">
  import { untrack } from "svelte";
  import { weeklySets, type PlanExercise } from "$lib/domain/plan-model";
  import type { ProgressionSet } from "$lib/domain/plan-adapters";
  import Button from "$lib/ui/Button.svelte";
  import Spark from "$lib/ui/Spark.svelte";
  import type { Target } from "./cells";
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
  let arc = $state({ startReps: 8, endReps: 10, startRir: 3, endRir: 1 });

  function defaults() {
    const working = exercise.weeks.filter((w) => !deloads.includes(w.weekIdx) && w.reps.length);
    const a = working[0],
      b = working.at(-1);
    const startReps = a?.reps[0] ?? 8;
    const startRir = a?.rir[0] ?? 3;
    return { startReps, endReps: b?.reps[0] ?? startReps, startRir, endRir: b?.rir[0] ?? startRir };
  }
  $effect(() => {
    if (open)
      untrack(() => {
        arc = defaults();
        fromWeek = 0;
      });
  });

  function apply() {
    const sets = Math.max(1, exercise.weeks.find((w) => w.weekIdx === 0)?.reps.length ?? 0);
    const n = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, Math.round(Number(v) || 0)));
    const one = {
      startReps: n(arc.startReps, 1, 99),
      endReps: n(arc.endReps, 1, 99),
      startRir: n(arc.startRir, 0, 10),
      endRir: n(arc.endRir, 0, 10),
    };
    onprogress(Array.from({ length: sets }, () => ({ ...one })));
  }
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
      <fieldset>
        <legend>Progression arc</legend>
        <div class="arc">
          <label><span class="lbl">Start reps</span><input type="number" min="1" max="99" bind:value={arc.startReps} /></label>
          <label><span class="lbl">End reps</span><input type="number" min="1" max="99" bind:value={arc.endReps} /></label>
          <label><span class="lbl">Start RIR</span><input type="number" min="0" max="10" bind:value={arc.startRir} /></label>
          <label><span class="lbl">End RIR</span><input type="number" min="0" max="10" bind:value={arc.endRir} /></label>
        </div>
        <Button variant="secondary" onclick={apply}>Apply progression</Button>
      </fieldset>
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
  fieldset {
    margin: 14px 0 0;
    padding: 10px 0 0;
    border: 0;
    border-top: 1px solid var(--rule);
  }
  legend,
  .lbl {
    padding: 0;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
  }
  .arc {
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: 8px;
    margin: 6px 0 12px;
  }
  .lbl {
    display: block;
    margin-bottom: 4px;
  }
  .arc input {
    width: 100%;
    min-width: 0;
  }
</style>
