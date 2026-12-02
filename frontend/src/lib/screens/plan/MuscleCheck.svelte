<script lang="ts">
  import { setsPerMuscle, type PlanView } from "$lib/domain/plan-model";
  import { title } from "$lib/domain/training";

  let { view, weekIdx = 0 }: { view: PlanView; weekIdx?: number } = $props();
  const uid = $props.id();

  const rows = $derived(setsPerMuscle(view, weekIdx));
  const scale = $derived(
    Math.max(1, ...rows.map((r) => Math.max(r.sets, r.min, Number.isFinite(r.max) ? r.max : 0))),
  );
  const pct = (n: number) => `${Math.min(100, (n / scale) * 100)}%`;
  const range = (min: number, max: number) =>
    Number.isFinite(max) ? `, target ${min} to ${max}` : "";
</script>

<section aria-labelledby="{uid}-title">
  <div class="head">
    <h2 id="{uid}-title" class="lbl">Sets / muscle · Week {weekIdx + 1}</h2>
    <span class="key" aria-hidden="true"><i class="tick"></i> = target</span>
  </div>
  <ul aria-label="Sets per muscle, week {weekIdx + 1}">
    {#each rows as r (r.muscle)}
      <li>
        <span class="name">{title(r.muscle)}</span>
        <span class="track" aria-hidden="true">
          <span class="bar" style:width={pct(r.sets)}></span>
          {#if r.min > 0}<i class="tick" style:left={pct(r.min)}></i>{/if}
        </span>
        <span class="n">{r.sets}<span class="sr-only"> sets{range(r.min, r.max)}</span></span>
        <span class="flag">
          {#if r.flag}<span class="mark" aria-hidden="true">&#9650;</span>
            {r.flag === "low" ? "below target" : "above max"}{/if}
        </span>
      </li>
    {/each}
  </ul>
</section>

<style>
  section {
    padding: 14px 14px 10px;
    border-bottom: 1px solid var(--rule);
  }
  .head {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    margin-bottom: 6px;
  }
  .lbl,
  .key {
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: var(--dim);
  }
  .key {
    display: inline-flex;
    align-items: center;
    gap: 4px;
  }
  .key .tick {
    position: static;
    display: inline-block;
    height: 12px;
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  li {
    display: grid;
    grid-template-columns: 6.5em 1fr 2em 7.5em;
    align-items: center;
    gap: 8px;
    min-height: 26px;
  }
  .name {
    font-size: 14px;
  }
  .track {
    position: relative;
    height: 10px;
  }
  .bar {
    display: block;
    height: 100%;
    background: var(--ink);
  }
  .tick {
    position: absolute;
    top: -3px;
    width: 2px;
    height: 16px;
    margin-left: -1px;
    background: var(--signal);
  }
  .n {
    font-family: var(--cond);
    font-weight: 600;
    font-size: 16px;
    text-align: right;
  }
  .flag {
    font-size: 13px;
    font-weight: 500;
    white-space: nowrap;
  }
  .mark {
    color: var(--signal);
    font-size: 10px;
  }
</style>
