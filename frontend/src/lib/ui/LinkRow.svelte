<script lang="ts">
  let {
    href,
    onclick,
    label,
    detail,
    chevron = true,
  }: {
    href?: string;
    onclick?: (e: MouseEvent) => void;
    label: string;
    detail?: string;
    chevron?: boolean;
  } = $props();
</script>

{#snippet inner()}
  <span class="label">{label}</span>
  {#if detail}<span class="detail">{detail}</span>{/if}
  {#if chevron}<span class="chev" aria-hidden="true">&rsaquo;</span>{/if}
{/snippet}

{#if href}
  <a class="row" {href} {onclick}>{@render inner()}</a>
{:else}
  <button class="row" type="button" {onclick}>{@render inner()}</button>
{/if}

<style>
  .row {
    display: flex;
    align-items: center;
    gap: 10px;
    width: 100%;
    min-height: 48px;
    padding: 0 16px;
    background: transparent;
    color: var(--ink);
    border: 0;
    border-bottom: 1px solid var(--rule);
    font: inherit;
    text-align: left;
    text-decoration: none;
    cursor: pointer;
  }
  .label {
    flex: 1;
    min-width: 0;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 18px;
    text-transform: uppercase;
  }
  .detail {
    color: var(--dim);
  }
  .chev {
    color: var(--dim);
    font-size: 22px;
  }
</style>
