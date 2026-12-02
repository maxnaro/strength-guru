<script lang="ts">
  import type { Snippet } from "svelte";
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
  {#if back}<a class="back" href={back} aria-label="Back">&larr;</a>{/if}
  <div class="text">
    <h1>{title}</h1>
    {#if sub}<div class="sub">{sub}</div>{/if}
  </div>
  {#if right}<div class="right">{@render right()}</div>{/if}
</header>

<style>
  header {
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 10px 16px;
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
    flex: none;
  }
</style>
