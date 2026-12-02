<script lang="ts">
  import { days, dateValue, label, plan, truth, type Row, type Tables } from "$lib/domain/training";

  let {
    tables,
    meso,
    week,
    day,
    today,
    onpick,
  }: {
    tables: Tables;
    meso: Row;
    week: number;
    day: number;
    today: { week: number; day: number } | null;
    onpick: (week: number, day: number) => void;
  } = $props();

  const weeks = $derived(Array.from({ length: Number(meso.num_weeks) || 0 }, (_, i) => i));
  const logged = $derived.by(() => {
    const done = new Set(
      (tables.set_entries || []).filter((e) => truth(e.done)).map((e) => e.session_id),
    );
    return new Set(
      (tables.session_logs || [])
        .filter((s) => s.mesocycle_id === meso.id && done.has(s.id))
        .map((s) => `${s.week_idx}:${s.day_idx}`),
    );
  });
  const name = (w: number, d: number) =>
    plan(tables, meso.id, w, d).length ? (label(tables, meso.id, d) ?? "") : "Rest";

  let root = $state<HTMLElement>();
  $effect(() => {
    root?.querySelector("[data-current]")?.scrollIntoView?.({ block: "nearest" });
  });
</script>

<div class="drop" bind:this={root}>
  {#each weeks as w (w)}
    <section aria-labelledby={`cal-w${w}`}>
      <h2 id={`cal-w${w}`}>Week {w + 1}</h2>
      {#each days as dayName, d (d)}
        {@const isToday = today?.week === w && today?.day === d}
        {@const current = w === week && d === day}
        <button
          type="button"
          class:today={isToday}
          class:current
          aria-current={isToday ? "date" : undefined}
          data-current={current ? "" : undefined}
          onclick={() => onpick(w, d)}
        >
          <span class="dow">{dayName.slice(0, 3)}</span>
          <span class="lab">{name(w, d)}</span>
          {#if logged.has(`${w}:${d}`)}<span class="chk" aria-hidden="true">&#10003;</span><span class="sr-only">Logged</span>{/if}
        </button>
      {/each}
    </section>
  {/each}
</div>

<style>
  .drop {
    max-height: 60dvh;
    overflow-y: auto;
    padding: 0 14px 8px;
    background: var(--paper);
    border-bottom: 1.5px solid var(--ink);
  }
  h2 {
    padding: 10px 0 2px;
    font-size: 14px;
    color: var(--dim);
    letter-spacing: 0.04em;
  }
  button {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    min-height: 44px;
    padding: 0 8px;
    background: transparent;
    border: 0;
    border-left: 4px solid transparent;
    color: var(--ink);
    font: 600 17px/1.1 var(--cond);
    text-align: left;
    text-transform: uppercase;
    cursor: pointer;
  }
  .dow {
    width: 36px;
  }
  .lab {
    flex: 1;
  }
  .current {
    border-left-color: var(--ink);
  }
  .today {
    background: var(--ink);
    color: var(--paper);
  }
  .today.current {
    border-left-color: var(--paper);
  }
</style>
