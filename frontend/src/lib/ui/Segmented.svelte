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

  function onkeydown(e: KeyboardEvent, i: number) {
    const n = options.length;
    let j: number;
    if (e.key === "ArrowRight" || e.key === "ArrowDown") j = (i + 1) % n;
    else if (e.key === "ArrowLeft" || e.key === "ArrowUp") j = (i - 1 + n) % n;
    else if (e.key === "Home") j = 0;
    else if (e.key === "End") j = n - 1;
    else return;
    e.preventDefault();
    value = options[j].value;
    (e.currentTarget as HTMLElement).parentElement
      ?.querySelectorAll<HTMLElement>('[role="radio"]')
      [j]?.focus();
  }
</script>

<div class="seg" role="radiogroup" aria-label={label}>
  {#each options as o, i (o.value)}
    <button
      type="button"
      role="radio"
      aria-checked={value === o.value}
      tabindex={value === o.value ? 0 : -1}
      onkeydown={(e) => onkeydown(e, i)}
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
