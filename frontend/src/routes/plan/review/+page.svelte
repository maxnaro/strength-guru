<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { goto } from "$app/navigation";
  import { getAppContext } from "$lib/app/context";
  import { DraftEditor } from "$lib/domain/plan-adapters";
  import type { Row } from "$lib/domain/training";
  import JobPanel, { showsJob } from "$lib/screens/new/JobPanel.svelte";
  import PlanEditor from "$lib/screens/plan/PlanEditor.svelte";
  import Button from "$lib/ui/Button.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";

  const { jobs, run, aiAvailable } = getAppContext();
  const jobState = jobs.state;

  const review = $derived($jobState.review);
  // The draft editor edits the review in place; saving it keeps the job state current.
  const editor = $derived(review ? new DraftEditor(review, (r) => void jobs.saveReview(r)) : null);
  const warnings = $derived<Row[]>(review?.advisories ?? []);
  const notice = $derived(
    $jobState.stale
      ? "This plan was made before the server data was restored. Check its exercises and targets before starting it."
      : undefined,
  );

  // importReview opens the session once the plan is saved.
  const start = () => void run(() => jobs.importReview());
  async function discard() {
    await run(() => jobs.discard());
    await goto(appPath("/new"));
  }
  const fix = (selected: Row[]) => void run(() => jobs.fix(selected));
</script>

{#if showsJob($jobState)}
  <main>
    <ScreenHeader back="/new" title="Review plan" />
    <JobPanel />
  </main>
{:else if editor}
  {#key review}
    <PlanEditor
      {editor}
      mode="review"
      {warnings}
      {notice}
      fixLocked={!$aiAvailable}
      onstart={start}
      ondiscard={discard}
      onfix={fix}
    />
  {/key}
{:else}
  <main>
    <ScreenHeader back="/new" title="Review plan" />
    <p class="empty">There is no plan to review. Describe or import one to start.</p>
    <div class="new"><Button onclick={() => goto(appPath("/new"))}>New plan</Button></div>
  </main>
{/if}

<style>
  .empty {
    padding: 0 14px;
    color: var(--dim);
  }
  .new {
    padding: 0 14px;
  }
</style>
