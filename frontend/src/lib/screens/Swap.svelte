<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { goto } from "$app/navigation";
  import { page } from "$app/state";
  import { getAppContext } from "$lib/app/context";
  import { exerciseSessions } from "$lib/domain/history";
  import { groupName, plan, target, truth, type Row } from "$lib/domain/training";
  import Field from "$lib/ui/Field.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import Segmented from "$lib/ui/Segmented.svelte";

  const { training, run } = getAppContext();

  const params = $derived(page.url.searchParams);
  const tables = $derived($training.tables);
  const meso = $derived<Row | undefined>(
    (tables.mesocycles || []).find((m: Row) => m.id === params.get("meso")) ||
      (tables.mesocycles || []).find((m: Row) => truth(m.is_active)),
  );
  const index = (name: string) => {
    const n = Number(params.get(name));
    return params.has(name) && Number.isInteger(n) && n >= 0 ? n : null;
  };
  const week = $derived(index("w"));
  const day = $derived(index("d"));
  const slot = $derived((tables.exercise_slots || []).find((s: Row) => s.id === params.get("slot")));
  const current = $derived<Row | undefined>((tables.exercises || []).find((e: Row) => e.id === slot?.exercise_id));
  const valid = $derived(Boolean(meso && current && week !== null && day !== null));

  let scope = $state<string>("session");
  let search = $state("");

  const query = $derived(search.trim());
  const inSession = $derived(
    new Set(valid ? plan(tables, meso!.id, week!, day!).map((e: Row) => e.id) : []),
  );
  const candidates = $derived.by(() => {
    if (!current) return [];
    const group = groupName(current.group);
    const q = query.toLowerCase();
    return (tables.exercises as Row[])
      .filter((e) => e.id !== current.id && groupName(e.group) === group)
      .filter((e) => !q || String(e.name).toLowerCase().includes(q))
      .sort((a, b) => String(a.name).localeCompare(String(b.name)));
  });
  // Offer Add unless the list already shows this exact name. A name from another muscle group
  // is not listed, and findOrCreateExerciseByName reuses the existing exercise for it.
  const exists = $derived(
    Boolean(query) &&
      [current, ...candidates].some((e) => String(e?.name).toLowerCase() === query.toLowerCase()),
  );

  const kg = (n: number) => String(Math.round(n * 10) / 10);
  function lastDone(e: Row) {
    if (inSession.has(e.id)) return "in today's session";
    const latest = exerciseSessions(tables, e.id)[0];
    if (!latest) return "never done";
    const best = latest.sets.reduce((a, b) => (b.weight > a.weight || (b.weight === a.weight && b.reps > a.reps) ? b : a));
    return `last ${kg(best.weight)}×${best.reps}`;
  }

  function back(set?: string) {
    const q = new URLSearchParams();
    if (params.has("meso")) q.set("meso", params.get("meso")!);
    q.set("w", String(week));
    q.set("d", String(day));
    const s = set ?? params.get("set");
    if (s) q.set("set", s);
    return `/?${q}`;
  }

  async function swap(pick: () => Promise<Row>) {
    if (!valid) return;
    let slotId = "";
    const ok = await run(async () => {
      const newExercise = await pick();
      const start = week!;
      const forward = scope === "forward";
      const created = await training.command("createExerciseSlot", { mesoId: meso!.id, exerciseId: newExercise.id });
      const t = target(tables, meso!.id, start, slot!.id);
      if (t)
        await training.command(forward ? "applyWeekTargetForward" : "upsertWeekTarget", {
          mesoId: meso!.id,
          weekIdx: start,
          fromWeekIdx: start,
          numWeeks: meso!.num_weeks,
          slotId: created.id,
          reps: t.reps,
          rir: t.rir,
        });
      const ids = plan(tables, meso!.id, start, day!).map((x: Row) => (x.slotId === slot!.id ? created.id : x.slotId));
      await training.command(forward ? "setWeekForwardOverride" : "setDayOverride", {
        mesoId: meso!.id,
        weekIdx: start,
        fromWeek: start,
        numWeeks: meso!.num_weeks,
        dayIdx: day!,
        slotIds: ids,
      });
      if (forward && start === 0)
        await training.command("setDayOverride", { mesoId: meso!.id, weekIdx: -1, dayIdx: day!, slotIds: ids });
      slotId = created.id;
    });
    if (ok) void goto(appPath(back(`${slotId}:0`)), { replaceState: true });
  }
  const choose = (e: Row) => swap(async () => e);
  const addCustom = () =>
    swap(() => training.command("findOrCreateExerciseByName", { name: query, group: groupName(current!.group) }));
</script>

<main>
  <ScreenHeader
    back={valid ? back() : "/"}
    title={current ? `Swap ${current.name}` : "Swap"}
    sub="Sets already logged stay as they are"
  />
  {#if valid}
    <div class="search"><Field label="Search or add exercise" bind:value={search} /></div>
    <ul class="list" aria-label="Exercises">
      {#if query && !exists}
        <li>
          <button type="button" onclick={addCustom}>
            <span class="name">Add &ldquo;{query}&rdquo;</span>
            <span class="last">new {groupName(current!.group)} exercise</span>
          </button>
        </li>
      {/if}
      {#each candidates as e (e.id)}
        <li>
          <button type="button" onclick={() => choose(e)}>
            <span class="name">{e.name}</span>
            <span class="last">{lastDone(e)}</span>
          </button>
        </li>
      {/each}
    </ul>
    <div class="scope">
      <span class="lbl">Replace for</span>
      <Segmented
        label="Replace for"
        bind:value={scope}
        options={[
          { value: "session", label: "This session" },
          { value: "forward", label: "Rest of plan" },
        ]}
      />
    </div>
  {:else}
    <p class="note">Exercise not found.</p>
  {/if}
</main>

<style>
  main {
    padding-bottom: 110px;
  }
  .search {
    padding: 12px 14px;
  }
  .list {
    margin: 0;
    padding: 0;
    list-style: none;
    border-top: 1.5px solid var(--ink);
  }
  li {
    border-bottom: 1.5px solid var(--ink);
  }
  li button {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    width: 100%;
    min-height: 52px;
    padding: 8px 14px;
    background: transparent;
    border: 0;
    color: var(--ink);
    text-align: left;
    cursor: pointer;
  }
  .name {
    font: 700 18px/1.15 var(--cond);
    text-transform: uppercase;
  }
  .last {
    flex: none;
    color: var(--dim);
    font-size: 14px;
  }
  .scope {
    position: fixed;
    right: 0;
    bottom: 0;
    left: 0;
    display: grid;
    gap: 4px;
    max-width: 640px;
    margin: 0 auto;
    padding: 10px 14px calc(10px + env(safe-area-inset-bottom));
    background: var(--paper);
    border-top: 1.5px solid var(--ink);
  }
  .lbl {
    color: var(--dim);
    font: 600 12px/1 var(--cond);
    letter-spacing: 0.06em;
    text-transform: uppercase;
  }
  .note {
    padding: 14px;
  }
</style>
