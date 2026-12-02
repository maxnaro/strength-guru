<script lang="ts">
  import { goto } from "$app/navigation";
  import { getAppContext } from "$lib/app/context";
  import { DraftEditor } from "$lib/domain/plan-adapters";
  import type { Row } from "$lib/domain/training";
  import PlanEditor from "$lib/screens/plan/PlanEditor.svelte";
  import Button from "$lib/ui/Button.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";

  const { jobs, run } = getAppContext();
  const jobState = jobs.state;

  const review = $derived($jobState.review);
  // The draft editor edits the review in place; saving it keeps the job state current.
  const editor = $derived(review ? new DraftEditor(review, (r) => jobs.saveReview(r)) : null);
  const warnings = $derived<Row[]>(review?.advisories ?? []);

  async function start() {
    if (await run(() => jobs.importReview())) await goto("/");
  }
  function discard() {
    jobs.discard();
    void goto("/new");
  }
  function fix(selected: Row[]) {
    if (review) void run(() => jobs.fix(review, selected));
  }
</script>

{#if editor}
  {#key review}
    <PlanEditor {editor} mode="review" {warnings} onstart={start} ondiscard={discard} onfix={fix} />
  {/key}
{:else}
  <main>
    <ScreenHeader back="/new" title="Review plan" />
    <p class="empty">There is no plan to review. Describe or import one to start.</p>
    <div class="new"><Button onclick={() => goto("/new")}>New plan</Button></div>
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
