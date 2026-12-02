<script lang="ts">
  import { getAppContext } from "$lib/app/context";
  import { LOCKED, generateInput } from "$lib/app/jobs";
  import type { Row } from "$lib/domain/training";
  import Button from "$lib/ui/Button.svelte";
  import Field from "$lib/ui/Field.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import JobPanel, { showsJob } from "./JobPanel.svelte";

  const { training, jobs, run, aiAvailable } = getAppContext();
  const job = jobs.state;
  const form = jobs.form;

  const plans = $derived<Row[]>($training.tables?.mesocycles || []);
  const clamp = (n: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, Math.round(Number(n) || lo)));

  function generate() {
    const f = {
      ...$form,
      numWeeks: clamp($form.numWeeks, 1, 16),
      trainingDays: clamp($form.trainingDays, 1, 7),
    };
    form.set(f);
    void run(() => jobs.start("generate", generateInput(f, $training.tables)));
  }
</script>

<main>
  <ScreenHeader back="/new" title="Describe it" />
  {#if showsJob($job)}
    <JobPanel />
  {:else}
    <form class="page" onsubmit={(e) => (e.preventDefault(), generate())}>
      <label class="field">
        <span class="lbl">Description</span>
        <textarea
          bind:value={$form.description}
          rows="5"
          placeholder="A four-day upper/lower split with a focus on strength…"
        ></textarea>
      </label>
      <label class="field">
        <span class="lbl">Base on</span>
        <select bind:value={$form.basis}>
          <option value="">None</option>
          {#each plans as plan (plan.id)}<option value={plan.id}>{plan.name}</option>{/each}
        </select>
      </label>
      <div class="two">
        <label class="field">
          <span class="lbl">Experience</span>
          <select bind:value={$form.experience}>
            <option value="beginner">Beginner</option>
            <option value="intermediate">Intermediate</option>
            <option value="advanced">Advanced</option>
          </select>
        </label>
        <label class="field">
          <span class="lbl">Goal</span>
          <select bind:value={$form.goal}>
            <option value="strength">Strength</option>
            <option value="hypertrophy">Hypertrophy</option>
            <option value="mix">Mixed</option>
          </select>
        </label>
      </div>
      <div class="two">
        <Field label="Days per week" type="number" inputmode="numeric" min={1} max={7} bind:value={$form.trainingDays} />
        <Field label="Weeks" type="number" inputmode="numeric" min={1} max={16} bind:value={$form.numWeeks} />
      </div>
      <label class="field">
        <span class="lbl">Sport / context</span>
        <input bind:value={$form.sport} placeholder="Climbing, running, BJJ, general fitness…" />
      </label>
      {#if !$aiAvailable}<p class="lock" role="status">{LOCKED}</p>{/if}
      <Button type="submit" disabled={!$aiAvailable || !$form.description.trim()}>Generate</Button>
    </form>
  {/if}
</main>

<style>
  .page {
    display: flex;
    flex-direction: column;
    gap: 14px;
    padding: 14px;
  }
  .field {
    display: block;
  }
  .lbl {
    display: block;
    margin-bottom: 4px;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 500;
    font-size: 13px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
  }
  textarea,
  select,
  input {
    display: block;
    width: 100%;
  }
  textarea {
    min-height: 110px;
    padding: 8px;
    font: 400 16px/1.35 var(--sans);
    color: var(--ink);
    background: var(--field);
    border: 1.5px solid var(--ink);
    resize: vertical;
  }
  .two {
    display: grid;
    grid-template-columns: 1fr 1fr;
    gap: 12px;
  }
  .lock {
    margin: 0;
    color: var(--dim);
  }
</style>
