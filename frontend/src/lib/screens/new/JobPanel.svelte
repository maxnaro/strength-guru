<script lang="ts" module>
  import type { JobState } from "$lib/app/jobs";
  /** True while a job is being sent, running or failed: the job screens show its state instead of their form. */
  export const showsJob = (s: JobState) => ["sending", "running", "failed"].includes(s.status);
</script>

<script lang="ts">
  import { getAppContext } from "$lib/app/context";
  import Button from "$lib/ui/Button.svelte";

  const { jobs, run } = getAppContext();
  const job = jobs.state;
  let busy = $state(false);

  async function act(fn: () => Promise<unknown>) {
    busy = true;
    await run(fn);
    busy = false;
  }
</script>

<section class="job" aria-labelledby="job-h">
  {#if $job.status === "failed"}
    <h2 id="job-h">Could not finish this job</h2>
    <p class="error" role="alert">{$job.error}</p>
    <div class="actions">
      <Button disabled={busy} onclick={() => act(() => jobs.retry())}>Retry</Button>
      <Button variant="secondary" disabled={busy} onclick={() => act(() => jobs.cancel())}>Cancel job</Button>
    </div>
  {:else}
    <h2 id="job-h">Building your plan…</h2>
    <div class="track" aria-hidden="true"><span></span></div>
    <p class="progress" aria-live="polite">{$job.progress || "Working…"}</p>
    <p class="hint">You can return to your training. This job is saved.</p>
    <div class="actions">
      <Button variant="secondary" disabled={busy} onclick={() => act(() => jobs.cancel())}>Cancel job</Button>
    </div>
  {/if}
</section>

<style>
  .job {
    padding: 14px;
  }
  h2 {
    margin: 0 0 10px;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 24px;
    text-transform: uppercase;
  }
  .error {
    margin: 0 0 14px;
    padding: 10px 16px;
    background: var(--tint);
    border-left: 4px solid var(--signal);
    font-weight: 500;
  }
  .track {
    height: 4px;
    margin-bottom: 10px;
    overflow: hidden;
    background: var(--rule);
  }
  .track span {
    display: block;
    width: 30%;
    height: 100%;
    background: var(--ink);
    animation: slide 1.4s ease-in-out infinite;
  }
  @keyframes slide {
    from {
      transform: translateX(-100%);
    }
    to {
      transform: translateX(340%);
    }
  }
  @media (prefers-reduced-motion: reduce) {
    .track span {
      animation: none;
      width: 100%;
    }
  }
  .progress {
    margin: 0 0 6px;
    white-space: pre-wrap;
  }
  .hint {
    margin: 0 0 14px;
    color: var(--dim);
    font-size: 13px;
  }
  .actions {
    display: flex;
    flex-direction: column;
    align-items: flex-start;
    gap: 12px;
  }
</style>
