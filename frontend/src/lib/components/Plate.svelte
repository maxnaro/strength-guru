<script lang="ts">
  import Stepper from "./Stepper.svelte";

  export let label = "";
  export let small = false;
  export let calculator = false;

  const available = [25, 20, 15, 10, 5, 2.5, 1.25];
  let weight = 60;
  let bar = 20;

  $: words = label
    .trim()
    .split(/[\s&]+/)
    .filter(Boolean);
  $: text =
    label.length <= 4
      ? label
      : words.length === 1
        ? `${label.slice(0, 3)}-`
        : words
            .map((w) => w[0])
            .join("")
            .slice(0, 4);

  $: load = platesForSide(weight, bar);

  function platesForSide(weight: number, bar: number) {
    let remaining = Math.max(0, ((weight || 0) - bar) / 2);
    const plates = available.flatMap((plate) => {
      const count = Math.floor(remaining / plate);
      remaining -= count * plate;
      return count ? [{ plate, count }] : [];
    });
    return { plates, total: bar + plates.reduce((sum, { plate, count }) => sum + 2 * plate * count, 0) };
  }
</script>

{#if calculator}
  <section class="card plate-calculator" aria-labelledby="plate-calculator-title">
    <h2 id="plate-calculator-title">Plate calculator</h2>
    <div class="plate-fields">
      <Stepper label="TOTAL WEIGHT (KG)" bind:value={weight} max={500} step={2.5} />
      <label>
        <span class="eyebrow">BAR WEIGHT</span>
        <select bind:value={bar}>
          <option value={20}>20 kg</option>
          <option value={15}>15 kg</option>
          <option value={10}>10 kg</option>
        </select>
      </label>
    </div>
    <div class="plate-result" aria-live="polite">
      {#if weight < bar}
        <p class="muted">Enter at least {bar} kg for this bar.</p>
      {:else if load.plates.length}
        <p class="eyebrow">PER SIDE</p>
        <ul>
          {#each load.plates as { plate, count } (plate)}
            <li>{count} × {plate} kg</li>
          {/each}
        </ul>
      {:else}
        <p class="muted">Empty bar</p>
      {/if}
      {#if weight >= bar && load.total !== weight}
        <p class="muted">Loadable weight {load.total} kg</p>
      {/if}
    </div>
  </section>
{:else}
  <div class="plate" class:small aria-hidden="true">{text.toUpperCase()}</div>
{/if}

<style>
  .plate-calculator {
    padding: 16px;
  }
  h2 {
    font-size: 16px;
    margin-bottom: 12px;
  }
  .plate-fields {
    display: grid;
    grid-template-columns: minmax(144px, 1.25fr) minmax(0, 1fr);
    align-items: end;
    gap: 8px;
  }
  select {
    min-height: 44px;
    font-family: JetBrainsMono, monospace;
    font-variant-numeric: tabular-nums;
  }
  .plate-result {
    margin-top: 12px;
  }
  .plate-result ul {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    margin: 6px 0 0;
    padding: 0;
    list-style: none;
  }
  .plate-result li {
    padding: 4px 8px;
    border: 1px solid var(--border);
    border-radius: 6px;
    font-family: JetBrainsMono, monospace;
    font-variant-numeric: tabular-nums;
  }
</style>
