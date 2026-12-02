<script lang="ts">
  import { page } from "$app/state";
  import { getAppContext } from "$lib/app/context";
  import { truth, type Row } from "$lib/domain/training";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";

  const { training, api } = getAppContext();

  const params = $derived(page.url.searchParams);
  const tables = $derived($training.tables);
  const meso = $derived<Row | undefined>(
    (tables.mesocycles || []).find((m: Row) => m.id === params.get("meso")) ||
      (tables.mesocycles || []).find((m: Row) => truth(m.is_active)),
  );
  const slot = $derived((tables.exercise_slots || []).find((s: Row) => s.id === params.get("slot")));
  const exercise = $derived<Row | undefined>(
    (tables.exercises || []).find((e: Row) => e.id === slot?.exercise_id),
  );
  const back = $derived.by(() => {
    const q = new URLSearchParams();
    if (params.has("meso")) q.set("meso", params.get("meso")!);
    for (const k of ["w", "d", "set"]) if (params.has(k)) q.set(k, params.get(k)!);
    return `/?${q}`;
  });
  const name = $derived<string>(exercise?.name ?? "");

  let videos = $state<{ id: string; title: string }[]>([]);
  let loading = $state(true);
  let error = $state("");
  let loaded = "";

  $effect(() => {
    const n = name;
    if (!n || loaded === n) return;
    loaded = n;
    loading = true;
    error = "";
    videos = [];
    api<{ videos: { id: string; title: string }[] }>(`guides?exercise=${encodeURIComponent(n)}`).then(
      (r) => {
        if (loaded === n) {
          videos = r.videos;
          loading = false;
        }
      },
      () => {
        if (loaded !== n) return;
        error = "Could not load guides. You can still search YouTube.";
        loading = false;
      },
    );
  });
</script>

<main>
  <ScreenHeader back={meso ? back : "/"} title={name ? `Guide ${name}` : "Guide"} />
  {#if name}
    <ul class="list" aria-label="Guides">
      {#if loading}<li class="note">Loading guides…</li>{/if}
      {#if error}<li class="note" role="alert">{error}</li>{/if}
      {#each videos as v (v.id)}
        <li>
          <a href={`/guide/${v.id}`} target="_blank" rel="noopener noreferrer">
            <span class="title">{v.title}</span><span aria-hidden="true">&nearr;</span>
          </a>
        </li>
      {/each}
      <li>
        <a
          href={`https://www.youtube.com/results?search_query=${encodeURIComponent(name)}`}
          target="_blank"
          rel="noopener noreferrer"
        >
          <span class="title">Search YouTube for &ldquo;{name}&rdquo;</span><span aria-hidden="true">&nearr;</span>
        </a>
      </li>
    </ul>
  {:else}
    <p class="note">Exercise not found.</p>
  {/if}
</main>

<style>
  .list {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  li {
    border-bottom: 1.5px solid var(--ink);
  }
  a {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    min-height: 52px;
    padding: 8px 14px;
    color: var(--ink);
    font: 600 18px/1.15 var(--cond);
    text-decoration: none;
    text-transform: uppercase;
  }
  .note {
    margin: 0;
    padding: 14px;
    color: var(--dim);
  }
  li.note {
    border-bottom: 0;
  }
</style>
