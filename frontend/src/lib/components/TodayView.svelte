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
  $: selectedSet = activeSet || firstUnfinished;
  $: plannedCount = planned.length;
  $: doneCount = planned.filter((set) => logged.has(set)).length;

  function slotEntries(entries: Row[], slot: string) {
    return entries
      .filter((entry) => entry.slot_id === slot && truth(entry.done))
      .sort((a, b) => a.set_index - b.set_index);
  }

  function revealExercise(details: HTMLDetailsElement, selected: boolean) {
    details.open = selected;
    return {
      update(next: boolean) {
        if (next && !selected) details.open = true;
        selected = next;
      },
    };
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

<header class="session-header" style={groupStyle(group)}>
  <h1>
    {#if effective}<Plate />{/if}
    {effective
      ? split
        ? `${split}${split.endsWith("Session") ? "" : " Session"}`
        : `${title(group)} Session`
      : "Log"}
  </h1>
  {#if effective}
    <p class="session-date">{days[day]} <span aria-hidden="true">/</span> Week {week + 1}</p>
  {/if}
  <div class="session-tools">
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
  </div>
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
    <div class="week-picker" role="group" aria-label="Week" use:revealSelectedWeek={week}>
      {#each Array(meso.num_weeks) as _, w}<button
          class:selected={w === week}
          aria-pressed={w === week}
          on:click={() => chooseDay(w, day, false)}
        >
          WEEK {w + 1}
        </button>{/each}
    </div>
    <div class="day-picker" role="group" aria-label="Day">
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
        {#if !items.length}
          <div class="empty">
            <h2>Recovery day.</h2>
            <p class="muted">Rest up.</p>
          </div>
        {:else}
          <div class="session-progress">
            <span>{doneCount} of {plannedCount} sets logged</span>
            <progress max={plannedCount} value={doneCount} aria-label="Planned sets logged"></progress>
          </div>
          {#key `${meso.id}:${week}:${day}`}
            <div class="exercise-list">
              {#each items as e (e.slotId)}
                {@const t = target(tables, meso.id, week, e.slotId)}
                {@const es = slotEntries(currentEntries, e.slotId)}
                {@const count = Math.max(
                  (t?.reps.length ?? 3) + (extra[e.slotId] || 0),
                  ...es.map((entry) => entry.set_index + 1),
                )}
                <details
                  class="exercise-card"
                  class:current-exercise={Boolean(selectedSet?.startsWith(`${e.slotId}:`))}
                  style={groupStyle(e.group)}
                  use:revealExercise={Boolean(
                    selectedSet?.startsWith(`${e.slotId}:`) || es.length,
                  )}
                >
                  <summary>
                    <span class="exercise-summary">
                      <strong>{e.name}</strong>
                      {#if t}
                        <span class="eyebrow target-description">
                          TARGET · {formatReps(t.reps)} · {formatRir(t.rir)}
                        </span>
                      {/if}
                    </span>
                    {#if es.length >= count}<span class="eyebrow done">DONE</span>{/if}
                    <span class="set-count">
                      <span aria-hidden="true">{es.length}/{count}</span>
                      <span class="sr-only">{es.length} of {count} sets logged</span>
                    </span>
                    <span class="exercise-chevron">
                      <Icon name="chevron_right" size={18} />
                    </span>
                  </summary>
                  <table class="set-table">
                    <caption class="sr-only">Sets for {e.name}</caption>
                    <colgroup>
                      <col class="set-column" />
                      <col class="target-column" />
                      <col class="metric-column" />
                      <col class="metric-column" />
                      <col class="metric-column rir-column" />
                      <col class="logged-column" />
                    </colgroup>
                    <thead>
                      <tr>
                        <th scope="col">Set</th>
                        <th scope="col">Target</th>
                        <th scope="col">kg</th>
                        <th scope="col">Reps</th>
                        <th scope="col">RIR</th>
                        <th scope="col">Logged</th>
                      </tr>
                    </thead>
                    <tbody>
                      {#each Array(count) as _, i}
                        <SetRow
                          index={i}
                          reps={t?.reps[i] ?? t?.reps.at(-1) ?? 10}
                          rir={t?.rir[i] ?? t?.rir.at(-1) ?? 2}
                          entry={es.find((entry) => entry.set_index === i)}
                          recent={es.filter((entry) => entry.set_index < i).at(-1)}
                          suggestion={previousSets.get(e.id)}
                          active={selectedSet === `${e.slotId}:${i}`}
                          activate={() => activateSet(e.slotId, i)}
                          save={(w, r, ri) => saveSet(e, i, w, r, ri)}
                        />
                      {/each}
                    </tbody>
                  </table>
                  <div class="exercise-actions">
                    <button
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
                    <button aria-label={`Exercise guide for ${e.name}`} on:click={() => showGuides(e)}>
                      Exercise guide
                    </button>
                    <button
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
                      Swap exercise
                    </button>
                  </div>
                </details>
              {/each}
            </div>
          {/key}
        {/if}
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
        <section class="session-panel">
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
          <section class="session-panel">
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
    display: grid;
    grid-template-columns: minmax(0, 1fr) auto;
    align-items: center;
    gap: 4px 8px;
    padding-block: 18px 8px;
  }
  .session-header h1 {
    display: flex;
    align-items: center;
    grid-column: 1 / -1;
    gap: 10px;
    overflow-wrap: anywhere;
    font-size: clamp(26px, 8vw, 34px);
    font-weight: 700;
    letter-spacing: -0.04em;
    line-height: 1.12;
  }
  .session-date {
    color: var(--dim);
    font-family: var(--mono);
    font-size: 12px;
  }
  .session-date span {
    color: var(--group);
  }
  .session-tools {
    grid-column: 2;
    display: flex;
    align-items: center;
    gap: 4px;
  }
  .session-tools button {
    border-color: transparent;
    background: transparent;
    padding-inline: 8px;
    white-space: nowrap;
    color: var(--primary);
    font-size: 13px;
  }
  .week-picker {
    display: flex;
    gap: 4px;
    overflow-x: auto;
    scrollbar-width: none;
    padding: 3px;
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 10px;
  }
  .week-picker::-webkit-scrollbar {
    display: none;
  }
  .week-picker button {
    flex: none;
    min-height: 44px;
    padding: 0 15px;
    border: 1px solid transparent;
    border-radius: var(--radius-control);
    color: var(--dim);
    font: 12px var(--mono);
  }
  .week-picker .selected {
    background: var(--surface2);
    border-color: var(--border-strong);
    color: var(--text);
  }
  .day-picker {
    display: grid;
    grid-template-columns: repeat(7, minmax(0, 1fr));
    gap: 4px;
    padding-block: 8px 12px;
  }
  .day-picker button {
    display: grid;
    place-content: center;
    justify-items: center;
    gap: 4px;
    min-height: 44px;
    border-radius: var(--radius-control);
    font-size: 13px;
    font-weight: 600;
    color: var(--dim);
  }
  .day-picker button::after {
    content: "";
    width: 12px;
    height: 3px;
    border-radius: 2px;
    background: var(--group);
  }
  .day-picker .selected {
    background: var(--surface2);
    color: var(--text);
    font-weight: 700;
  }
  .day-picker .selected::after {
    width: 20px;
  }
  .session-progress {
    display: flex;
    align-items: center;
    gap: 12px;
    padding-block: 1px 12px;
    color: var(--dim);
    font: 12px var(--mono);
  }
  .session-progress progress {
    appearance: none;
    flex: 1;
    min-width: 0;
    height: 4px;
    overflow: hidden;
    border: 0;
    border-radius: 2px;
    background: var(--rail);
    color: var(--primary-button);
  }
  .session-progress progress::-webkit-progress-bar {
    background: var(--rail);
  }
  .session-progress progress::-webkit-progress-value {
    background: var(--primary-button);
  }
  .session-progress progress::-moz-progress-bar {
    background: var(--primary-button);
  }
  .exercise-list {
    display: grid;
    gap: 10px;
  }
  .exercise-card {
    border: 1px solid var(--border);
    border-inline-start: 3px solid var(--group);
    border-radius: 10px;
    background: var(--surface);
  }
  summary {
    display: flex;
    align-items: center;
    gap: 8px;
    min-height: 62px;
    padding: 8px 12px;
    cursor: pointer;
    list-style: none;
  }
  summary::-webkit-details-marker {
    display: none;
  }
  .exercise-chevron {
    display: inline-flex;
    flex: none;
    color: var(--dim);
  }
  details[open] .exercise-chevron {
    transform: rotate(90deg);
  }
  .exercise-summary {
    display: grid;
    flex: 1;
    gap: 1px;
    min-width: 0;
    overflow-wrap: anywhere;
  }
  .exercise-summary strong {
    font-size: 17px;
    font-weight: 650;
    line-height: 1.2;
  }
  .current-exercise .exercise-summary strong {
    font-size: 20px;
    font-weight: 700;
  }
  .eyebrow, .set-count {
    font-size: 11px;
  }
  .set-count {
    font-family: var(--mono);
    color: var(--dim);
    background: var(--surface2);
    border-radius: 5px;
    padding: 3px 5px;
  }
  .done {
    color: var(--success-text);
  }
  .set-table {
    width: 100%;
    border-collapse: collapse;
    table-layout: fixed;
  }
  .set-table th {
    font-size: 13px;
    font-weight: 500;
    color: var(--dim);
    text-align: left;
    padding: 4px 0 4px 4px;
  }
  .set-table th:last-child {
    text-align: center;
  }
  .set-column {
    width: 28px;
  }
  .target-column {
    width: 64px;
  }
  .rir-column {
    width: 58px;
  }
  .logged-column {
    width: 62px;
  }
  .exercise-actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 0 8px;
    padding-inline: 10px;
    border-top: 1px solid var(--rule);
  }
  .exercise-actions button {
    min-height: 44px;
    padding: 0 2px;
    color: var(--primary);
    font-size: 13px;
    font-weight: 600;
    text-decoration: underline;
    text-underline-offset: 3px;
  }
  .session-pager {
    padding-block: 16px;
  }
  .session-pager button {
    min-height: 44px;
  }
  .session-layout {
    display: grid;
    min-width: 0;
  }
  .session-logger,
  .session-context {
    min-width: 0;
  }
  .session-context {
    display: none;
  }
  .session-panel {
    padding: 12px 0;
    border-top: 1px solid var(--border);
  }
  .session-panel h2 {
    font-size: 17px;
    margin-bottom: 8px;
  }
  .session-panel p {
    margin: 8px 0;
  }
  .session-panel progress {
    width: 100%;
    accent-color: var(--accent);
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
    border-bottom: 1px solid var(--rule);
  }
  .session-panel td {
    padding-left: 12px;
    font-family: var(--mono);
  }
  .session-header,
  .log-page {
    margin-inline: var(--workspace-gutter);
  }
  @media (max-width: 639px) {
    .set-table thead {
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip-path: inset(50%);
      white-space: nowrap;
    }
    .set-column {
      width: 57px;
    }
    .target-column {
      width: auto;
    }
    .metric-column {
      width: 0;
    }
  }
  @media (min-width: 640px) {
    .session-header {
      padding-block: 18px 12px;
    }
    .session-header h1 {
      grid-column: 1;
    }
    .session-tools {
      grid-row: 1 / span 2;
    }
    .set-column {
      width: 48px;
    }
    .target-column {
      width: 92px;
    }
    .rir-column,
    .logged-column {
      width: 90px;
    }
  }
  @media (min-width: 1024px) {
    .session-layout {
      grid-template-columns: minmax(0, 1.6fr) minmax(250px, 1fr);
      column-gap: 16px;
    }
    .session-context {
      display: grid;
      align-content: start;
    }
    .session-progress {
      display: none;
    }
    .exercise-actions {
      justify-content: flex-start;
      gap: 16px;
    }
  }
</style>
