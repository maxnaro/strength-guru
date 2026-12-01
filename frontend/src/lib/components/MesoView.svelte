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
      <button class="today-shortcut" on:click={() => chooseDay(today!.week, today!.day)}>Today's Session <Icon name="arrow_forward" size={16} /></button>
    {/if}
  </div>
  {#if viz === "calendar"}
    <div class="meso-calendar">
      {#each Array(meso.num_weeks) as _, w}
        <section class="agenda-week" class:current-week={today?.week === w} aria-label={`Week ${w + 1}`}>
          <header class="agenda-week-heading">
            <div class="week-title">
              <h2>Week {w + 1}</h2>
              {#if today?.week === w}<span>Current week</span>{/if}
            </div>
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
          {@const dayLabel = label(tables, meso.id, d)}
          <tbody class="timeline-day" data-group={group} style={groupStyle(group)}>
            <tr>
              <td colspan={meso.num_weeks + 1}>
                <div class="day-heading row">
                  <span class="day-plate" class:rest={!exercises.length} aria-hidden="true"></span>
                  <div class="timeline-day-title">
                    <h3>{(dayLabel || day).toUpperCase()}</h3>
                    {#if dayLabel && dayLabel.toLowerCase() !== day.toLowerCase()}<span>{day}</span>{/if}
                  </div>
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
    padding-top: 8px;
  }
  .meso-header > div:first-child { min-width: 0; }
  .meso-name {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    min-height: 44px;
    padding: 0;
    font: inherit;
    font-size: clamp(31px, 5vw, 49px);
    font-weight: 650;
    line-height: 1.04;
    letter-spacing: -0.055em;
    text-align: left;
    overflow-wrap: anywhere;
  }
  .meso-header .muted { margin-top: 6px; font-size: 14px; }
  .meso-actions { gap: 6px; }
  .meso-actions .icon {
    border: 1px solid var(--border);
    background: var(--surface);
  }

  .meso-toolbar {
    justify-content: space-between;
    flex-wrap: wrap;
    margin: 16px 0 14px;
  }
  .meso-view-switch {
    display: flex;
    gap: 2px;
    padding: 3px;
    border: 1px solid var(--border);
    border-radius: var(--radius-control);
    background: var(--surface);
  }
  .meso-view-switch button {
    min-height: 38px;
    padding-inline: 11px;
    border-radius: max(2px, calc(var(--radius-control) - 4px));
    color: var(--dim);
    font-size: 14px;
    font-weight: 600;
  }
  .meso-view-switch .selected {
    color: var(--primary);
    background: color-mix(in srgb, var(--primary) 12%, var(--surface));
  }
  .today-shortcut {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    margin-left: auto;
    padding: 6px 10px;
    min-height: 44px;
    border: 1px solid var(--border);
    border-radius: var(--radius-control);
    color: var(--primary);
    background: var(--surface);
    font-size: 13px;
    font-weight: 650;
    white-space: nowrap;
  }

  .meso-calendar {
    display: grid;
    gap: 16px;
    margin-bottom: 16px;
  }
  .agenda-week {
    min-width: 0;
    padding: 0 8px 8px;
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
  }
  .agenda-week.current-week {
    border-color: color-mix(in srgb, var(--primary) 45%, var(--border));
  }
  .agenda-week-heading {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    min-height: 62px;
    padding: 4px 0 4px 8px;
  }
  .week-title { display: flex; flex-wrap: wrap; align-items: baseline; gap: 3px 9px; }
  .week-title h2 { font-size: 22px; line-height: 1.05; letter-spacing: -0.035em; }
  .week-title span { color: var(--primary); font-size: 11px; font-weight: 650; }
  .week-actions { gap: 3px; }
  .week-action, .mesocycle .icon {
    min-height: 44px;
    color: var(--text);
  }
  .mesocycle .icon {
    min-width: 44px;
    border-radius: var(--radius-control);
  }
  .week-actions .icon { color: var(--dim); }
  .deload-button, .add-week, .settings-row button {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: var(--radius-control);
  }
  .deload-button {
    font-size: 13px;
    padding: 0 10px;
    color: var(--dim);
  }
  .deload-button[aria-pressed="true"] {
    color: var(--warn-text);
    border-color: color-mix(in srgb, var(--warn) 45%, var(--border));
    background: color-mix(in srgb, var(--warn) 12%, var(--surface));
  }
  .agenda-day.calendar-day {
    display: grid;
    grid-template-columns: 38px minmax(0, 1fr) auto;
    align-items: center;
    gap: 8px;
    min-height: 49px;
    width: 100%;
    padding: 4px 9px;
    color: var(--text);
    background: var(--surface2);
    border: 1px solid transparent;
    border-radius: var(--radius-control);
    text-align: left;
  }
  .agenda-day + .agenda-day { margin-top: 3px; }
  .agenda-day.calendar-day.rest {
    min-height: 44px;
    color: var(--dim);
    background: transparent;
  }
  .agenda-day.calendar-day.today {
    border-color: color-mix(in srgb, var(--primary) 42%, var(--border));
    background: color-mix(in srgb, var(--primary) 9%, var(--surface));
  }
  .agenda-day.calendar-day:hover {
    border-color: var(--border-strong);
  }
  .agenda-day-name {
    font: 11px/1.4 var(--mono);
    letter-spacing: 0.025em;
    text-transform: uppercase;
    color: var(--dim);
  }
  .agenda-session {
    display: flex;
    align-items: baseline;
    flex-wrap: wrap;
    gap: 0 8px;
    position: relative;
    padding-inline-start: 13px;
  }
  .agenda-session strong {
    font-size: 15px;
    font-weight: 650;
    overflow-wrap: anywhere;
  }
  .agenda-session small { font-size: 12px; color: var(--dim); }
  .agenda-day.rest strong { font-size: 13px; font-weight: 500; }
  .agenda-day:not(.rest) .agenda-session::before {
    content: "";
    position: absolute;
    inset-inline-start: 0;
    top: 0.57em;
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--group);
  }
  .agenda-status { display: flex; align-items: center; gap: 6px; }
  .agenda-today { font-size: 11px; font-weight: 650; color: var(--primary); }
  .agenda-check {
    display: grid;
    place-items: center;
    width: 24px;
    height: 24px;
    border-radius: 50%;
    color: var(--primary);
    background: color-mix(in srgb, var(--primary) 15%, var(--surface));
  }

  .timeline-scroll {
    --exercise-width: 122px;
    container-type: inline-size;
    overflow-x: auto;
    border: 1px solid var(--border);
    border-radius: var(--radius-panel);
    background: var(--surface);
    scroll-padding-inline-start: var(--exercise-width);
  }
  .timeline-scroll:focus-visible {
    outline: 2px solid var(--primary);
    outline-offset: 3px;
  }
  .timeline-grid {
    table-layout: fixed;
    width: max(100%, calc(var(--exercise-width) + var(--weeks) * 72px));
    border-collapse: separate;
    border-spacing: 0;
  }
  .timeline-grid th, .timeline-grid td { padding: 0; }
  .timeline-grid thead th {
    padding: 4px;
    border-bottom: 1px solid var(--border);
    background: var(--surface);
  }
  .timeline-grid .exercise-column {
    width: var(--exercise-width);
    padding-inline: 12px;
    text-align: start;
  }
  .timeline-exercise-label {
    color: var(--dim);
    font: 11px/1.2 var(--mono);
    letter-spacing: 0.025em;
    text-transform: uppercase;
  }
  .week-full, .edit-day span { display: none; }
  .deload-button[aria-pressed="true"] .week-short { display: none; }
  .week-deload { display: block; }
  .timeline-grid .deload-button {
    width: 100%;
    min-height: 44px;
    padding: 3px;
    font-weight: 600;
  }
  .timeline-grid .day-heading {
    position: sticky;
    inset-inline-start: 0;
    width: 100cqw;
    min-height: 53px;
    padding: 2px 5px 2px 12px;
    border-block: 1px solid var(--border);
    background: var(--surface2);
  }
  .timeline-day-title { min-width: 0; }
  .day-heading h3 {
    font-size: 13px;
    line-height: 1.15;
    overflow-wrap: anywhere;
  }
  .timeline-day-title span { display: block; margin-top: 3px; color: var(--dim); font-size: 11px; }
  .day-actions { gap: 0; margin-inline-start: auto; }
  .day-plate {
    flex-shrink: 0;
    width: 7px;
    height: 19px;
    border-radius: 3px;
    background: var(--group);
  }
  .day-plate.rest { background: var(--rail); }
  .timeline-row th, .timeline-row td {
    vertical-align: middle;
    border-bottom: 1px solid var(--rule);
  }
  .timeline-row th,
  .timeline-grid thead .exercise-column {
    position: sticky;
    inset-inline-start: 0;
    z-index: 1;
    border-inline-end: 1px solid var(--border);
  }
  .timeline-grid .timeline-row th {
    padding-inline: 12px 6px;
    background: var(--surface);
  }
  .timeline-grid .timeline-row td { padding: 4px; }
  .timeline-row .exercise-name {
    width: 100%;
    min-height: 44px;
    padding: 4px 0;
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
    border: 1px solid transparent;
    border-radius: var(--radius-control);
    font-family: var(--mono);
    font-size: 13px;
    line-height: 1.25;
    overflow-wrap: anywhere;
  }
  .timeline-row .timeline-cell:hover {
    background: var(--surface2);
  }
  .timeline-row .timeline-cell:focus-visible {
    outline-offset: -2px;
    background: var(--surface2);
  }
  .timeline-cell b, .timeline-cell small {
    max-width: 100%;
    font: inherit;
    white-space: normal;
  }
  .timeline-cell small { color: var(--dim); font-size: 11px; }
  .rest-hint {
    position: sticky;
    inset-inline-start: 12px;
    width: fit-content;
    padding: 9px 12px;
    color: var(--dim);
    font-size: 13px;
  }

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
    :global(.workspace):has(.is-timeline) { --workspace-width: 1280px; }
    .meso-calendar { grid-template-columns: repeat(3, minmax(0, 1fr)); }
    .agenda-week { padding: 0 10px 10px; }
    .agenda-day.calendar-day { min-height: 44px; }
    .agenda-day.calendar-day.rest { min-height: 36px; }
    .week-action.deload-button { min-height: 36px; }
    .timeline-scroll {
      --exercise-width: 224px;
      max-height: max(400px, calc(100dvh - 245px));
      scrollbar-gutter: stable;
      scroll-padding-block-start: 56px;
    }
    .timeline-grid {
      width: max(100%, calc(var(--exercise-width) + var(--weeks) * 104px));
    }
    .timeline-grid thead th {
      position: sticky;
      top: 0;
      z-index: 2;
      padding: 8px;
    }
    .timeline-grid thead .exercise-column {
      z-index: 3;
      padding-inline: 16px;
    }
    .week-full { display: block; }
    .week-short { display: none; }
    .timeline-grid .day-heading { padding: 6px 12px 6px 16px; }
    .day-heading h3 { font-size: 14px; }
    .day-actions { gap: 7px; }
    .day-actions .icon {
      border: 1px solid var(--border);
      background: var(--surface);
      min-width: 34px;
      min-height: 32px;
    }
    .day-actions .edit-day { gap: 6px; padding-inline: 8px; font-size: 13px; }
    .edit-day span { display: inline; }
    .timeline-grid .deload-button { min-height: 38px; }
    .timeline-grid .timeline-row th { padding-inline: 16px 8px; }
    .timeline-row td + td { border-inline-start: 1px solid var(--rule); }
    .timeline-row .exercise-name { min-height: 40px; font-size: 15px; }
    .timeline-row .timeline-cell { min-height: 40px; }
    .rest-hint { inset-inline-start: 16px; padding: 10px 16px; }
    .is-timeline .settings-row { justify-content: flex-start; }
  }

  .is-timeline .add-week { margin-top: 12px; }
</style>
