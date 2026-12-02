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

  // Rest days (no exercises) are skipped, but the shown day stays reachable after it is cleared.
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

<style>
  .switch {
    display: flex;
    align-items: center;
    gap: 4px;
    padding: 4px 2px;
    border-bottom: 1.5px solid var(--ink);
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
