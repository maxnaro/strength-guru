<script lang="ts">
  import { tick } from "svelte";
  import Icon from "./Icon.svelte";
  import Plate from "./Plate.svelte";
  import SetRow from "./SetRow.svelte";
  import {
    dateValue,
    days,
    formatReps,
    formatRir,
    groupStyle,
    plan,
    primary,
    target,
    title,
    truth,
    type Row,
    type Tables,
  } from "$lib/domain/training";

  type SessionKey = { week: number; day: number };
  export let meso: Row;
  export let tables: Tables;
  export let today: SessionKey | null;
  export let effective: SessionKey | null;
  export let week: number;
  export let day: number;
  export let items: Row[];
  export let group: string;
  export let split: string | null;
  export let currentEntries: Row[];
  export let previousSets: Map<string, Row>;
  export let extra: Record<string, number>;
  export let activeSet: string;
  export let open: (sheet: Row) => void;
  export let resetToday: () => void;
  export let chooseDay: (week: number, day: number, reset?: boolean) => void;
  export let stepDay: (offset: number, reset?: boolean) => void;
  export let activateSet: (slot: string, index: number) => void;
  export let saveSet: (
    exercise: Row,
    index: number,
    weight: number | null,
    reps: number,
    rir: number,
  ) => Promise<void>;
  export let showGuides: (exercise: Row) => void;

  let touchStart: { x: number; y: number } | null = null;

  $: planned = items.flatMap((item) =>
    Array.from(
      { length: target(tables, meso.id, week, item.slotId)?.reps.length ?? 3 },
      (_, index) => `${item.slotId}:${index}`,
    ),
  );
  $: logged = new Set(
    currentEntries
      .filter((entry) => truth(entry.done))
      .map((entry) => `${entry.slot_id}:${entry.set_index}`),
  );
  $: firstUnfinished = planned.find((set) => !logged.has(set));
  $: plannedCount = planned.length;
  $: doneCount = planned.filter((set) => logged.has(set)).length;

  function slotEntries(entries: Row[], slot: string) {
    return entries
      .filter((entry) => entry.slot_id === slot && truth(entry.done))
      .sort((a, b) => a.set_index - b.set_index);
  }

  function revealSelectedWeek(picker: HTMLDivElement, weekIndex: number) {
    let index = weekIndex;
    function reveal() {
      const button = picker.children[index];
      if (!button || button.getAttribute("aria-pressed") !== "true") return;
      const viewport = picker.getBoundingClientRect();
      const bounds = button.getBoundingClientRect();
      const left = bounds.left - viewport.left - 8;
      const right = bounds.right - viewport.right + 8;
      picker.scrollLeft += Math.min(0, left) + Math.max(0, right);
    }
    const observer = new ResizeObserver(reveal);
    observer.observe(picker);
    void document.fonts.ready.then(reveal);
    return {
      update(next: number) {
        index = next;
        void tick().then(reveal);
      },
      destroy() {
        observer.disconnect();
      },
    };
  }
  function beginSwipe(event: TouchEvent) {
    touchStart = null;
    const e = event.target as HTMLElement;
    if (e.closest(".week-picker,button,input,a,select,textarea")) return;
    touchStart = {
      x: event.changedTouches[0].clientX,
      y: event.changedTouches[0].clientY,
    };
  }
  function finishSwipe(event: TouchEvent) {
    if (!touchStart || !meso) return;
    const dx = event.changedTouches[0].clientX - touchStart.x,
      dy = event.changedTouches[0].clientY - touchStart.y;
    touchStart = null;
    if (Math.abs(dx) > 75 && Math.abs(dx) > Math.abs(dy) * 1.5) {
      stepDay(dx < 0 ? 1 : -1, false);
    }
  }
</script>

<header class="session-header row" style={groupStyle(group)}>
  <h1 class="grow">
    {effective
      ? split
        ? `${split}${split.endsWith("Session") ? "" : " Session"}`
        : `${title(group)} Session`
      : "Log"}
  </h1>
  {#if today && (today.week !== week || today.day !== day)}
    <button class="soft today-shortcut" on:click={resetToday}>Today</button>
  {/if}
  <button
    class="soft rep-calculator"
    aria-label="Rep Calculator"
    on:click={() => open({ kind: "calculator", title: "Rep Calculator" })}
  >
    <Icon name="calculate_outlined" size={18} /> Rep calc
  </button>
</header>

{#if !effective}
  <div class="empty">
    <h2>
      {dateValue(meso.start_date) > new Date()
        ? "Your mesocycle starts soon."
        : "Mesocycle complete!"}
    </h2>
    <p class="muted">Choose a session or start your next block in Meso.</p>
    <a class="solid" href="/meso">Open Meso →</a>
  </div>
{:else}
  <div
    class="log-page"
    role="region"
    aria-label="Training session"
    style={groupStyle(group)}
    on:touchstart={beginSwipe}
    on:touchend={finishSwipe}
    on:touchcancel={() => (touchStart = null)}
  >
    <div class="week-picker" use:revealSelectedWeek={week}>
      {#each Array(meso.num_weeks) as _, w}<button
          class:selected={w === week}
          aria-pressed={w === week}
          on:click={() => chooseDay(w, day, false)}
        >
          WEEK {w + 1}
        </button>{/each}
    </div>
    <div class="day-picker">
      {#each days as d, di}{@const g = primary(
          plan(tables, meso.id, week, di),
        )}<button
          class:selected={day === di}
          aria-pressed={day === di}
          style={groupStyle(g)}
          aria-label={d}
          on:click={() => chooseDay(week, di, false)}
        >
          {d[0]}
        </button>{/each}
    </div>
    <div class="session-layout">
      <div class="session-logger">
        {#if !items.length}<div class="empty">
            <h2>Recovery day.</h2>
            <p class="muted">Rest up.</p>
          </div>{:else}{#key `${meso.id}:${week}:${day}`}<div
              class="exercise-list"
            >
              {#each items as e (e.slotId)}{@const t = target(
                  tables,
                  meso.id,
                  week,
                  e.slotId,
                )}{@const es = slotEntries(
                  currentEntries,
                  e.slotId,
                )}{@const count = Math.max(
                  (t?.reps.length ?? 3) + (extra[e.slotId] || 0),
                  es.length
                    ? Math.max(...es.map((x: Row) => x.set_index)) + 1
                    : 0,
                )}
                <section class="card exercise-card" style={groupStyle(e.group)}>
                  <header class="row">
                    <span class="dot"></span>
                    <h2>{e.name}</h2>
                    <button
                      class="icon push"
                      aria-label={`Exercise guide for ${e.name}`}
                      on:click={() => showGuides(e)}
                    >
                      <Icon name="play_circle_outline" size={18} />
                    </button>{#if es.length >= count}<span
                        class="chip success-text"
                      >
                        DONE
                      </span>{/if}<button
                      class="icon"
                      aria-label={`Swap ${e.name}`}
                      on:click={() =>
                        open({
                          kind: "swap",
                          title: "Swap Exercise",
                          e,
                          day,
                          scope: "session",
                        })}
                    >
                      <Icon name="swap_horiz" size={18} />
                    </button>
                  </header>
                  {#if t}<p class="eyebrow target-description">
                      TARGET · {formatReps(t.reps)} · {formatRir(t.rir)}
                    </p>{/if}{#each Array(count) as _, i}{@const saved =
                      es.find((x: Row) => x.set_index === i)}<SetRow
                      index={i}
                      reps={t?.reps[i] ?? t?.reps.at(-1) ?? 10}
                      rir={t?.rir[i] ?? t?.rir.at(-1) ?? 2}
                      entry={saved}
                      recent={es.filter((x: Row) => x.set_index < i).at(-1)}
                      suggestion={previousSets.get(e.id)}
                      active={(activeSet || firstUnfinished) ===
                        `${e.slotId}:${i}`}
                      activate={() => activateSet(e.slotId, i)}
                      save={(w, r, ri) => saveSet(e, i, w, r, ri)}
                    />{/each}<button
                    class="ghost add-set"
                    on:click={() => {
                      extra = {
                        ...extra,
                        [e.slotId]: (extra[e.slotId] || 0) + 1,
                      };
                      activeSet = `${e.slotId}:${count}`;
                    }}
                  >
                    + Add set
                  </button>
                </section>{/each}
            </div>{/key}{/if}
        <footer class="session-pager two">
          <button
            class="soft"
            disabled={week === 0 && day === 0}
            on:click={() => stepDay(-1)}
          >
            <Icon name="arrow_back" size={18} /> Previous day
          </button>
          <button
            class="soft"
            disabled={week === meso.num_weeks - 1 && day === days.length - 1}
            on:click={() => stepDay(1)}
          >
            Next day <Icon name="arrow_forward" size={18} />
          </button>
        </footer>
      </div>
      <aside class="session-context" aria-label="Session details">
        <section class="card session-panel">
          <h2>Session overview</h2>
          <p class="muted">{days[day]} · Week {week + 1} of {meso.num_weeks}</p>
          <p>{doneCount} of {plannedCount} planned sets logged</p>
          {#if plannedCount}
            <progress
              max={plannedCount}
              value={doneCount}
              aria-label="Planned sets logged"
            ></progress>
          {/if}
        </section>
        <Plate calculator />
        {#if items.length}
          <section class="card session-panel">
            <h2>Exercise history</h2>
            <table>
              <thead>
                <tr>
                  <th scope="col">Exercise</th>
                  {#if week > 0}<th scope="col">Week {week} target</th>{/if}
                  <th scope="col">Last logged</th>
                </tr>
              </thead>
              <tbody>
                {#each items as item (item.slotId)}
                  {@const previous =
                    week > 0
                      ? target(tables, meso.id, week - 1, item.slotId)
                      : null}
                  {@const last = previousSets.get(item.id)}
                  <tr>
                    <th scope="row">{item.name}</th>
                    {#if week > 0}
                      <td>
                        {previous
                          ? `${formatReps(previous.reps)} · ${formatRir(previous.rir)}`
                          : "—"}
                      </td>
                    {/if}
                    <td>
                      {last
                        ? `${last.weight ?? "—"} kg × ${last.reps} · RIR ${last.rir ?? "—"}`
                        : "—"}
                    </td>
                  </tr>
                {/each}
              </tbody>
            </table>
          </section>
        {/if}
      </aside>
    </div>
  </div>
{/if}

<style>
  .session-header {
    background: transparent;
    border: 0;
    border-bottom: 1px solid var(--border);
    border-radius: 0;
    padding: 8px 0 12px;
  }
  .session-header h1 {
    font-size: clamp(21px, 4.8vw, 28px);
    line-height: 1.1;
  }
  .exercise-card {
    background: transparent;
    border: 0;
    border-top: 1px solid var(--border);
    border-radius: 0;
  }
  .exercise-card > header .icon {
    width: 44px;
    height: 44px;
  }
  .add-set {
    min-height: 44px;
  }
  .session-layout {
    display: grid;
    min-width: 0;
  }
  .session-logger {
    min-width: 0;
  }
  .session-context {
    display: none;
    min-width: 0;
  }
  .session-panel {
    padding: 16px;
  }
  .session-panel h2 {
    font-size: 16px;
    margin-bottom: 8px;
  }
  .session-panel p {
    margin: 8px 0;
  }
  .session-panel progress {
    width: 100%;
    accent-color: var(--group-text);
  }
  .session-panel table {
    width: 100%;
    border-collapse: collapse;
    font-size: 13px;
  }
  .session-panel th,
  .session-panel td {
    padding: 8px 0;
    text-align: left;
    border-bottom: 1px solid var(--border);
  }
  .session-panel td {
    padding-left: 12px;
    font-family: JetBrainsMono, monospace;
    font-variant-numeric: tabular-nums;
  }
  @media (min-width: 1024px) {
    .session-layout {
      grid-template-columns: minmax(0, 1.6fr) minmax(250px, 1fr);
      column-gap: 16px;
      padding-inline: 16px;
    }
    .session-logger :global(.exercise-list),
    .session-logger :global(.session-pager) {
      padding-inline: 0;
    }
    .session-context {
      display: grid;
      align-content: start;
      gap: 12px;
    }
  }
</style>
