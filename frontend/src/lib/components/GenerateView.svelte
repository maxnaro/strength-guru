<script lang="ts">
  import type { Snippet } from "svelte";
  import Icon from "./Icon.svelte";
  import Stepper from "./Stepper.svelte";
  import { title, type Row } from "$lib/domain/training";

  export let mesos: Row[];
  export let aiAvailable: boolean | null;
  export let jobBusy: boolean;
  export let generate: () => void;
  export let aiLockNotice: Snippet<[string]>;
  export let description: string;
  export let basis: string;
  export let basisMode: string;
  export let experience: string;
  export let goal: string;
  export let trainingDays: number;
  export let numWeeks: number;
  export let sport: string;
</script>

<div class="page generator">
  <header class="page-heading">
    <a class="icon soft" href="/meso" aria-label="Back to mesocycle"
      ><Icon name="arrow_back" size={18} /></a
    >
    <h1>Generate Program</h1>
  </header>
  <div class="editor">
    <section class="form" aria-labelledby="description-heading">
      <h2 id="description-heading">Describe your program</h2>
      <p class="muted">Include your split, goals, experience, and exercise preferences.</p>
      <label>
        Program description
        <textarea
          bind:value={description}
          rows="5"
          placeholder="A four-day upper/lower split, with a focus on strength…"
        ></textarea>
      </label>
      <label>
        Base on prior mesocycle (optional)
        <select bind:value={basis}>
          <option value="">None</option>
          {#each mesos as meso}
            <option value={meso.id}>{meso.name}</option>
          {/each}
        </select>
      </label>
      {#if basis}
        <div class="segmented" role="group" aria-label="Prior mesocycle mode">
          <button
            class:selected={basisMode === "inspiration"}
            aria-pressed={basisMode === "inspiration"}
            on:click={() => (basisMode = "inspiration")}
          >Inspiration</button>
          <button
            class:selected={basisMode === "progress"}
            aria-pressed={basisMode === "progress"}
            on:click={() => (basisMode = "progress")}
          >Progress prior block</button>
        </div>
        <p class="hint">
          {basisMode === "progress"
            ? "Keeps your prior split and block length, progressing the program."
            : "Use the prior program as a starting point."}
        </p>
      {/if}
    </section>
    <section class="form" aria-labelledby="parameters-heading">
      <h2 id="parameters-heading">Training parameters</h2>
      <div class="two">
        <label>
          Experience
          <select bind:value={experience}>
            {#each ["beginner", "intermediate", "advanced"] as level}
              <option value={level}>{title(level)}</option>
            {/each}
          </select>
        </label>
        <label>
          Goal
          <select bind:value={goal}>
            <option value="strength">Strength</option>
            <option value="hypertrophy">Hypertrophy</option>
            <option value="mix">Mixed</option>
          </select>
        </label>
      </div>
      <fieldset disabled={!!basis && basisMode === "progress"}>
        <div class="two">
          <Stepper bind:value={trainingDays} min={1} max={7} label="TRAINING DAYS / WEEK" />
          <Stepper bind:value={numWeeks} min={1} max={16} label="WEEKS" />
        </div>
      </fieldset>
      <label>
        Sport / Context (optional)
        <input bind:value={sport} placeholder="climbing, running, BJJ, general fitness…" />
      </label>
      {@render aiLockNotice("generate-ai-status")}
      <button
        class="solid"
        disabled={!aiAvailable || !description.trim() || jobBusy}
        aria-describedby={aiAvailable ? undefined : "generate-ai-status"}
        on:click={generate}
      >Generate Program →</button>
    </section>
  </div>
</div>

<style>
  .editor {
    display: grid;
    grid-template-columns: minmax(0, 1.15fr) minmax(0, 1fr);
    gap: 56px;
    align-items: start;
  }
  .form { padding: 16px 0; gap: 14px; border-top: 1px solid var(--border); }
  .form > p.muted { margin-top: -10px; }
  .form > button { align-self: start; }
  .page-heading > .icon { flex: none; padding: 0; }
  textarea { min-height: 124px; resize: vertical; }
  @media (width < 768px) {
    .editor { grid-template-columns: 1fr; gap: 10px; }
    .form { padding: 12px 0; gap: 12px; }
    .form > button { width: 100%; }
    textarea { min-height: 90px; height: 90px; }
  }
</style>
