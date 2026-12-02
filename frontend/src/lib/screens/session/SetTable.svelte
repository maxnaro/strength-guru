<script lang="ts">
  import type { Prefill, SetView } from "$lib/domain/session";

  let {
    sets,
    activeIndex,
    draft,
    onchange,
    onedit,
  }: {
    sets: SetView[];
    activeIndex: number | null;
    draft: (set: SetView) => Prefill;
    onchange: (index: number, patch: Partial<Prefill>) => void;
    onedit: (index: number) => void;
  } = $props();

  const shown = (n: number) => (Number.isFinite(n) ? n : "");
  const rirOptions = (current: number) =>
    current > 5 ? [0, 1, 2, 3, 4, 5, current] : [0, 1, 2, 3, 4, 5];
</script>

<table>
  <thead>
    <tr>
      <th scope="col">#</th>
      <th scope="col">Kg</th>
      <th scope="col">Reps</th>
      <th scope="col">RIR</th>
      <th scope="col"><span class="sr-only">Saved</span></th>
    </tr>
  </thead>
  <tbody>
    {#each sets as set (set.index)}
      {@const n = set.index + 1}
      {#if set.index === activeIndex}
        {@const d = draft(set)}
        <tr class="active">
          <th scope="row" aria-label={`Set ${n}`}>{n}</th>
          <td>
            <input
              type="number"
              inputmode="decimal"
              aria-label="Weight (kg)"
              min="0"
              max="500"
              step="2.5"
              value={shown(d.weight)}
              oninput={(e) => onchange(set.index, { weight: e.currentTarget.valueAsNumber })}
            />
          </td>
          <td>
            <input
              type="number"
              inputmode="numeric"
              aria-label="Reps"
              min="1"
              max="50"
              step="1"
              value={shown(d.reps)}
              oninput={(e) => onchange(set.index, { reps: e.currentTarget.valueAsNumber })}
            />
          </td>
          <td>
            <select
              aria-label="RIR"
              value={d.rir}
              onchange={(e) => onchange(set.index, { rir: Number(e.currentTarget.value) })}
            >
              {#each rirOptions(d.rir) as r (r)}<option value={r} selected={r === d.rir}>{r}</option>{/each}
            </select>
          </td>
          <td></td>
        </tr>
      {:else if set.done}
        <tr class="logged">
          <th scope="row" aria-label={`Set ${n}`}>{n}</th>
          <td>{set.entry?.weight ?? "—"}</td>
          <td>{set.entry?.reps ?? "—"}</td>
          <td>{set.entry?.rir ?? "—"}</td>
          <td>
            <button type="button" class="edit" aria-label={`Edit saved set ${n}`} onclick={() => onedit(set.index)}>&#10003;</button>
          </td>
        </tr>
      {:else}
        <tr class="pending">
          <th scope="row" aria-label={`Set ${n}`}>{n}</th>
          <td>{set.prefill.weight}</td>
          <td>{set.targetReps ?? set.prefill.reps}</td>
          <td>{set.targetRir ?? set.prefill.rir}</td>
          <td></td>
        </tr>
      {/if}
    {/each}
  </tbody>
</table>

<style>
  th[scope="col"] {
    padding: 4px 6px;
    font-family: var(--cond);
  }
  th[scope="row"],
  td {
    padding: 2px 6px;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 18px;
    text-align: left;
  }
  th[scope="row"] {
    width: 28px;
    font-size: 18px;
    color: inherit;
    text-transform: none;
  }
  td:nth-child(5) {
    width: 44px;
    padding: 0;
  }
  tr.logged,
  tr.pending {
    color: var(--dim);
    min-height: 44px;
  }
  tr.logged td,
  tr.pending td,
  tr.logged th,
  tr.pending th {
    height: 44px;
  }
  tr.active td input,
  tr.active td select {
    width: 100%;
    min-width: 0;
  }
  .edit {
    width: 44px;
    height: 44px;
    padding: 0;
    background: transparent;
    border: 0;
    color: var(--ink);
    font-size: 20px;
    cursor: pointer;
  }
</style>
