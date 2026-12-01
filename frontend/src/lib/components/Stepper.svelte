<script lang="ts">
  import Icon from "./Icon.svelte";
  export let value: number;
  export let min = 0;
  export let max = 500;
  export let step = 1;
  export let label = "";
</script>

<div class="stepper">
  <span class="eyebrow">{label}</span>
  <div class="stepper-row">
    <input
      aria-label={label}
      type="number"
      inputmode={step % 1 === 0 ? "numeric" : "decimal"}
      {min}
      {max}
      {step}
      bind:value
      on:change={() =>
        (value = Math.min(max, Math.max(min, Number(value) || 0)))}
    />
    <button
      class="decrease"
      type="button"
      aria-label={`Decrease ${label}`}
      disabled={value <= min}
      on:click={() => (value = Math.max(min, +(value - step).toFixed(3)))}
    >
      <Icon name="remove" size={18} />
    </button>
    <button
      class="increase"
      type="button"
      aria-label={`Increase ${label}`}
      disabled={value >= max}
      on:click={() => (value = Math.min(max, +(value + step).toFixed(3)))}
    >
      <Icon name="add" size={18} />
    </button>
  </div>
</div>

<style>
  .stepper {
    display: grid;
    gap: 4px;
    min-width: 0;
    container-type: inline-size;
  }
  .stepper .eyebrow {
    font-size: 13px;
  }
  .stepper-row {
    display: grid;
    grid-template-columns: 44px minmax(0, 1fr) 44px;
    align-items: center;
    border: 1px solid var(--border-strong);
    border-radius: var(--radius-control);
    background: var(--input);
  }
  .stepper input {
    grid-area: 1 / 2;
    min-width: 0;
    padding: 0 2px;
    border: 0;
    border-radius: 0;
    background: transparent;
    min-height: 44px;
    font-family: var(--mono);
    font-size: 16px;
    text-align: center;
  }
  .stepper-row button {
    display: grid;
    place-items: center;
    width: 44px;
    height: 44px;
    padding: 0;
    border: 0;
    border-radius: var(--radius-control);
    color: var(--primary);
    background: transparent;
  }
  .decrease {
    grid-area: 1 / 1;
  }
  .increase {
    grid-area: 1 / 3;
  }
  @container (max-width: 130px) {
    .stepper-row {
      grid-template-columns: 1fr 1fr;
    }
    .stepper input {
      grid-area: 1 / 1 / 2 / -1;
    }
    .decrease {
      grid-area: 2 / 1;
    }
    .increase {
      grid-area: 2 / 2;
      justify-self: end;
    }
  }
</style>
