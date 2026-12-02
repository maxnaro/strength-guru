<script lang="ts">
  /** Sets-per-week sparkline: 9 px bars, 2 px gap, 22 px tall. Pale indices (deloads) use --rule. */
  let { values, pale = [] }: { values: number[]; pale?: number[] } = $props();

  const BAR = 9;
  const GAP = 2;
  const H = 22;
  const top = $derived(Math.max(1, ...values));
  const width = $derived(Math.max(0, values.length * (BAR + GAP) - GAP));
  // A zero still gets a 1 px stub so empty weeks stay visible.
  const height = (v: number) => Math.max(1, Math.round((v / top) * H));
</script>

<svg {width} height={H} viewBox="0 0 {width} {H}" aria-hidden="true" focusable="false">
  {#each values as v, i (i)}
    <rect x={i * (BAR + GAP)} y={H - height(v)} width={BAR} height={height(v)} class:pale={pale.includes(i)} />
  {/each}
</svg>

<style>
  svg {
    display: block;
    flex: none;
  }
  rect {
    fill: var(--ink);
  }
  rect.pale {
    fill: var(--rule);
  }
</style>
