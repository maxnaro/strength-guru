<script lang="ts">
  import Icon from "./Icon.svelte";
  import { dateValue, days, label, todayKey, truth, type Row, type Tables } from "$lib/domain/training";

  export let tables: Tables;
  export let mesos: Row[];
  export let chooseSession: (mesoId: string, week: number, day: number) => void;

  $: active = mesos.find((meso) => truth(meso.is_active));
  $: today = todayKey(active ?? null);
  $: history = loggedSessions(tables, mesos);

  function loggedSessions(data: Tables, programs: Row[]) {
    const mesoById = new Map(programs.map((meso) => [meso.id, meso]));
    const completed = new Map<string, Row[]>();
    for (const entry of data.set_entries || []) {
      if (!truth(entry.done)) continue;
      const rows = completed.get(entry.session_id) ?? [];
      rows.push(entry);
      completed.set(entry.session_id, rows);
    }
    return (data.session_logs || []).flatMap((session) => {
      const meso = mesoById.get(session.mesocycle_id);
      const sets = completed.get(session.id);
      if (!meso || !sets?.length) return [];
      const dates = sets.flatMap(({ logged_at }) => {
        const timestamp = dateValue(logged_at ?? undefined).getTime();
        return Number.isFinite(timestamp) ? [timestamp] : [];
      });
      const timestamp = dates.length ? Math.max(...dates) : dateValue(session.started_at ?? undefined).getTime();
      const date = Number.isFinite(timestamp) ? new Date(timestamp) : null;
      return [{
        session,
        meso,
        date,
        name: label(data, meso.id, session.day_idx) || days[session.day_idx],
        exercises: new Set(sets.map((entry) => entry.slot_id ?? entry.exercise_id)).size,
        sets: sets.length,
      }];
    }).sort((a, b) => (b.date?.getTime() ?? 0) - (a.date?.getTime() ?? 0));
  }

  const dateFormat = new Intl.DateTimeFormat(undefined, { day: "numeric", month: "short", year: "numeric" });
</script>

<div class="page history">
  <header class="history-heading">
    <h1>Workout log</h1>
    {#if today && active}
      <button class="solid" on:click={() => chooseSession(active!.id, today!.week, today!.day)}>
        Today's session <Icon name="arrow_forward" size={18} />
      </button>
    {/if}
  </header>
  {#if history.length}
    <div class="table-wrap">
      <table>
        <caption class="sr-only">Logged sessions</caption>
        <thead>
          <tr><th scope="col">Date</th><th scope="col">Session</th><th scope="col">Mesocycle</th><th scope="col">Exercises</th><th scope="col">Sets</th></tr>
        </thead>
        <tbody>
          {#each history as { session, meso, date, name, exercises, sets } (session.id)}
            <tr>
              <td>{date ? dateFormat.format(date) : "—"}</td>
              <th scope="row">
                <button class="session-link" on:click={() => chooseSession(meso.id, session.week_idx, session.day_idx)}>
                  <span>
                    {name}<small>Week {session.week_idx + 1} · {days[session.day_idx]}</small>
                    <small class="mobile-program">{meso.name}</small>
                  </span>
                  <Icon name="arrow_forward" size={16} />
                </button>
              </th>
              <td>{meso.name}</td>
              <td>{exercises}</td>
              <td>{sets}</td>
            </tr>
          {/each}
        </tbody>
      </table>
    </div>
  {:else}
    <section class="empty">
      <h2>No workouts logged yet</h2>
      <p class="muted">Your sessions appear here after you log a set.</p>
      <a class="soft" href="/meso">Open mesocycle</a>
    </section>
  {/if}
</div>

<style>
  .history { width: 100%; }
  .history-heading {
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 12px;
    margin-bottom: 12px;
  }
  .table-wrap { overflow-x: auto; border-block: 1px solid var(--border); }
  table { width: 100%; border-collapse: collapse; text-align: left; }
  td, th { padding: 10px 12px; border-bottom: 1px solid var(--rule, var(--border)); }
  tbody tr:last-child > * { border-bottom: 0; }
  thead th { color: var(--dim); font-size: 13px; font-weight: 500; border-color: var(--border); }
  td { color: var(--dim); }
  td:first-child { white-space: nowrap; }
  th:nth-last-child(-n+2), td:nth-last-child(-n+2) { text-align: right; }
  td:nth-last-child(-n+2) { font-family: var(--mono); }
  .session-link { display: flex; align-items: center; justify-content: space-between; width: 100%; min-height: 44px; font-weight: 600; text-align: left; padding: 0; gap: 8px; }
  .session-link small { display: block; margin-top: 3px; font-weight: 500; color: var(--dim); white-space: nowrap; }
  .session-link .mobile-program { display: none; white-space: normal; }
  .history .empty { min-height: 0; border-block: 1px solid var(--border); }
  .history .empty h2 { font-size: 20px; }
  @media (max-width: 620px) {
    .history-heading { flex-direction: column; align-items: stretch; }
    td, th { padding: 10px 8px; }
    td:nth-child(3), th:nth-child(3), td:nth-child(4), th:nth-child(4) { display: none; }
    .session-link { font-size: 15px; }
    .session-link .mobile-program { display: block; }
    td { font-size: 13px; }
  }
</style>
