<script lang="ts">
  import type { Snippet } from "svelte";
  let { children }: { children: Snippet } = $props();
</script>

<div class="warn" role="status">{@render children()}</div>

<style>
  .warn {
    padding: 10px 16px;
    background: var(--tint);
    border-left: 4px solid var(--signal);
    color: var(--ink);
    font-weight: 500;
  }
</style>
