<script lang="ts">
  import "../app.css";
  import { onMount } from "svelte";
  import { applyTheme, getTheme } from "$lib/app/theme";
  import Gate from "$lib/screens/Gate.svelte";
  import Frame from "$lib/screens/Frame.svelte";

  let { children } = $props();

  onMount(() => applyTheme(getTheme()));
</script>

<Gate>
  {#snippet ready(app)}
    <Frame {...app}>{@render children()}</Frame>
  {/snippet}
</Gate>
