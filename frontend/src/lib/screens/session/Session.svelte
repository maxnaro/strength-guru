<script lang="ts" module>
  import type { Prefill } from "$lib/domain/session";

  // Unsaved inputs outlive this component so they survive a trip to /swap or /guide.
  const unsaved = new Map<string, Prefill>();
</script>

<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { onMount } from "svelte";
  import { goto } from "$app/navigation";
  import { page } from "$app/state";
  import { getAppContext } from "$lib/app/context";
  import {
    dateValue,
    days,
    plan,
    todayKey,
    truth,
    type Row,
  } from "$lib/domain/training";
  import {
    dayTitle,
    firstOpenSet,
    nearestSession,
    sessionView,
    type SessionExercise,
    type SetView,
  } from "$lib/domain/session";
  import Button from "$lib/ui/Button.svelte";
  import Logo from "$lib/ui/Logo.svelte";
  import CalendarDrop from "./CalendarDrop.svelte";
  import ExerciseBlock from "./ExerciseBlock.svelte";
  import Menu from "./Menu.svelte";
  import SyncIndicator from "./SyncIndicator.svelte";

  const { training, run } = getAppContext();

  let menuOpen = $state(false);
  let calendarOpen = $state(false);
  let invalid = $state("");
  let extraByDay = $state<Record<string, Record<string, number>>>({});

  const params = $derived(page.url.searchParams);
  const tables = $derived($training.tables);
  const mesos = $derived<Row[]>(tables.mesocycles || []);
  const meso = $derived<Row | null>(
    mesos.find((m) => m.id === params.get("meso")) || mesos.find((m) => truth(m.is_active)) || null,
  );
  // Re-read the clock when the tab wakes or regains focus so "today" follows midnight.
  let clock = $state(Date.now());
  const today = $derived.by(() => {
    void clock;
    return todayKey(meso);
  });
  const index = (name: string, limit: number) => {
    const n = Number(params.get(name));
    return params.has(name) && Number.isInteger(n) && n >= 0 && n < limit ? n : null;
  };
  const selected = $derived.by(() => {
    if (!meso) return null;
    const week = index("w", Number(meso.num_weeks)) ?? today?.week;
    const day = index("d", days.length) ?? today?.day;
    return week === undefined || day === undefined ? null : { week, day };
  });
  const weekCount = $derived(Number(meso?.num_weeks) || 0);
  const dayKey = $derived(selected ? `${selected.week}:${selected.day}` : "");
  const view = $derived<SessionExercise[]>(
    meso && selected
      ? sessionView(tables, meso, selected.week, selected.day, extraByDay[dayKey] ?? {})
      : [],
  );
  const active = $derived.by(() => {
    const [slotId, i] = (params.get("set") ?? "").split(":");
    const found = view.find((e) => e.slotId === slotId);
    if (found && found.sets[Number(i)]) return { slotId, index: Number(i) };
    return firstOpenSet(view);
  });
  const title = $derived.by(() => {
    if (!meso || !selected) return "";
    const name = dayTitle(tables, meso, selected.day);
    return name === days[selected.day] ? name : `${days[selected.day].slice(0, 3)} · ${name}`;
  });
  const nextTraining = $derived.by(() => {
    if (!meso || !selected) return null;
    for (let n = selected.week * 7 + selected.day + 1; n < weekCount * 7; n++)
      if (plan(tables, meso.id, Math.floor(n / 7), n % 7).length)
        return { week: Math.floor(n / 7), day: n % 7 };
    return null;
  });
  const outside = $derived.by(() => {
    if (!meso) return null;
    return clock < dateValue(meso.start_date).getTime()
      ? `Starts ${dateValue(meso.start_date).toLocaleDateString(undefined, { weekday: "short", day: "numeric", month: "short" })}`
      : "Block complete";
  });

  onMount(() => {
    const tick = () => {
      if (document.visibilityState === "visible") clock = Date.now();
    };
    const timer = setInterval(tick, 60_000);
    document.addEventListener("visibilitychange", tick);
    window.addEventListener("focus", tick);
    return () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", tick);
      window.removeEventListener("focus", tick);
    };
  });

  function href(week: number, day: number, set?: string) {
    const q = new URLSearchParams();
    if (params.has("meso")) q.set("meso", params.get("meso")!);
    q.set("w", String(week));
    q.set("d", String(day));
    if (set) q.set("set", set);
    return appPath(`/?${q}`);
  }
  function go(week: number, day: number, set?: string) {
    void goto(href(week, day, set), { replaceState: true, reset: false });
  }
  function step(offset: number) {
    if (!selected) return;
    const n = selected.week * 7 + selected.day + offset;
    if (n >= 0 && n < weekCount * 7) go(Math.floor(n / 7), n % 7);
  }

  const draftKey = (slotId: string, i: number) =>
    `${meso?.id}:${selected?.week}:${selected?.day}:${slotId}:${i}`;
  const draftOf = (item: SessionExercise) => (set: SetView) =>
    unsaved.get(draftKey(item.slotId, set.index)) ?? set.prefill;
  function change(item: SessionExercise, i: number, patch: Partial<Prefill>) {
    const key = draftKey(item.slotId, i);
    unsaved.set(key, { ...(unsaved.get(key) ?? item.sets[i].prefill), ...patch });
    invalid = "";
  }
  function open(item: SessionExercise) {
    const next = item.sets.find((s) => !s.done)?.index ?? 0;
    invalid = "";
    go(selected!.week, selected!.day, `${item.slotId}:${next}`);
  }
  function addSet(item: SessionExercise) {
    // Grow from what is shown, which can exceed the plan when logged sets go beyond it.
    extraByDay[dayKey] = { ...extraByDay[dayKey], [item.slotId]: item.total + 1 - item.planned };
    go(selected!.week, selected!.day, `${item.slotId}:${item.total}`);
  }
  function leave(path: "/swap" | "/guide", item: SessionExercise) {
    const q = new URLSearchParams({
      w: String(selected!.week),
      d: String(selected!.day),
      slot: item.slotId,
      // Back returns to this set so its unsaved inputs restore.
      set: `${item.slotId}:${active?.slotId === item.slotId ? active.index : (item.sets.find((s) => !s.done)?.index ?? 0)}`,
    });
    if (params.has("meso")) q.set("meso", params.get("meso")!);
    void goto(appPath(`${path}?${q}`));
  }

  /** The set to log after set `i` of `item`, from the view as it was before the log. */
  function nextSet(item: SessionExercise, i: number) {
    const same = item.sets.find((s) => s.index !== i && !s.done);
    if (same) return { slotId: item.slotId, index: same.index };
    const at = view.findIndex((e) => e.slotId === item.slotId);
    for (const ex of view.slice(at + 1)) {
      const open = ex.sets.find((s) => !s.done);
      if (open) return { slotId: ex.slotId, index: open.index };
    }
    return null;
  }

  // A double tap must not land on the next set after the first log re-renders the table:
  // ignore Log while a save runs and for a short cooldown after it. Edit and navigation are unaffected.
  const cooldownMs = 400;
  let saving = false;
  let loggedAt = 0;
  async function log(item: SessionExercise, i: number) {
    if (saving || Date.now() - loggedAt < cooldownMs) return;
    const key = draftKey(item.slotId, i);
    const { weight, reps, rir } = unsaved.get(key) ?? item.sets[i].prefill;
    if (!Number.isFinite(weight) || weight < 0 || weight > 500) {
      invalid = "Enter a weight between 0 and 500 kg.";
      return;
    }
    if (!Number.isInteger(reps) || reps < 1 || reps > 50) {
      invalid = "Enter a whole number of reps between 1 and 50.";
      return;
    }
    invalid = "";
    const { week, day } = selected!;
    saving = true;
    await run(async () => {
      const s = await training.command("getOrCreateSessionLog", {
        mesoId: meso!.id,
        weekIdx: week,
        dayIdx: day,
      });
      await training.command("upsertSetEntry", {
        sessionId: s.id,
        exerciseId: item.exercise.id,
        slotId: item.slotId,
        setIndex: i,
        weight,
        reps,
        rir,
        done: true,
        loggedAt: new Date().toISOString(),
      });
      unsaved.delete(key);
      // With no set in the URL the active set already follows the day order. Otherwise stay
      // in this exercise, then move to the next exercise with open sets, and only then wrap.
      if (page.url.searchParams.has("set")) {
        const next = nextSet(item, i);
        go(week, day, next ? `${next.slotId}:${next.index}` : undefined);
      }
    });
    loggedAt = Date.now();
    saving = false;
  }
</script>

{#if !meso}
  <main class="plain">
    <div class="corner"><SyncIndicator /></div>
    <Logo size={150} />
    <h1 class="word">Strength Guru</h1>
    <p>No active plan.</p>
    <div class="cta"><Button onclick={() => goto(appPath("/new"))}>New plan</Button></div>
  </main>
{:else}
  <Menu open={menuOpen} onclose={() => (menuOpen = false)} />
  <main>
    <header class="top">
      {#if selected}
        <button
          type="button"
          class="plan"
          aria-label={calendarOpen ? "Close calendar" : "Open calendar"}
          aria-expanded={calendarOpen}
          onclick={() => (calendarOpen = !calendarOpen)}
        >
          {meso.name} &middot; W{selected.week + 1} &#9662;
        </button>
      {:else}
        <span class="plan">{meso.name}</span>
      {/if}
      <div class="tools">
        <SyncIndicator />
        <button type="button" class="menu" aria-label="Open menu" onclick={() => (menuOpen = true)}>&#8801;</button>
      </div>
    </header>

    {#if selected}
      {#if calendarOpen}
        <CalendarDrop
          {tables}
          {meso}
          week={selected.week}
          day={selected.day}
          {today}
          onpick={(w, d) => {
            calendarOpen = false;
            go(w, d);
          }}
        />
      {/if}
      <div class="day">
        <button
          type="button"
          aria-label="Previous day"
          disabled={selected.week === 0 && selected.day === 0}
          onclick={() => step(-1)}>&lsaquo;</button
        >
        <h1>{title}</h1>
        <button
          type="button"
          aria-label="Next day"
          disabled={selected.week * 7 + selected.day + 1 >= weekCount * 7}
          onclick={() => step(1)}>&rsaquo;</button
        >
      </div>
      {#if view.length === 0}
        <div class="state">
          <p class="big">Rest</p>
          {#if nextTraining}
            <a href={href(nextTraining.week, nextTraining.day)}>
              Next training day: {days[nextTraining.day].slice(0, 3)}
            </a>
          {/if}
        </div>
      {:else}
        {#each view as item (item.slotId)}
          {@const isOpen = active?.slotId === item.slotId}
          <ExerciseBlock
            {item}
            open={isOpen}
            activeIndex={isOpen ? active!.index : null}
            {invalid}
            draft={draftOf(item)}
            onopen={() => open(item)}
            onchange={(i, patch) => change(item, i, patch)}
            onedit={(i) => go(selected!.week, selected!.day, `${item.slotId}:${i}`)}
            onlog={() => log(item, active!.index)}
            onswap={() => leave("/swap", item)}
            onguide={() => leave("/guide", item)}
            onadd={() => addSet(item)}
          />
        {/each}
      {/if}
    {:else}
      {@const nearest = nearestSession(tables, meso)}
      <div class="state">
        <h1 class="big">{outside}</h1>
        {#if nearest}
          <a href={href(nearest.week, nearest.day)}>Open nearest session</a>
        {/if}
      </div>
    {/if}
  </main>
{/if}

<style>
  main {
    padding-bottom: 32px;
  }
  .top {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding: 0 8px 0 14px;
    border-bottom: 1.5px solid var(--ink);
  }
  .plan {
    min-height: 44px;
    min-width: 0;
    padding: 0;
    overflow: hidden;
    background: transparent;
    border: 0;
    color: var(--ink);
    font: 700 16px/1 var(--cond);
    letter-spacing: 0.04em;
    text-align: left;
    text-overflow: ellipsis;
    text-transform: uppercase;
    white-space: nowrap;
    cursor: pointer;
  }
  span.plan {
    display: inline-flex;
    align-items: center;
  }
  .tools {
    display: flex;
    align-items: center;
    flex-shrink: 0;
  }
  .menu {
    width: 44px;
    height: 44px;
    padding: 0;
    background: transparent;
    border: 0;
    color: var(--ink);
    font-size: 26px;
    cursor: pointer;
  }
  .day {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 4px 0;
  }
  .day button {
    width: 52px;
    height: 44px;
    padding: 0;
    background: transparent;
    border: 0;
    color: var(--ink);
    font-size: 30px;
    line-height: 1;
    cursor: pointer;
  }
  .day button:disabled {
    opacity: 0.3;
    cursor: default;
  }
  .day h1 {
    flex: 1;
    text-align: center;
    font-size: 20px;
    letter-spacing: 0.04em;
  }
  .state {
    display: grid;
    justify-items: start;
    gap: 12px;
    padding: 20px 14px;
  }
  .big {
    margin: 0;
    font: 700 28px/1.1 var(--cond);
    text-transform: uppercase;
  }
  .state a {
    display: inline-flex;
    align-items: center;
    min-height: 44px;
    color: var(--ink);
    font: 600 17px/1 var(--cond);
    text-transform: uppercase;
  }
  @media (min-width: 720px) {
    .menu {
      display: none;
    }
  }
  .plain {
    position: relative;
    display: grid;
    justify-items: center;
    align-content: center;
    gap: 14px;
    min-height: 100dvh;
    padding: 32px 24px;
    text-align: center;
  }
  .corner {
    position: absolute;
    top: 4px;
    right: 8px;
  }
  .word {
    font-size: 30px;
    letter-spacing: 0.04em;
  }
  .plain p {
    margin: 0;
  }
  .cta {
    width: min(100%, 22rem);
    margin-top: 8px;
  }
</style>
