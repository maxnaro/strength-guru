<script lang="ts">
  let {
    options,
    value = $bindable(),
    label,
  }: {
    options: { value: string; label: string }[];
    value: string;
    label: string;
  } = $props();
</script>

<div class="seg" role="radiogroup" aria-label={label}>
  {#each options as o (o.value)}
    <button
      type="button"
      role="radio"
      aria-checked={value === o.value}
      class:on={value === o.value}
      onclick={() => (value = o.value)}>{o.label}</button
    >
  {/each}
</div>

<style>
  .seg {
    display: flex;
    border: 1.5px solid var(--ink);
  }
  button {
    flex: 1;
    min-height: 44px;
    padding: 0 10px;
    background: transparent;
    color: var(--ink);
    border: 0;
    border-left: 1.5px solid var(--ink);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 16px;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    cursor: pointer;
  }
  button:first-child {
    border-left: 0;
  }
  button.on {
    background: var(--ink);
    color: var(--paper);
  }
</style>
