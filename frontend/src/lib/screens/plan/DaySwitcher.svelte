<script lang="ts" module>
  import { days } from "$lib/domain/training";
  import type { PlanDay } from "$lib/domain/plan-model";

  /** "Mon · Chest & Shoulders", or just "Mon" when the label is the day's own name. */
  export function dayName(d: PlanDay): string {
    const short = days[d.dayIdx].slice(0, 3);
    return !d.label || d.label === days[d.dayIdx] ? short : `${short} · ${d.label}`;
  }
</script>

<script lang="ts">
  let { all, day = $bindable() }: { all: PlanDay[]; day: number } = $props();

  const option = (d: PlanDay) =>
    d.exercises.length || /^rest$/i.test(d.label) ? dayName(d) : `${dayName(d)} (rest)`;

  // ‹ › skip rest days (no exercises); "Go to day" reaches any day. Rest days are skipped, but the shown day stays reachable after it is cleared.
  const stops = $derived(all.filter((d) => d.exercises.length > 0 || d.dayIdx === day));
  const at = $derived(Math.max(0, stops.findIndex((d) => d.dayIdx === day)));
  const current = $derived(all.find((d) => d.dayIdx === day));

  function step(by: number) {
    const n = stops.length;
    if (n) day = stops[(at + by + n) % n].dayIdx;
  }
</script>

<div class="switch">
  <button type="button" aria-label="Previous day" disabled={stops.length < 2} onclick={() => step(-1)}
    >&lsaquo;</button
  >
  <h2 aria-live="polite">{current ? dayName(current) : ""}</h2>
  <button type="button" aria-label="Next day" disabled={stops.length < 2} onclick={() => step(1)}
    >&rsaquo;</button
  >
</div>
<label class="goto">
  <span class="lbl">Go to day</span>
  <select value={day} onchange={(e) => (day = Number(e.currentTarget.value))}>
    {#each all as d (d.dayIdx)}<option value={d.dayIdx}>{option(d)}</option>{/each}
  </select>
</label>

<style>
  .switch {
    display: flex;
    align-items: center;
    gap: 4px;
    padding: 4px 2px;
    border-bottom: 1.5px solid var(--ink);
  }
  .goto {
    display: flex;
    align-items: center;
    justify-content: flex-end;
    gap: 10px;
    padding: 8px 14px 0;
  }
  .lbl {
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
  }
  select {
    min-width: 0;
    max-width: 65%;
  }
  h2 {
    flex: 1;
    min-width: 0;
    text-align: center;
    font-size: 19px;
    letter-spacing: 0.02em;
    overflow-wrap: anywhere;
  }
  button {
    flex: none;
    min-width: 44px;
    min-height: 44px;
    background: transparent;
    color: var(--ink);
    border: 0;
    font-size: 30px;
    line-height: 1;
    cursor: pointer;
  }
  button:disabled {
    opacity: 0.4;
    cursor: default;
  }
</style>
