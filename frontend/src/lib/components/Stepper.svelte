<script lang="ts">
  import Icon from "./Icon.svelte";
  export let value: number;
  export let min = 0;
  export let max = 500;
  export let step = 1;
  export let label = "";
  export let variant: "full" | "field" | "controls" = "full";
</script>

<div class="stepper" class:field={variant === "field"} class:controls={variant === "controls"}>
  {#if variant !== "field"}<span class="eyebrow">{label}</span>{/if}
  <div class="stepper-row">
    {#if variant !== "controls"}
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
    {/if}
    {#if variant !== "field"}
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
    {/if}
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
    gap: 4px;
  }
  .stepper input {
    grid-area: 1 / 2;
    min-width: 0;
    padding: 0 4px;
    min-height: 44px;
    font-family: var(--mono);
    font-size: 15px;
    text-align: center;
  }
  .stepper-row button {
    display: grid;
    place-items: center;
    width: 44px;
    height: 44px;
    padding: 0;
    border: 1px solid var(--border-strong);
    border-radius: var(--radius-control);
    background: var(--surface);
  }
  .decrease {
    grid-area: 1 / 1;
  }
  .increase {
    grid-area: 1 / 3;
  }
  .field .stepper-row {
    display: block;
  }
  .field input {
    text-align: left;
  }
  .controls {
    display: inline-flex;
    align-items: center;
    flex: none;
    gap: 6px;
    container-type: normal;
  }
  .controls .stepper-row {
    display: flex;
  }
  .controls .eyebrow {
    letter-spacing: 0;
  }
  @container (max-width: 152px) {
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
