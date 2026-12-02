<script lang="ts">
  import type { PlanExercise } from "$lib/domain/plan-model";
  import { cell, edit, type Field, type Target } from "./cells";

  let {
    exercise,
    numWeeks,
    deloads,
    fromWeek = $bindable(),
    onset,
  }: {
    exercise: PlanExercise;
    numWeeks: number;
    deloads: number[];
    /** The week the last focused cell belongs to; Fill down starts here. */
    fromWeek: number;
    onset: (weekIdx: number, t: Target) => Promise<boolean>;
  } = $props();

  const fields: { field: Field; name: string; label: string }[] = [
    { field: "sets", name: "SETS", label: "sets" },
    { field: "reps", name: "REPS", label: "reps" },
    { field: "rir", name: "RIR", label: "RIR" },
  ];
  const weeks = $derived(Array.from({ length: numWeeks }, (_, w) => w));
  const at = (w: number): Target => {
    const t = exercise.weeks.find((x) => x.weekIdx === w);
    return { reps: t?.reps ?? [], rir: t?.rir ?? [] };
  };
  const width = (text: string) => `${Math.max(2, text.length) + 1.6}ch`;

  async function change(w: number, field: Field, input: HTMLInputElement) {
    const next = edit(at(w), field, input.value);
    if (next) await onset(w, next);
    // Show the stored value: the saved edit, or the original after an error or invalid input.
    input.value = cell(at(w), field);
    input.style.width = width(input.value);
  }
</script>

<div class="scroll">
  <table>
    <caption class="sr-only">{exercise.name} targets by week</caption>
    <thead>
      <tr>
        <th scope="col">WK</th>
        {#each weeks as w (w)}
          <th scope="col" class:deload={deloads.includes(w)}
            >{w + 1}{#if deloads.includes(w)}<span class="dl" aria-hidden="true">DL</span><span class="sr-only">, deload</span>{/if}</th
          >
        {/each}
      </tr>
    </thead>
    <tbody>
      {#each fields as f (f.field)}
        <tr>
          <th scope="row">{f.name}</th>
          {#each weeks as w (w)}
            {@const value = cell(at(w), f.field)}
            <td class:deload={deloads.includes(w)}>
              <input
                type="text"
                inputmode={f.field === "sets" ? "numeric" : "decimal"}
                aria-label="Week {w + 1} {f.label}"
                {value}
                style:width={width(value)}
                onfocus={() => (fromWeek = w)}
                onchange={(e) => change(w, f.field, e.currentTarget)}
              />
            </td>
          {/each}
        </tr>
      {/each}
    </tbody>
  </table>
</div>

<style>
  .scroll {
    /* Positioned so the sr-only text in off-screen columns stays inside the scroller. */
    position: relative;
    overflow-x: auto;
    margin: 0 -14px;
    padding: 0 14px;
  }
  table {
    width: auto;
  }
  th {
    padding: 2px 4px;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-align: center;
  }
  th[scope="row"] {
    padding-left: 0;
    text-align: left;
  }
  td {
    padding: 2px;
  }
  /* The expanded row is tint, so deload columns step back to paper. */
  .deload {
    background: var(--paper);
  }
  .dl {
    display: block;
    color: var(--dim);
    font-size: 11px;
  }
  input {
    display: block;
    min-width: 44px;
    padding: 0 4px !important;
    text-align: center;
  }
</style>
