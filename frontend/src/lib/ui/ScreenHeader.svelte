<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import type { Snippet } from "svelte";
  import SyncIndicator from "$lib/screens/session/SyncIndicator.svelte";
  let {
    back,
    title,
    sub,
    right,
  }: {
    back?: string;
    title: string;
    sub?: string;
    right?: Snippet;
  } = $props();
</script>

<header>
  {#if back}<a class="back" href={appPath(back)} aria-label="Back">&larr;</a>{/if}
  <div class="text">
    <h1>{title}</h1>
    {#if sub}<div class="sub">{sub}</div>{/if}
  </div>
  <div class="right">
    {#if right}{@render right()}{/if}
    <SyncIndicator />
  </div>
</header>

<style>
  header {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 10px 14px;
    border-bottom: 1.5px solid var(--ink);
  }
  .back {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    min-width: 44px;
    min-height: 44px;
    margin-left: -12px;
    color: var(--ink);
    font-size: 24px;
    text-decoration: none;
  }
  .text {
    flex: 1;
    min-width: 0;
  }
  .sub {
    color: var(--dim);
    font-size: 13px;
  }
  .right {
    display: flex;
    align-items: center;
    flex: none;
  }
</style>
