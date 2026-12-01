<script lang="ts">
  import { tick } from "svelte";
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
  let editorActivation: "keyboard" | "pointer" | undefined;
  $: if (active && !initialized) {
    weight = entry?.weight ?? recent?.weight ?? suggestion?.weight ?? 0;
    count = entry?.reps ?? recent?.reps ?? suggestion?.reps ?? reps;
    reserve = entry?.rir ?? recent?.rir ?? suggestion?.rir ?? rir;
    initialized = true;
  } else if (!active && initialized) {
    initialized = false;
    validationError = "";
  }
  function selectSet(event: MouseEvent) {
    editorActivation = event.detail === 0 ? "keyboard" : "pointer";
    activate();
  }

  function keepEditorVisible(row: HTMLElement) {
    const workspace = row.closest(".workspace");
    const editor = row.getBoundingClientRect();
    const header = workspace?.querySelector(".workspace-bar")?.getBoundingClientRect();
    const tabs = row.closest(".app-shell")?.querySelector(".training-tabs")?.getBoundingClientRect();
    const bottom = tabs?.height ? tabs.top : window.innerHeight;
    if (editor.top < (header?.bottom ?? 0) || editor.bottom > bottom) {
      row.scrollIntoView({ block: "center" });
    }
  }

  function revealSelectedEditor(row: HTMLTableRowElement) {
    if (!editorActivation) return;
    const keyboard = editorActivation === "keyboard";
    editorActivation = undefined;
    void tick().then(() => {
      if (!row.isConnected) return;
      if (keyboard) row.querySelector("input")?.focus({ preventScroll: true });
      keepEditorVisible(row);
    });
  }

  async function log(event: MouseEvent) {
    const button = event.currentTarget as HTMLButtonElement;
    const exerciseList = button.closest(".exercise-list");
    const setRow = button.closest("tr")?.previousElementSibling;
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
    await tick();
    if (button.isConnected || !exerciseList?.isConnected) return;
    const nextEditor = exerciseList.querySelector<HTMLElement>(".set-actions");
    if (nextEditor) keepEditorVisible(nextEditor);
    if (event.detail === 0 && document.activeElement === document.body) {
      const next = nextEditor?.querySelector("input") ?? setRow?.querySelector<HTMLElement>(".set-button");
      next?.focus({ preventScroll: Boolean(nextEditor) });
    }
  }
</script>

<tr class:active-set={active} class:saved-set={Boolean(entry)}>
  <th scope="row" aria-label={`Set ${index + 1}`}>
    <span class="compact" aria-hidden="true">Set </span>{index + 1}
  </th>
  <td class="target">
    <span class="desktop-value target-value">{reps} reps <span>RIR {rir}</span></span>
    <span class="compact compact-metrics" aria-hidden="true">
      {#if active}
        <span>Target <strong>{reps} reps · RIR {rir}</strong></span>
      {:else if entry}
        {#if entry.weight != null}
          <span>{entry.weight} kg × {entry.reps ?? "—"} reps</span>
        {:else}
          <span>{entry.reps ?? "—"} reps</span>
        {/if}
        <span class:warning={entry.rir != null && entry.rir < rir}>RIR {entry.rir ?? "—"}</span>
      {:else}
        <span>{reps} reps · RIR {rir}</span>
      {/if}
    </span>
  </td>
  {#if active}
    <td colspan="3" class="current-set metric"><span class="desktop-value">{entry ? "Editing logged set" : "Current set"}</span></td>
    <td class="logged">
      {#if entry}
        <span class="check" role="img" aria-label="Logged"><Icon name="check" size={18} /></span>
      {/if}
    </td>
  {:else if entry}
    <td class="metric"><span class="desktop-value">{entry.weight ?? "—"}</span></td>
    <td class="metric"><span class="desktop-value">{entry.reps ?? "—"}</span></td>
    <td class="metric" class:warning={entry.rir != null && entry.rir < rir}>
      <span class="desktop-value">{entry.rir ?? "—"}</span>
    </td>
    <td class="logged">
      <div class="logged-actions">
        <span class="check" role="img" aria-label="Logged"><Icon name="check" size={18} /></span>
        <button class="set-button" on:click={selectSet} aria-label={`Edit saved set ${index + 1}`}>
          <Icon name="edit_outlined" size={16} />
        </button>
      </div>
    </td>
  {:else}
    <td class="metric placeholder"><span class="desktop-value">{recent?.weight ?? suggestion?.weight ?? "—"}</span></td>
    <td class="metric placeholder"><span class="desktop-value">{reps}</span></td>
    <td class="metric placeholder"><span class="desktop-value">{rir}</span></td>
    <td class="logged">
      <button class="set-button" on:click={selectSet} aria-label={`Set ${index + 1}`}>
        <span class="unlogged" aria-hidden="true"></span>
      </button>
    </td>
  {/if}
</tr>

{#if active}
  <tr class="set-actions" use:revealSelectedEditor>
    <td colspan="6">
      {#if validationError}<p class="warning" role="alert">{validationError}</p>{/if}
      <div class="set-steppers">
        <Stepper bind:value={weight} min={0} max={500} step={2.5} label="WEIGHT (KG)" />
        <Stepper bind:value={count} min={1} max={50} label="REPS" />
      </div>
      {#if suggestion}
        <p class="muted">
          Last: {suggestion.weight ?? "—"}kg × {suggestion.reps ?? "—"} · RIR {suggestion.rir ?? "—"}
        </p>
      {/if}
      <div class="actions">
        <label class="rir-field">
          <span class="eyebrow">RIR</span>
          <select bind:value={reserve} aria-label="ADJUST RIR">
            {#each [0, 1, 2, 3, 4, 5] as r}
              <option value={r} aria-label={r === rir ? `${r} PLAN` : String(r)}>{r}</option>
            {/each}
            {#if reserve > 5}
              <option value={reserve}>{reserve}</option>
            {/if}
          </select>
        </label>
        <button class="solid" disabled={busy} on:click={log}>
          {busy ? "Saving…" : "Log set"}
          {#if !busy}<Icon name="check" size={18} />{/if}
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
    background: var(--surface2);
  }
  .active-set th {
    color: var(--text);
    font-weight: 600;
  }
  .active-set th,
  .active-set td {
    padding-block: 9px;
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
  .target-value > span {
    display: block;
  }
  .current-set {
    color: var(--text);
    font-family: inherit;
    font-weight: 700;
  }
  .compact {
    display: none;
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
    color: var(--success-text);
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
    min-width: 56px;
    padding: 0 6px;
    font-size: 16px;
  }
  .set-actions td {
    padding: 0 10px 12px;
    font-family: inherit;
  }
  .set-actions p {
    margin-block: 4px;
    font-size: 13px;
  }
  .set-steppers {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 10px;
    margin-block: 4px 12px;
  }
  .actions {
    display: flex;
    align-items: center;
    gap: 8px;
  }
  .rir-field {
    display: flex;
    align-items: center;
    gap: 4px;
  }
  .rir-field .eyebrow {
    font-size: 13px;
  }
  .actions button {
    flex: 1;
    min-height: 44px;
    white-space: nowrap;
  }
  @media (max-width: 639px) {
    th {
      padding-inline: 10px 0;
      font-family: inherit;
      font-size: 13px;
      font-weight: 600;
    }
    .metric {
      padding: 0;
    }
    .desktop-value {
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip-path: inset(50%);
      white-space: nowrap;
    }
    .compact {
      display: inline;
    }
    .compact-metrics {
      display: flex;
      flex-wrap: wrap;
      gap: 2px 12px;
      font-size: 12px;
      white-space: normal;
    }
    .compact-metrics strong,
    .saved-set .compact-metrics {
      color: var(--text);
    }
  }
  @media (min-width: 640px) {
    td,
    th {
      padding-inline: 6px;
    }
    .target-value > span {
      display: inline-block;
    }
    .actions button {
      flex: none;
      margin-left: auto;
    }
  }
</style>
