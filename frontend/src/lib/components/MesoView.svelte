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

<div class="page mesocycle">
  <header class="meso-header">
    <div>
      <h1>
        <button class="meso-name" on:click={() => open({ kind: "switcher", title: "Mesocycles" })}>
          {meso.name} <Icon name="expand_more" size={18} />
        </button>
      </h1>
      <p class="muted">{meso.num_weeks} weeks{#if Number.isFinite(start.getTime())} · Started {startFormat.format(start)}{/if}</p>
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
    <div class="segmented viz">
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
      <button class="soft push" on:click={() => chooseDay(today!.week, today!.day)}>Today's Session →</button>
    {/if}
  </div>
  {#if viz === "calendar"}
    <div class="meso-calendar">
      <div class="agenda-header" aria-hidden="true">
        <span>Week</span>
        {#each days as day}<span>{day.slice(0, 3)}</span>{/each}
      </div>
      {#each Array(meso.num_weeks) as _, w}
        <section class="agenda-week" class:current={today?.week === w} aria-label={`Week ${w + 1}`}>
          <header class="agenda-week-heading">
            <h2>Week {w + 1}</h2>
            <div class="row week-actions">
              <button
                class="week-action"
                class:warning={deloads.includes(w)}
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
            <button
              class="calendar-day agenda-day"
              class:rest={!exercises.length}
              class:today={current}
              aria-current={current ? "date" : undefined}
              style={groupStyle(group)}
              aria-label={`Week ${w + 1}, ${weekday}, ${title(group)}${started ? ", session started" : ""}`}
              on:click={() => chooseDay(w, d)}
            >
              <span class="agenda-day-name">{weekday.slice(0, 3)}</span>
              <span class="agenda-session">
                <strong>{exercises.length ? label(tables, meso.id, d) || title(group) : "Rest"}</strong>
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
  {:else}<div class="timeline-scroll">
      <div class="timeline-grid" style={`--weeks:${meso.num_weeks}`}>
        <div class="timeline-header">
          <span></span>{#each Array(meso.num_weeks) as _, w}<button
              class:warning={deloads.includes(w)}
              aria-label={`Toggle deload week ${w + 1}`}
              on:click={() =>
                run(() =>
                  command("toggleDeloadWeek", {
                    mesoId: meso.id,
                    weekIdx: w,
                  }),
                )}>{deloads.includes(w) ? "DELOAD" : `W${w + 1}`}</button
            >{/each}
        </div>
        {#each days as d, di}{@const es = program(
            tables,
            meso.id,
            di,
          )}{@const g = primary(es)}
          <section class="timeline-day" style={groupStyle(g)}>
            <div class="day-heading row">
              <span class="group-bar"></span>
              <h3>{(label(tables, meso.id, di) || d).toUpperCase()}</h3>
              <button
                class="icon"
                aria-label={`Swap ${d} with another day`}
                on:click={() =>
                  open({
                    kind: "day-picker",
                    title: `Swap ${d} with…`,
                    day: di,
                    action: "swap",
                  })}><Icon name="swap_horiz" size={18} /></button
              ><button
                class="icon"
                aria-label={`Edit ${d} program`}
                on:click={() => editProgram(di)}
                ><Icon name="edit" size={18} /></button
              ><button
                class="icon"
                aria-label={`${d} actions`}
                on:click={() =>
                  open({ kind: "day-actions", title: d, day: di })}
                ><Icon name="more_vert" size={18} /></button
              >
            </div>
            {#each es as e}<div
                class="timeline-row"
                style={groupStyle(e.group)}
              >
                <button
                  class="exercise-name"
                  on:click={() =>
                    open({
                      kind: "exercise-actions",
                      title: e.name,
                      e,
                      day: di,
                    })}>{e.name}</button
                >{#each Array(meso.num_weeks) as _, w}{@const t = target(
                    tables,
                    meso.id,
                    w,
                    e.slotId,
                  )}<button
                    class="timeline-cell"
                    on:click={() => targetEditor(e, w)}
                    ><b>{formatReps(t?.reps || [])}</b><small
                      >{formatRir(t?.rir || [])}</small
                    ></button
                  >{/each}
              </div>{/each}{#if !es.length}<p class="hint">
                Rest day · use the pencil to add exercises
              </p>{/if}
          </section>{/each}
      </div>
    </div>{/if}
  <button
    class="ghost full"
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
    flex-wrap: wrap;
    gap: 12px;
  }
  .meso-header .meso-name { font: inherit; text-align: left; justify-content: flex-start; overflow-wrap: anywhere; }
  .meso-header p { margin-top: 6px; }
  .meso-toolbar { justify-content: space-between; flex-wrap: wrap; }
  .meso-toolbar .viz { max-width: 260px; flex: 1; }
  .meso-toolbar > button { white-space: nowrap; }
  .meso-calendar { --calendar-columns: 105px repeat(7, minmax(0, 1fr)); }
  .agenda-header, .agenda-week { display: grid; grid-template-columns: var(--calendar-columns); gap: 6px; }
  .agenda-header { padding: 0 0 8px; color: var(--dim); font-size: 13px; }
  .agenda-header span { padding-left: 8px; }
  .agenda-week { margin-bottom: 6px; }
  .agenda-week-heading {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 10px 8px 6px;
  }
  .agenda-week-heading h2 { font-size: 15px; }
  .week-actions { margin-top: 5px; gap: 2px; }
  .week-action { padding: 4px; min-height: 34px; font-size: 11px; }
  .week-action[aria-pressed="true"] { background: var(--chip); }
  .week-action.icon { min-width: 30px; }
  .agenda-week.current .agenda-week-heading { border-color: var(--accent); }
  .agenda-day.calendar-day {
    aspect-ratio: auto;
    position: relative;
    min-height: 86px;
    background: color-mix(in srgb, var(--group) 13%, var(--surface));
    border: 1px solid var(--border);
    border-radius: 10px;
    color: var(--text);
    align-items: flex-start;
    justify-content: flex-start;
    gap: 6px;
    padding: 10px 8px;
    text-align: left;
  }
  .agenda-day.calendar-day.rest { background: var(--surface); color: var(--dim); }
  .agenda-day-name { display: none; }
  .agenda-session { min-width: 0; align-self: center; }
  .agenda-session strong { display: block; font-size: 14px; overflow-wrap: anywhere; }
  .agenda-session small { display: block; font-size: 11px; color: var(--dim); margin-top: 4px; }
  .agenda-status { display: flex; align-items: center; gap: 5px; }
  .agenda-check { display: flex; color: var(--success-text); }
  .agenda-today { font-size: 11px; color: var(--accent-text); }
  .agenda-day:has(.agenda-check, .agenda-today) { padding-top: 26px; }
  .agenda-day .agenda-status { position: absolute; right: 6px; top: 5px; }
  @media (width < 1024px) {
    .meso-toolbar > button { padding-inline: 10px; font-size: 13px; }
    .agenda-header { display: none; }
    .agenda-week {
      grid-template-columns: 1fr;
      gap: 0;
      margin-bottom: 16px;
    }
    .agenda-week-heading {
      display: flex;
      align-items: center;
      justify-content: space-between;
      background: var(--surface2);
      border: 0;
      border-radius: 8px 8px 0 0;
      padding: 0 8px 0 12px;
    }
    .week-actions { margin-top: 0; }
    .week-action { min-height: 44px; padding-inline: 8px; }
    .week-action.icon { min-width: 44px; }
    .agenda-day.calendar-day {
      display: grid;
      grid-template-columns: 32px minmax(0, 1fr) auto;
      align-items: center;
      min-height: 44px;
      padding: 4px 12px;
      gap: 10px;
      background: transparent;
      border: 0;
      border-bottom: 1px solid var(--border);
      border-radius: 0;
    }
    .agenda-day.calendar-day.rest { background: transparent; }
    .agenda-day.calendar-day.today {
      background: var(--surface);
      box-shadow: inset 2px 0 var(--accent);
    }
    .agenda-day-name { display: block; font-size: 12px; color: var(--dim); }
    .agenda-session {
      display: flex;
      align-items: baseline;
      flex-wrap: wrap;
      gap: 4px 8px;
      position: relative;
      padding-left: 12px;
    }
    .agenda-day:not(.rest) .agenda-session::before {
      content: "";
      position: absolute;
      top: 0.45em;
      left: 0;
      width: 6px;
      height: 6px;
      border-radius: 50%;
      background: var(--group);
    }
    .agenda-session small { margin-top: 0; }
    .agenda-day .agenda-status { position: static; }
  }
</style>
