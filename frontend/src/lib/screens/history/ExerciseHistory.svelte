<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { page } from "$app/state";
  import { getAppContext } from "$lib/app/context";
  import {
    exerciseSessions,
    series,
    stats,
    type HSession,
    type Metric,
    type Range,
  } from "$lib/domain/history";
  import { truth, type Row } from "$lib/domain/training";
  import Chart from "$lib/ui/Chart.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import Segmented from "$lib/ui/Segmented.svelte";

  const { training } = getAppContext();

  const metrics: Record<Metric, { label: string; kind: "line" | "step" | "bar"; unit: string }> = {
    e1rm: { label: "e1RM", kind: "line", unit: "kg" },
    heaviest: { label: "Heaviest", kind: "step", unit: "kg" },
    volume: { label: "Volume", kind: "bar", unit: "kg" },
    sets: { label: "Sets", kind: "bar", unit: "" },
  };
  const ranges: { value: Range; label: string }[] = [
    { value: "9w", label: "9 wk" },
    { value: "block", label: "Block" },
    { value: "3m", label: "3 mo" },
    { value: "1y", label: "1 yr" },
    { value: "all", label: "All" },
  ];

  let metric = $state<Metric>("e1rm");
  let range = $state<Range>("9w");

  const tables = $derived($training.tables);
  const id = $derived(page.params.exercise ?? "");
  const exercise = $derived<Row | undefined>((tables.exercises || []).find((e: Row) => e.id === id));
  const sessions = $derived(exerciseSessions(tables, id));
  const active = $derived<Row | undefined>((tables.mesocycles || []).find((m: Row) => truth(m.is_active)));
  const points = $derived(series(sessions, metric, range, new Date(), active));
  const st = $derived(stats(points));
  const m = $derived(metrics[metric]);
  const known = $derived(new Set((tables.mesocycles || []).map((x: Row) => x.id)));

  const val = (v: number | null) =>
    v === null ? "–" : `${Math.round(v * 10) / 10}${m.unit ? ` ${m.unit}` : ""}`;
  const change = (n: number | null) =>
    n === null ? "–" : `${n > 0 ? "+" : n < 0 ? "−" : ""}${Math.abs(n)}%`;
  const kg = (n: number) => String(Math.round(n * 10) / 10);
  const when = (d: Date) =>
    d.toLocaleDateString(undefined, { weekday: "short", day: "numeric", month: "short" });
  function href(s: HSession) {
    if (s.week < 0 || !known.has(s.mesoId)) return null;
    const q = new URLSearchParams();
    if (s.mesoId !== active?.id) q.set("meso", s.mesoId);
    q.set("w", String(s.week));
    q.set("d", String(s.day));
    return `/?${q}`;
  }
</script>

<main>
  {#if exercise && sessions.length}
    <ScreenHeader
      back="/history"
      title={exercise.name}
      sub="{exercise.group} · {sessions.length} {sessions.length === 1 ? 'session' : 'sessions'}"
    />
    <div class="page">
      <label class="range">
        <span class="lbl">Range</span>
        <select bind:value={range}>
          {#each ranges as r (r.value)}<option value={r.value}>{r.label}</option>{/each}
        </select>
      </label>
      <div class="metric">
        <Segmented
          label="Metric"
          bind:value={metric as string}
          options={(Object.keys(metrics) as Metric[]).map((k) => ({ value: k, label: metrics[k].label }))}
        />
      </div>

      <Chart {points} kind={m.kind} height={220} label={m.label} unit={m.unit} />

      <dl class="stats">
        <div><dt>Now</dt><dd>{val(st.now)}</dd></div>
        <div><dt>Best</dt><dd>{val(st.best)}</dd></div>
        <div><dt>Change</dt><dd>{change(st.changePct)}</dd></div>
      </dl>

      <ul aria-label="Sessions">
        {#each sessions as s (s.sessionId)}
          {@const to = href(s)}
          <li>
            {#if to}<a href={appPath(to)}>{@render row(s)}<span class="chev" aria-hidden="true">&rsaquo;</span></a>
            {:else}<div class="plain">{@render row(s)}</div>{/if}
          </li>
        {/each}
      </ul>
    </div>
  {:else}
    <ScreenHeader back="/history" title={exercise?.name ?? "Exercise"} />
    <p class="empty">No logged sets for this exercise.</p>
  {/if}
</main>

{#snippet row(s: HSession)}
  <span class="date">{when(s.date)}{#if s.deload}<b class="dl"><span aria-hidden="true">DL</span><span class="sr-only">Deload</span></b>{/if}</span>
  <span class="sets">{s.sets.map((x) => `${kg(x.weight)}×${x.reps}`).join(" · ")}</span>
{/snippet}

<style>
  .page {
    width: 100%;
    max-width: 640px;
    margin: 0 auto;
    padding: 14px 14px 24px;
  }
  .empty {
    padding: 14px;
    color: var(--dim);
  }
  .range {
    display: block;
    margin-bottom: 10px;
  }
  .lbl {
    display: block;
    margin-bottom: 4px;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 500;
    font-size: 13px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
  }
  select {
    width: 100%;
  }
  .metric {
    margin-bottom: 14px;
  }
  .stats {
    display: flex;
    margin: 12px 0 8px;
    border-top: 1.5px solid var(--ink);
    border-bottom: 1px solid var(--rule);
  }
  .stats div {
    flex: 1;
    padding: 8px 0;
  }
  dt {
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 500;
    font-size: 13px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
  }
  dd {
    margin: 0;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 22px;
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  li {
    border-bottom: 1px solid var(--rule);
  }
  a,
  .plain {
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 48px;
    padding: 6px 0;
    color: var(--ink);
    text-decoration: none;
  }
  .date {
    flex: none;
    width: 7.5em;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 16px;
    text-transform: uppercase;
  }
  .dl {
    margin-left: 6px;
    padding: 0 4px;
    border: 1px solid var(--dim);
    color: var(--dim);
    font-size: 12px;
  }
  .sets {
    flex: 1;
    min-width: 0;
    font-family: var(--cond);
    font-weight: 500;
    font-size: 16px;
  }
  .chev {
    color: var(--dim);
    font-size: 22px;
  }
</style>
