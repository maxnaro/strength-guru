<script lang="ts">
  import { getAppContext } from "$lib/app/context";
  import { LOCKED, decodeCsv } from "$lib/app/jobs";
  import Button from "$lib/ui/Button.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import JobPanel, { showsJob } from "./JobPanel.svelte";

  const { jobs, run, aiAvailable } = getAppContext();
  const job = jobs.state;
  let file: HTMLInputElement | undefined = $state();

  async function choose() {
    const f = file?.files?.[0];
    if (file) file.value = "";
    if (!f) return;
    const csv = decodeCsv(await f.arrayBuffer());
    await run(() => jobs.start("csv", { csv }));
  }
</script>

<main>
  <ScreenHeader back="/new" title="Import" />
  {#if showsJob($job)}
    <JobPanel />
  {:else}
    <div class="page">
      <p>
        Choose a CSV from a spreadsheet or another training app. AI reads it into a plan you can
        review before starting it.
      </p>
      <input
        bind:this={file}
        class="sr-only"
        type="file"
        accept=".csv,text/csv"
        tabindex="-1"
        aria-hidden="true"
        onchange={choose}
      />
      {#if !$aiAvailable}<p class="lock" role="status">{LOCKED}</p>{/if}
      <Button disabled={!$aiAvailable} onclick={() => file?.click()}>Choose CSV file</Button>
    </div>
  {/if}
</main>

<style>
  .page {
    display: flex;
    flex-direction: column;
    gap: 14px;
    padding: 14px;
  }
  p {
    margin: 0;
  }
  .lock {
    color: var(--dim);
  }
</style>
