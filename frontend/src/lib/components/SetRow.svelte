<script lang="ts">
  import Icon from "./Icon.svelte";
  import Stepper from "./Stepper.svelte";
  import type { Row } from "$lib/domain/training";
  export let index: number;
  export let reps: number;
  export let rir: number;
  export let entry: Row | undefined;
  export let recent: Row | undefined;
  export let suggestion: Row | undefined;
  export let active = false;
  export let activate: () => void;
  export let save: (w: number | null, r: number, ri: number) => Promise<void>;
  let weight: number;
  let count: number;
  let reserve: number;
  let initialized = false;
  let busy = false;
  let validationError = "";
  $: if (active && !initialized) {
    weight = entry?.weight ?? recent?.weight ?? suggestion?.weight ?? 0;
    count = entry?.reps ?? recent?.reps ?? suggestion?.reps ?? reps;
    reserve = entry?.rir ?? recent?.rir ?? suggestion?.rir ?? rir;
    initialized = true;
  }
  function selectSet() {
    initialized = false;
    activate();
  }

  async function log() {
    validationError = "";
    if (!Number.isFinite(weight) || weight < 0 || weight > 500) {
      validationError = "Enter a weight between 0 and 500 kg.";
      return;
    }
    if (!Number.isInteger(count) || count < 1 || count > 50) {
      validationError = "Enter a whole number of reps between 1 and 50.";
      return;
    }
    busy = true;
    try {
      await save(weight, count, reserve);
    } finally {
      busy = false;
    }
  }
</script>

<tr class:active-set={active} class:saved-set={Boolean(entry)}>
  <th scope="row" aria-label={`Set ${index + 1}`}>{index + 1}</th>
  <td class="target">
    <span>{reps} reps</span>
    <span>RIR {rir}</span>
  </td>
  {#if active}
    <td>
      <Stepper variant="field" bind:value={weight} min={0} max={500} step={2.5} label="WEIGHT (KG)" />
    </td>
    <td>
      <Stepper variant="field" bind:value={count} min={1} max={50} label="REPS" />
    </td>
    <td>
      <select bind:value={reserve} aria-label="ADJUST RIR">
        {#each [0, 1, 2, 3, 4, 5] as r}
          <option value={r} aria-label={r === rir ? `${r} PLAN` : String(r)}>{r}</option>
        {/each}
        {#if reserve > 5}
          <option value={reserve}>{reserve}</option>
        {/if}
      </select>
    </td>
    <td class="logged">
      {#if entry}
        <span class="check" role="img" aria-label="Logged"><Icon name="check" size={18} /></span>
      {/if}
    </td>
  {:else if entry}
    <td>{entry.weight ?? "—"}</td>
    <td>{entry.reps ?? "—"}</td>
    <td class:warning={entry.rir != null && entry.rir < rir}>{entry.rir ?? "—"}</td>
    <td class="logged">
      <div class="logged-actions">
        <span class="check" role="img" aria-label="Logged"><Icon name="check" size={18} /></span>
        <button class="set-button" on:click={selectSet} aria-label={`Edit saved set ${index + 1}`}>
          <Icon name="edit_outlined" size={16} />
        </button>
      </div>
    </td>
  {:else}
    <td class="placeholder">{recent?.weight ?? suggestion?.weight ?? "—"}</td>
    <td class="placeholder">{reps}</td>
    <td class="placeholder">{rir}</td>
    <td class="logged">
      <button class="set-button" on:click={selectSet} aria-label={`Set ${index + 1}`}>
        <span class="unlogged" aria-hidden="true"></span>
      </button>
    </td>
  {/if}
</tr>

{#if active}
  <tr class="set-actions">
    <td colspan="6">
      {#if validationError}<p class="warning" role="alert">{validationError}</p>{/if}
      <div class="set-steppers">
        <Stepper variant="controls" bind:value={weight} min={0} max={500} step={2.5} label="WEIGHT (KG)" />
        <Stepper variant="controls" bind:value={count} min={1} max={50} label="REPS" />
      </div>
      <div class="actions">
        {#if suggestion}
          <p class="muted">
            Last: {suggestion.weight ?? "—"}kg × {suggestion.reps ?? "—"} · RIR {suggestion.rir ?? "—"}
          </p>
        {/if}
        <button class="solid" disabled={busy} on:click={log}>
          {busy ? "Saving…" : "Log set"} <span>RIR {reserve}</span>
        </button>
      </div>
    </td>
  </tr>
{/if}

<style>
  tr:not(.set-actions) {
    border-top: 1px solid var(--rule);
  }
  .saved-set {
    background: var(--logged);
  }
  .active-set,
  .set-actions {
    border-inline-start: 2px solid var(--group);
  }
  th,
  td {
    padding: 4px;
    text-align: left;
    font-family: var(--mono);
    font-weight: 400;
  }
  th,
  .placeholder,
  .target {
    color: var(--dim);
  }
  .target {
    font-size: 13px;
    line-height: 1.3;
    white-space: nowrap;
  }
  .target span {
    display: block;
  }
  .logged {
    padding: 0;
    text-align: center;
    white-space: nowrap;
  }
  .logged-actions,
  .check,
  .set-button {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    vertical-align: middle;
  }
  .check {
    color: var(--accent);
  }
  .unlogged {
    width: 16px;
    height: 16px;
    border: 1px solid var(--border-strong);
    border-radius: 50%;
  }
  .set-button {
    width: 44px;
    height: 44px;
    padding: 0;
    color: var(--dim);
  }
  select {
    min-height: 44px;
    padding: 0 3px;
    font-size: 15px;
  }
  .set-actions td {
    padding: 0 8px 8px;
    font-family: inherit;
  }
  .set-actions p {
    margin-block: 4px;
    font-size: 13px;
  }
  .set-steppers {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 4px 12px;
    margin-block: 4px 8px;
  }
  .actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 4px 12px;
  }
  .actions button {
    width: 100%;
  }
  .actions button span {
    font-family: var(--mono);
    font-size: 13px;
  }
  @media (min-width: 640px) {
    td,
    th {
      padding-inline: 6px;
    }
    .target span {
      display: inline-block;
    }
    select {
      padding-inline: 6px;
    }
    .actions button {
      width: auto;
      margin-left: auto;
    }
  }
</style>
