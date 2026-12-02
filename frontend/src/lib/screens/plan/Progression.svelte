<script lang="ts">
  import type { ProgressionSet } from "$lib/domain/plan-adapters";
  import type { WeekTarget } from "$lib/domain/plan-model";
  import Button from "$lib/ui/Button.svelte";

  let { week1, onapply }: { week1?: WeekTarget; onapply: (sets: ProgressionSet[]) => void } = $props();

  // One arc per set, seeded from week 1 (start and end both at that set's target), as before.
  const seed = (): ProgressionSet[] =>
    (week1?.reps.length ? week1.reps : [8]).map((r, i) => ({
      startReps: r,
      endReps: r,
      startRir: week1?.rir[i] ?? 3,
      endRir: week1?.rir[i] ?? 3,
    }));
  let sets = $state(seed());

  const fields: { key: keyof ProgressionSet; label: string; max: number; min: number }[] = [
    { key: "startReps", label: "start reps", min: 1, max: 99 },
    { key: "endReps", label: "end reps", min: 1, max: 99 },
    { key: "startRir", label: "start RIR", min: 0, max: 5 },
    { key: "endRir", label: "end RIR", min: 0, max: 5 },
  ];
  const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, Math.round(Number(v) || 0)));

  function add() {
    const last = sets.at(-1) ?? { startReps: 8, endReps: 8, startRir: 3, endRir: 3 };
    sets = [...sets, { ...last }];
  }
  function apply() {
    onapply(
      sets.map((s) =>
        Object.fromEntries(fields.map((f) => [f.key, clamp(s[f.key], f.min, f.max)])) as ProgressionSet,
      ),
    );
  }
</script>

<fieldset>
  <legend>Progression arc</legend>
  <div class="grid">
    <span aria-hidden="true"></span>
    {#each fields as f (f.key)}<span class="lbl" aria-hidden="true">{f.label}</span>{/each}
    <span aria-hidden="true"></span>
    {#each sets as s, i (i)}
      <span class="set">S{i + 1}</span>
      {#each fields as f (f.key)}
        <input
          type="number"
          inputmode="numeric"
          min={f.min}
          max={f.max}
          aria-label="Set {i + 1} {f.label}"
          bind:value={s[f.key]}
        />
      {/each}
      <button
        type="button"
        class="remove"
        aria-label="Remove set {i + 1}"
        disabled={sets.length <= 1}
        onclick={() => (sets = sets.filter((_, j) => j !== i))}>&times;</button
      >
    {/each}
  </div>
  <div class="actions">
    <Button variant="secondary" disabled={sets.length >= 10} onclick={add}>+ Set</Button>
    <Button variant="secondary" onclick={apply}>Apply progression</Button>
  </div>
</fieldset>

<style>
  fieldset {
    margin: 14px 0 0;
    padding: 10px 0 0;
    border: 0;
    border-top: 1px solid var(--rule);
  }
  legend,
  .lbl {
    padding: 0;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
  }
  .grid {
    display: grid;
    grid-template-columns: 2em repeat(4, minmax(0, 1fr)) 44px;
    align-items: center;
    gap: 6px;
    margin: 6px 0 12px;
  }
  .lbl {
    font-size: 12px;
    line-height: 1.1;
  }
  .set {
    font-family: var(--cond);
    font-weight: 600;
    font-size: 16px;
  }
  input {
    width: 100%;
    min-width: 0;
    text-align: center;
  }
  .remove {
    min-width: 44px;
    min-height: 44px;
    background: transparent;
    color: var(--ink);
    border: 0;
    font-size: 24px;
    cursor: pointer;
  }
  .remove:disabled {
    opacity: 0.4;
    cursor: default;
  }
  .actions {
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
  }
</style>
