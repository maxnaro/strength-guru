<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { getAppContext } from "$lib/app/context";
  import { historyIndex } from "$lib/domain/history";
  import Chart from "$lib/ui/Chart.svelte";
  import Field from "$lib/ui/Field.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import Segmented from "$lib/ui/Segmented.svelte";

  const { training } = getAppContext();

  let query = $state("");
  let sort = $state("change");

  // One pass over the replica per change of data, never per row.
  const rows = $derived(historyIndex($training.tables, "9w", new Date()));
  const shown = $derived.by(() => {
    const q = query.trim().toLowerCase();
    const found = rows.filter((r) => !q || r.name.toLowerCase().includes(q));
    if (sort === "name") return [...found].sort((a, b) => a.name.localeCompare(b.name));
    if (sort === "recent") return [...found].sort((a, b) => b.lastAt.getTime() - a.lastAt.getTime());
    return found;
  });
  const pct = (n: number) => `${n > 0 ? "+" : n < 0 ? "−" : ""}${Math.abs(n)}%`;
</script>

<main>
  <ScreenHeader back="/" title="History" />
  <div class="page">
    <Field label="Search exercises" type="search" bind:value={query} />
    <div class="sort"><Segmented label="Sort by" bind:value={sort} options={[
      { value: "change", label: "Change" },
      { value: "name", label: "Name" },
      { value: "recent", label: "Recent" },
    ]} /></div>

    {#if rows.length === 0}
      <p class="empty">Nothing logged yet. Log a set and it shows up here.</p>
    {:else if shown.length === 0}
      <p class="empty">No exercises match.</p>
    {:else}
      <ul aria-label="Exercises">
        {#each shown as r (r.exerciseId)}
          <li>
            <a href={appPath(`/history/${encodeURIComponent(r.exerciseId)}`)}>
              <span class="who">
                <span class="name">{r.name}</span>
                <span class="group">{r.group}</span>
              </span>
              <span class="num">
                <span class="e1rm">{r.e1rm === null ? "–" : `${Math.round(r.e1rm)} kg`}</span>
                <span class="chg">
                  {#if r.stalled}stalled{:else if r.changePct !== null}{pct(r.changePct)}{:else}&nbsp;{/if}
                </span>
              </span>
              <span class="spark" aria-hidden="true">
                <Chart kind="spark" height={32} label="e1RM trend" points={r.spark.map((y, i) => ({ x: new Date(i), y, deload: false }))} />
              </span>
            </a>
          </li>
        {/each}
      </ul>
    {/if}
  </div>
</main>

<style>
  .page {
    width: 100%;
    max-width: 640px;
    margin: 0 auto;
    padding: 14px 14px 24px;
  }
  .sort {
    margin: 10px 0 4px;
  }
  .empty {
    color: var(--dim);
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  li {
    border-bottom: 1px solid var(--rule);
  }
  a {
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 56px;
    padding: 8px 0;
    color: var(--ink);
    text-decoration: none;
  }
  .who {
    flex: 1;
    min-width: 0;
  }
  .name {
    display: block;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 19px;
    line-height: 1.1;
    text-transform: uppercase;
  }
  .group {
    display: block;
    color: var(--dim);
    font-size: 13px;
  }
  .num {
    flex: none;
    text-align: right;
    font-family: var(--cond);
    font-weight: 600;
  }
  .e1rm {
    display: block;
    font-size: 18px;
  }
  .chg {
    display: block;
    color: var(--dim);
    font-size: 14px;
    text-transform: uppercase;
  }
  .spark {
    flex: none;
    width: 64px;
  }
</style>
