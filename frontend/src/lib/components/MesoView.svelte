<script lang="ts">
  import Icon from "./Icon.svelte";
  import { days, dateValue, label, plan, primary, program, session, target, title, formatReps, formatRir, groupStyle, type Row, type Tables } from "$lib/domain/training";

  export let meso: Row;
  export let tables: Tables;
  export let today: { week: number; day: number } | null;
  export let deloads: number[];
  export let busy: boolean;
  export let viz: string;
  export let volume: () => void;
  export let open: (sheet: Row) => void;
  export let chooseDay: (week: number, day: number) => void;
  export let run: (action: () => Promise<any>) => Promise<void>;
  export let command: (type: string, payload: Row) => Promise<any>;
  export let confirm: (title: string, message: string, action: () => Promise<any>) => void;
  export let editProgram: (day: number) => void;
  export let targetEditor: (exercise: Row, week: number) => void;
  export let clearSelection: () => void;

  $: start = dateValue(meso.start_date);

  const startFormat = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short", year: "numeric" });
</script>

<div class="page mesocycle" class:is-timeline={viz === "timeline"}>
  <header class="meso-header">
    <div>
      <h1>
        <button class="meso-name" on:click={() => open({ kind: "switcher", title: "Mesocycles" })}>
          {meso.name} <Icon name="expand_more" size={18} />
        </button>
      </h1>
      <p class="muted">{meso.num_weeks} weeks{Number.isFinite(start.getTime()) ? ` · Started ${startFormat.format(start)}` : ""}</p>
    </div>
    <div class="row meso-actions">
      <button class="icon" aria-label="Check program volume" on:click={volume}>
        <Icon name="fact_check_outlined" size={18} />
      </button>
      <button class="icon" aria-label="About, backup and restore" on:click={() => open({ kind: "about", title: "About StrengthGuru" })}>
        <Icon name="info_outlined" size={18} />
      </button>
    </div>
  </header>
  <div class="row meso-toolbar">
    <div class="meso-view-switch" role="group" aria-label="View">
      <button
        class:selected={viz === "calendar"}
        aria-pressed={viz === "calendar"}
        on:click={() => (viz = "calendar")}
      >Calendar</button>
      <button
        class:selected={viz === "timeline"}
        aria-pressed={viz === "timeline"}
        on:click={() => (viz = "timeline")}
      >Timeline</button>
    </div>
    {#if today}
      <button class="today-shortcut" on:click={() => chooseDay(today!.week, today!.day)}>Today's Session →</button>
    {/if}
  </div>
  {#if viz === "calendar"}
    <div class="meso-calendar">
      {#each Array(meso.num_weeks) as _, w}
        <section class="agenda-week" aria-label={`Week ${w + 1}`}>
          <header class="agenda-week-heading">
            <h2>Week {w + 1}</h2>
            <div class="row week-actions">
              <button
                class="week-action deload-button"
                aria-label={`Toggle deload week ${w + 1}`}
                aria-pressed={deloads.includes(w)}
                title="Toggle deload"
                on:click={() => run(() => command("toggleDeloadWeek", { mesoId: meso.id, weekIdx: w }))}
              >Deload</button>
              <button
                class="icon week-action"
                disabled={meso.num_weeks <= 1}
                aria-label={`Delete week ${w + 1}`}
                on:click={() => confirm(
                  "Delete week?",
                  `Remove week ${w + 1} and its logs? Later weeks shift back.`,
                  () => command("deleteWeek", { mesoId: meso.id, weekIdx: w }),
                )}
              ><Icon name="delete_outlined" size={16} /></button>
            </div>
          </header>
          {#each days as weekday, d}
            {@const exercises = plan(tables, meso.id, w, d)}
            {@const group = primary(exercises)}
            {@const started = session(tables, meso.id, w, d)}
            {@const current = today?.week === w && today?.day === d}
            {@const name = exercises.length ? label(tables, meso.id, d) || title(group) : "Rest"}
            <button
              class="calendar-day agenda-day"
              class:rest={!exercises.length}
              class:today={current}
              aria-current={current ? "date" : undefined}
              data-group={group}
              style={groupStyle(group)}
              aria-label={`Week ${w + 1}, ${weekday}, ${name}${started ? ", session started" : ""}`}
              on:click={() => chooseDay(w, d)}
            >
              <span class="agenda-day-name">{weekday.slice(0, 3)}</span>
              <span class="agenda-session">
                <strong>{name}</strong>
                {#if exercises.length}<small>{exercises.length} {exercises.length === 1 ? "exercise" : "exercises"}</small>{/if}
              </span>
              <span class="agenda-status">
                {#if current}<span class="agenda-today">Today</span>{/if}
                {#if started}<span class="agenda-check" title="Session started"><Icon name="check" size={16} /></span>{/if}
              </span>
            </button>
          {/each}
        </section>
      {/each}
    </div>
  {:else}
    <!-- svelte-ignore a11y_no_noninteractive_tabindex (Allow keyboard scrolling of the timeline.) -->
    <div class="timeline-scroll" role="region" aria-label="Program timeline" tabindex="0">
      <table class="timeline-grid" style={`--weeks:${meso.num_weeks}`} aria-label="Weekly exercise targets">
        <thead>
          <tr>
            <th scope="col" class="exercise-column" aria-label="Exercise"><span class="timeline-exercise-label" aria-hidden="true">Exercise</span></th>
            {#each Array(meso.num_weeks) as _, w}
              <th scope="col">
                <button
                  class="deload-button"
                  aria-pressed={deloads.includes(w)}
                  aria-label={`Toggle deload week ${w + 1}`}
                  on:click={() => run(() => command("toggleDeloadWeek", { mesoId: meso.id, weekIdx: w }))}
                >
                  <span class="week-short">W{w + 1}</span>
                  <span class="week-full">Week {w + 1}</span>
                  {#if deloads.includes(w)}<span class="week-deload">Deload</span>{/if}
                </button>
              </th>
            {/each}
          </tr>
        </thead>
        {#each days as day, d}
          {@const exercises = program(tables, meso.id, d)}
          {@const group = primary(exercises)}
          <tbody class="timeline-day" data-group={group} style={groupStyle(group)}>
            <tr>
              <td colspan={meso.num_weeks + 1}>
                <div class="day-heading row">
                  <span class="day-plate" class:rest={!exercises.length} aria-hidden="true"></span>
                  <h3>{(label(tables, meso.id, d) || day).toUpperCase()}</h3>
                  <div class="row day-actions">
                    <button
                      class="icon"
                      aria-label={`Swap ${day} with another day`}
                      on:click={() => open({ kind: "day-picker", title: `Swap ${day} with…`, day: d, action: "swap" })}
                    ><Icon name="swap_horiz" size={18} /></button>
                    <button
                      class="icon edit-day"
                      aria-label={`Edit ${day} program`}
                      on:click={() => editProgram(d)}
                    ><Icon name="edit" size={18} /><span>Edit day</span></button>
                    <button
                      class="icon"
                      aria-label={`${day} actions`}
                      on:click={() => open({ kind: "day-actions", title: day, day: d })}
                    ><Icon name="more_vert" size={18} /></button>
                  </div>
                </div>
              </td>
            </tr>
            {#each exercises as exercise}
              <tr class="timeline-row">
                <th scope="row">
                  <button
                    class="exercise-name"
                    on:click={() => open({ kind: "exercise-actions", title: exercise.name, e: exercise, day: d })}
                  >{exercise.name}</button>
                </th>
                {#each Array(meso.num_weeks) as _, w}
                  {@const planned = target(tables, meso.id, w, exercise.slotId)}
                  {@const reps = formatReps(planned?.reps || [])}
                  {@const rir = formatRir(planned?.rir || [])}
                  <td>
                    <button
                      class="timeline-cell"
                      aria-label={`Week ${w + 1} target for ${exercise.name}: ${reps}, ${rir}`}
                      on:click={() => targetEditor(exercise, w)}
                    ><b>{reps}</b><small>{rir}</small></button>
                  </td>
                {/each}
              </tr>
            {:else}
              <tr><td colspan={meso.num_weeks + 1}><p class="rest-hint">Rest day</p></td></tr>
            {/each}
          </tbody>
        {/each}
      </table>
    </div>
  {/if}
  <button
    class="add-week full"
    disabled={busy}
    on:click={() =>
      run(() =>
        command("setMesoNumWeeks", {
          id: meso.id,
          numWeeks: meso.num_weeks + 1,
        }),
      )}>+ Add week</button
  >
  <div class="settings-row">
    <button
      on:click={() =>
        confirm(
          "Re-seed?",
          "Wipes training data and recreates the starter mesocycle.",
          async () => {
            await command("forceReseed", {});
            clearSelection();
          },
        )}><Icon name="refresh" size={18} /> Re-seed</button
    ><button
      on:click={() => open({ kind: "week", title: "Set Current Week" })}
      ><Icon name="calendar_today" size={18} /> Set week</button
    ><button
      class="warning"
      on:click={() =>
        confirm(
          "Wipe all data?",
          "Permanently deletes all training data. This cannot be undone.",
          async () => {
            await command("wipeAllData", {});
            clearSelection();
          },
        )}><Icon name="delete_outlined" size={18} /> Wipe data</button
    >
  </div>
</div>

<style>
  .meso-header {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;
    gap: 12px;
  }
  .meso-header > div:first-child { min-width: 0; }
  .meso-name {
    display: inline-flex;
    align-items: center;
    gap: 4px;
    min-height: 44px;
    padding: 0;
    font: inherit;
    text-align: left;
    overflow-wrap: anywhere;
  }
  .meso-header p { font-size: 15px; }
  .meso-actions, .week-actions { gap: 2px; }

  .meso-toolbar {
    justify-content: space-between;
    flex-wrap: wrap;
    margin: 8px 0 12px;
  }
  .meso-view-switch {
    display: flex;
    flex: 1;
    max-width: 260px;
  }
  .meso-view-switch button {
    flex: 1;
    min-height: 44px;
    padding-inline: 10px;
    border: 1px solid var(--border-strong);
    background: var(--surface);
    font-size: 15px;
  }
  .meso-view-switch button:first-child { border-radius: var(--radius-control) 0 0 var(--radius-control); }
  .meso-view-switch button:last-child {
    border-radius: 0 var(--radius-control) var(--radius-control) 0;
    margin-left: -1px;
  }
  .meso-view-switch .selected {
    color: var(--text);
    font-weight: 600;
    background: var(--chip);
  }
  .today-shortcut {
    margin-left: auto;
    padding: 6px 10px;
    min-height: 44px;
    border-radius: var(--radius-control);
    background: var(--chip);
    font-size: 13px;
    white-space: nowrap;
  }

  .meso-calendar {
    display: grid;
    gap: 14px 24px;
    margin-bottom: 14px;
  }
  .agenda-week { min-width: 0; }
  .agenda-week-heading {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    padding-inline-start: 12px;
    background: var(--surface2);
    border-radius: var(--radius-control) var(--radius-control) 0 0;
  }
  .agenda-week-heading h2 { font-size: 15px; }
  .week-action, .mesocycle .icon {
    min-height: 44px;
    color: var(--text);
  }
  .mesocycle .icon {
    min-width: 44px;
    border-radius: var(--radius-control);
  }
  .deload-button, .add-week, .settings-row button {
    background: var(--surface);
    border: 1px solid var(--border-strong);
    border-radius: var(--radius-control);
  }
  .deload-button {
    font-size: 13px;
    padding: 0 10px;
  }
  .deload-button[aria-pressed="true"] {
    color: var(--danger-text);
    border-color: var(--accent);
    background: var(--logged);
  }
  .agenda-day.calendar-day {
    display: grid;
    grid-template-columns: 32px minmax(0, 1fr) auto;
    align-items: center;
    gap: 10px;
    min-height: 44px;
    max-height: none;
    width: 100%;
    padding: 4px 12px;
    color: var(--text);
    background: var(--bg);
    border: 0;
    border-inline-start: 2px solid transparent;
    border-bottom: 1px solid var(--border);
    border-radius: 0;
    aspect-ratio: auto;
    text-align: left;
  }
  .agenda-day.calendar-day.today {
    background: var(--surface2);
    border-inline-start-color: var(--accent);
    box-shadow: none;
  }
  .agenda-day.calendar-day.rest { color: var(--dim); }
  .agenda-day-name, .agenda-session small {
    font-size: 13px;
    color: var(--dim);
  }
  .agenda-session {
    display: flex;
    align-items: baseline;
    flex-wrap: wrap;
    gap: 0 8px;
    position: relative;
    padding-inline-start: 16px;
  }
  .agenda-session strong {
    font-size: 15px;
    font-weight: 600;
    overflow-wrap: anywhere;
  }
  .agenda-day:not(.rest) .agenda-session::before {
    content: "";
    position: absolute;
    inset-inline-start: 0;
    top: 0.45em;
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--group);
  }
  .agenda-status { display: flex; align-items: center; gap: 6px; }
  .agenda-today { font-size: 13px; color: var(--danger-text); }
  .agenda-check { display: flex; color: var(--accent); }

  .timeline-scroll {
    --exercise-width: 130px;
    overflow-x: auto;
    margin-inline: calc(-1 * var(--workspace-gutter));
    padding: 0 var(--workspace-gutter) 10px;
  }
  .timeline-scroll:focus-visible {
    outline: 2px solid var(--primary);
    outline-offset: 3px;
  }
  .timeline-grid {
    table-layout: fixed;
    width: max(100%, calc(var(--exercise-width) + var(--weeks) * 72px));
    border-collapse: separate;
    border-spacing: 4px 2px;
  }
  .timeline-grid th, .timeline-grid td { padding: 0; }
  .exercise-column { width: var(--exercise-width); }
  .timeline-exercise-label, .week-full, .edit-day span { display: none; }
  .deload-button[aria-pressed="true"] .week-short { display: none; }
  .week-deload { text-transform: uppercase; }
  .timeline-grid .deload-button {
    width: 100%;
    min-height: 44px;
    padding: 2px;
  }
  .timeline-grid .day-heading {
    min-height: 44px;
    margin-top: 14px;
    border-bottom: 1px solid var(--border);
    max-width: calc(100vw - 2 * var(--workspace-gutter));
  }
  .day-heading h3 {
    min-width: 0;
    font-size: 13px;
    overflow-wrap: anywhere;
  }
  .day-actions { gap: 0; }
  .day-plate {
    display: grid;
    flex-shrink: 0;
    place-items: center;
    width: 20px;
    height: 20px;
    border-radius: 50%;
    background: var(--group);
  }
  .day-plate::after {
    content: "";
    width: 5px;
    height: 5px;
    border-radius: 50%;
    background: var(--bg);
  }
  .day-plate.rest { background: var(--rail); }
  .day-plate.rest::after { display: none; }
  .timeline-row th,
  .timeline-row td {
    vertical-align: middle;
    border-bottom: 1px solid var(--rule);
  }
  .timeline-row .exercise-name {
    width: 100%;
    min-height: 44px;
    padding: 5px 6px 5px 0;
    font-size: 13px;
    font-weight: 600;
    overflow-wrap: anywhere;
    text-align: left;
  }
  .timeline-row .timeline-cell {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    width: 100%;
    min-height: 44px;
    padding: 3px;
    border: 1px solid var(--border);
    border-radius: var(--radius-control);
    background: var(--surface);
    font-family: var(--mono);
    font-size: 13px;
    line-height: 1.25;
    overflow-wrap: anywhere;
  }
  .timeline-cell b, .timeline-cell small {
    max-width: 100%;
    font: inherit;
    white-space: normal;
  }
  .rest-hint { margin-top: 6px; font-size: 13px; color: var(--dim); }

  .add-week {
    min-height: 44px;
    border-style: dashed;
    color: var(--dim);
  }
  .settings-row {
    display: flex;
    justify-content: center;
    flex-wrap: wrap;
    gap: 8px;
    margin-top: 8px;
  }
  .settings-row button {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding-inline: 10px;
    min-height: 44px;
    color: var(--text);
    font-size: 15px;
  }
  .settings-row .warning {
    border-color: var(--accent);
    color: var(--danger-text);
  }

  @media (min-width: 700px) {
    .meso-calendar { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  }
  @media (min-width: 1024px) {
    .meso-calendar { grid-template-columns: repeat(3, minmax(0, 1fr)); }
    .agenda-day.calendar-day { min-height: 36px; }
    .week-action.deload-button { min-height: 36px; }
    .is-timeline .meso-view-switch .selected {
      z-index: 1;
      border-color: var(--primary);
      color: var(--primary);
      background: color-mix(in srgb, var(--primary) 10%, var(--surface));
    }
    .is-timeline .today-shortcut {
      border: 1px solid var(--border-strong);
      color: var(--primary);
      background: var(--surface);
      font-size: 15px;
    }
    .timeline-scroll {
      --exercise-width: 224px;
      container-type: inline-size;
      max-height: max(400px, calc(100dvh - 245px));
      margin-inline: 0;
      padding: 0;
      border: 1px solid var(--border);
      border-radius: var(--radius-panel);
      scrollbar-gutter: stable;
      scroll-padding-block-start: 56px;
      scroll-padding-inline-start: var(--exercise-width);
    }
    .timeline-grid {
      border-spacing: 0;
      width: max(100%, calc(var(--exercise-width) + var(--weeks) * 104px));
    }
    .timeline-grid thead th {
      position: sticky;
      top: 0;
      z-index: 2;
      padding: 8px;
      background: var(--surface);
      border-bottom: 1px solid var(--border);
    }
    .timeline-grid thead .exercise-column {
      inset-inline-start: 0;
      z-index: 3;
      padding-inline: 16px;
      text-align: start;
    }
    .timeline-exercise-label, .week-full { display: block; }
    .week-short { display: none; }
    .week-deload { text-transform: none; }
    .timeline-grid .day-heading {
      position: sticky;
      inset-inline-start: 0;
      width: 100cqw;
      max-width: none;
      margin: 0;
      padding: 6px 12px 6px 16px;
      background: var(--surface2);
    }
    .day-heading h3 { font-size: 14px; }
    .day-actions { margin-inline-start: auto; gap: 8px; }
    .day-actions .icon {
      border: 1px solid var(--border-strong);
      background: var(--surface);
      min-width: 32px;
      min-height: 30px;
    }
    .day-actions .edit-day { gap: 6px; padding-inline: 8px; font-size: 13px; }
    .edit-day span { display: inline; }
    .timeline-grid .deload-button {
      min-height: 38px;
      border-color: var(--border);
      font-weight: 600;
    }
    .timeline-grid .deload-button[aria-pressed="true"] { border-color: var(--accent); }
    .timeline-grid .timeline-row th {
      position: sticky;
      inset-inline-start: 0;
      z-index: 1;
      padding-inline: 16px 8px;
      background: var(--bg);
      border-inline-end: 1px solid var(--border);
    }
    .timeline-grid .timeline-row td { padding: 4px; }
    .timeline-row .exercise-name { min-height: 40px; font-size: 15px; }
    .timeline-row .timeline-cell { min-height: 40px; }
    .timeline-row .timeline-cell:hover, .timeline-row .timeline-cell:focus-visible {
      border-color: var(--primary);
      background: var(--surface2);
    }
    .rest-hint {
      position: sticky;
      inset-inline-start: 16px;
      width: fit-content;
      margin: 0;
      padding: 10px 16px;
    }
    .is-timeline .add-week { margin-top: 12px; }
    .is-timeline .settings-row { justify-content: flex-start; }
    .is-timeline .add-week { border-style: solid; }
  }
</style>
