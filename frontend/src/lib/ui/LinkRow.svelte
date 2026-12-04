<script lang="ts">
  import { appPath } from "$lib/app/paths";
  let {
    href,
    onclick,
    label,
    detail,
    chevron = true,
    disabled = false,
    describedby,
  }: {
    href?: string;
    onclick?: (e: MouseEvent) => void;
    label: string;
    detail?: string;
    chevron?: boolean;
    /** Renders a disabled button (links cannot be disabled). */
    disabled?: boolean;
    describedby?: string;
  } = $props();
</script>

{#snippet inner()}
  <span class="label">{label}</span>
  {#if detail}<span class="detail">{detail}</span>{/if}
  {#if chevron}<span class="chev" aria-hidden="true">&rsaquo;</span>{/if}
{/snippet}

{#if href && !disabled}
  <a class="row" href={appPath(href)} {onclick} aria-describedby={describedby}>{@render inner()}</a>
{:else}
  <button class="row" type="button" {disabled} {onclick} aria-describedby={describedby}>{@render inner()}</button>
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
  .row:disabled {
    opacity: 0.4;
    cursor: default;
  }
  .detail {
    color: var(--dim);
  }
  .chev {
    color: var(--dim);
    font-size: 22px;
  }
</style>
