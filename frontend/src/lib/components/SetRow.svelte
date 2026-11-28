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
  let picking = false;
  let initialized = false;
  let busy = false;
  let validationError = "";
  $: if (active && !initialized) {
    weight = entry?.weight ?? recent?.weight ?? suggestion?.weight ?? 0;
    count = entry?.reps ?? recent?.reps ?? suggestion?.reps ?? reps;
    reserve = entry?.rir ?? recent?.rir ?? suggestion?.rir ?? rir;
    initialized = true;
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

{#if active}
  <div class="active-set">
    {#if validationError}<p class="warning" role="alert">{validationError}</p>{/if}
    <div class="row">
      <strong class="set-label">Set {index + 1}</strong>
      <span class="set-target push">Target {reps} reps · RIR {rir}</span>
    </div>
    {#if suggestion}<p class="hint">
        Last: {suggestion.weight ?? "—"} kg × {suggestion.reps ?? "—"} · RIR {suggestion.rir ??
          "—"}
      </p>{/if}
    <div class="two">
      <Stepper
        bind:value={weight}
        min={0}
        max={500}
        step={2.5}
        label="Weight (kg)"
      /><Stepper bind:value={count} min={1} max={50} label="Reps" />
    </div>
    {#if picking}<p class="set-target">Adjust RIR</p>
      <div class="rir-picker">
        {#each [0, 1, 2, 3, 4, 5] as r}<button
            class:selected={r === reserve}
            aria-pressed={r === reserve}
            on:click={() => {
              reserve = r;
              picking = false;
            }}
            >{r}{#if r === rir}<small>Plan</small>{/if}</button
          >{/each}
      </div>
    {:else}<div class="row">
        <button
          class="soft"
          aria-label={`Adjust RIR, currently ${reserve}`}
          on:click={() => (picking = true)}
          >RIR {reserve}</button
        ><button class="solid accent grow" disabled={busy} on:click={log}
          >{busy ? "Saving…" : "Log set"}</button
        >
      </div>{/if}
  </div>
{:else if entry}
  <button
    class="saved-set row full"
    on:click={() => {
      initialized = false;
      activate();
    }}
    aria-label={`Edit saved set ${index + 1}. ${entry.weight ?? "—"} kg, ${entry.reps ?? "—"} reps, RIR ${entry.rir ?? "—"}`}
    ><span class="set-label">Set {index + 1}</span>
    <span class="set-values">{entry.weight ?? "—"} kg × {entry.reps ?? "—"} ·
      <span class:warning={entry.rir != null && entry.rir < rir}>RIR {entry.rir ?? "—"}</span>
    </span>
    <span class="push muted"><Icon name="edit_outlined" size={14} /></span></button
  >
{:else}<button
    class="inactive-set row full"
    on:click={() => {
      initialized = false;
      activate();
    }}
    ><span class="set-label">Set {index + 1}</span>
    <span class="set-target push">{reps} reps · RIR {rir}</span></button
  >{/if}
