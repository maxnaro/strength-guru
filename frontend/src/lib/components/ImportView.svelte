<script lang="ts">
  import type { Snippet } from "svelte";
  import Icon from "./Icon.svelte";
  import { groupStyle, importTarget, formatReps, formatRir, type Row } from "$lib/domain/training";
  export let epoch: string | undefined;
  export let job: Row | null, review: Row | null, pendingJob: Row | null;
  export let tables: Record<string, Row[]>;
  export let jobBusy: boolean, busy: boolean, aiAvailable: boolean | null;
  export let jobStatus: string, jobError: string;
  export let showJobs: () => void, retryJob: () => void, importBlock: () => void;
  export let reviewChanged: () => void, chooseFile: () => void, close: () => void;
  export let fixPlan: (data: Row, advisories: Row[]) => void;
  export let move: <T>(rows: T[], from: number, to: number) => T[];
  export let picker: (group: string, select: (row: Row) => void) => void;
  export let targetEditor: (row: Row, week: number, exercise?: Row) => void;
  export let aiLockNotice: Snippet<[string]>;
</script>
  <div class="page">
    <header class="page-heading">
      <a href="/meso" class="icon soft" aria-label="Back to mesocycle"
        ><Icon name="arrow_back" size={18} /></a
      >
      <h1>{review ? "Review training block" : "Import training block"}</h1>
    </header>
    {#if job?.dataset_epoch && job.dataset_epoch !== epoch}
      <p class="warning" role="status">
        This result was created before the server dataset was restored.
        Review its exercises and targets before importing it into the
        current dataset.
      </p>
    {/if}
    {#if jobBusy}<section class="import-state">
        <span class="spinner" aria-hidden="true"></span>
        <h2>Building your program…</h2>
        <p aria-live="polite" class="muted">{jobStatus}</p>
        <details open>
          <summary>Thinking</summary>
          <pre>{jobStatus}</pre>
        </details>
        <p class="hint">
          You can return to your training. This job is saved.
        </p>
        <button class="soft" on:click={showJobs}>AI jobs</button>
      </section>
    {:else if jobError}<section class="import-state">
        <h2>Could not finish this job</h2>
        <p class="warning" role="alert">{jobError}</p>
        <div class="row">
          <button class="solid" on:click={retryJob}>Retry</button><button
            class="soft"
            on:click={showJobs}>Saved jobs</button
          >
        </div>
      </section>
    {:else if review}<section class="review-header">
        <label class="eyebrow"
          >PLAN NAME<input
            class="title-input"
            bind:value={review.name}
          /></label
        >
        <div class="row">
          <span class="chip">{review.numWeeks} WEEKS</span><span
            class="chip">{review.days.length} DAYS</span
          >{#if review.skippedDayLabels?.length}<span class="chip warning"
              >{review.skippedDayLabels.length} DAYS SKIPPED</span
            >{/if}
        </div>
      </section>
      {#if review.advisories?.length}<section class="advisories">
          <div class="row">
            <h3>Plan review</h3>
            <button
              class="soft push"
              disabled={!aiAvailable}
              aria-describedby={aiAvailable
                ? undefined
                : "review-ai-status"}
              on:click={() => fixPlan(review!, review!.advisories)}
              >Fix with AI</button
            >
          </div>
          {@render aiLockNotice("review-ai-status")}
          {#each review.advisories as a, i}<div class="row advisory">
              <span class:warning={a.severity === "warn"}>{a.message}</span
              ><button
                class="icon push"
                aria-label="Dismiss advisory"
                on:click={() => {
                  review!.advisories.splice(i, 1);
                  reviewChanged();
                }}><Icon name="close" size={18} /></button
              >
            </div>{/each}
        </section>{/if}
      <div class="timeline-scroll import-grid">
        <div class="timeline-grid" style={`--weeks:${review.numWeeks}`}>
          <div class="timeline-header">
            <span></span>{#each Array(review.numWeeks) as _, w}<span
                >W{w + 1}</span
              >{/each}
          </div>
          {#each review.days as d, di}<section class="timeline-day">
              <div class="row day-heading">
                <button
                  class="icon"
                  disabled={di === 0}
                  aria-label={`Move ${d.label} earlier`}
                  on:click={() => {
                    review!.days = move(review!.days, di, di - 1);
                    reviewChanged();
                  }}><Icon name="arrow_upward" size={18} /></button
                ><button
                  class="icon"
                  disabled={di === review!.days.length - 1}
                  aria-label={`Move ${d.label} later`}
                  on:click={() => {
                    review!.days = move(review!.days, di, di + 1);
                    reviewChanged();
                  }}><Icon name="arrow_downward" size={18} /></button
                ><input
                  aria-label={`Day ${di + 1} label`}
                  bind:value={d.label}
                /><button
                  class="icon"
                  aria-label="Collapse day"
                  on:click={() => {
                    d.collapsed = !d.collapsed;
                    reviewChanged();
                  }}
                  ><Icon
                    name={d.collapsed ? "expand_more" : "expand_less"}
                    size={18}
                  /></button
                ><button
                  class="icon"
                  aria-label={`Delete ${d.label}`}
                  on:click={() => {
                    review!.days.splice(di, 1);
                    reviewChanged();
                  }}><Icon name="close" size={18} /></button
                >
              </div>
              {#if !d.collapsed}{#each d.exercises as e, ei}<div
                    class="timeline-row"
                    style={groupStyle(e.muscleGroup)}
                  >
                    <button
                      class="exercise-name"
                      on:click={() =>
                        picker(e.muscleGroup, (p) => {
                          Object.assign(e, {
                            name: p.name,
                            muscleGroup: p.group,
                          });
                          close();
                          reviewChanged();
                        })}
                      ><span
                        class="dot"
                        class:new-exercise={!(tables.exercises || []).some(
                          (x: Row) =>
                            x.name.toLowerCase() === e.name.toLowerCase(),
                        )}
                      ></span>{e.name}</button
                    >{#each Array(review.numWeeks) as _, w}{@const t =
                        importTarget(e, w)}<button
                        class="timeline-cell"
                        on:click={() => targetEditor(e, w, e)}
                        ><b>{formatReps(t.reps)}</b><small
                          >{formatRir(t.rir)}</small
                        ></button
                      >{/each}<button
                      class="icon remove-exercise"
                      aria-label={`Delete ${e.name}`}
                      on:click={() => {
                        d.exercises.splice(ei, 1);
                        reviewChanged();
                      }}><Icon name="close" size={18} /></button
                    >
                  </div>{/each}{/if}
            </section>{/each}
        </div>
      </div>
      {#if review.days.length < 7}<button
          class="ghost full"
          on:click={() => {
            review!.days.push({
              dayIdx: review!.days.length,
              label: "Rest Day",
              exercises: [],
            });
            reviewChanged();
          }}>+ Add Rest Day</button
        >{/if}
      <p class="hint">
        ● Existing exercise · <span class="warning">● Will be created</span>
      </p>
      <div class="sticky-import">
        <button
          class="solid full"
          disabled={busy || !review.name.trim()}
          on:click={importBlock}>{busy ? "Saving…" : "Import Block"}</button
        >
      </div>
    {:else}<section class="import-state import-start">
        <h2>Import your next block.</h2>
        {#if aiAvailable}<p class="muted">
            Choose a CSV or describe a program to generate.
          </p>{/if}
        {@render aiLockNotice("import-ai-status")}
        <button
          class="solid"
          disabled={!aiAvailable}
          aria-describedby={aiAvailable ? undefined : "import-ai-status"}
          on:click={() => chooseFile()}>Import CSV</button
        >{#if aiAvailable}<a href="/generate" class="soft"
            ><Icon name="auto_awesome_outlined" size={18} /> Generate Program</a
          >{:else}<button
            class="soft"
            disabled
            aria-describedby="import-ai-status">Generate Program</button
          >{/if}<button class="ghost" on:click={showJobs}
          >AI jobs and saved results</button
        >{#if pendingJob}<button class="soft" on:click={retryJob}
            >Recover saved job request</button
          >{/if}
      </section>{/if}
  </div>

<style>
  .page-heading > .icon {
    flex: none;
    padding: 0;
  }
  .import-state {
    display: grid;
    justify-items: start;
    max-width: 520px;
    border-top: 1px solid var(--border);
    gap: 10px;
    padding-block: 16px;
  }
  .import-start > :is(button, a) {
    width: 100%;
  }
  .import-state .spinner {
    margin: 0;
  }
  details {
    width: 100%;
  }
  summary {
    cursor: pointer;
  }
  pre {
    margin: 8px 0 0;
    padding: 10px;
    background: var(--surface2);
    border-radius: var(--radius-control);
    font: inherit;
    font-size: 13px;
    white-space: pre-wrap;
    overflow-wrap: anywhere;
  }
  .review-header {
    display: flex;
    flex-wrap: wrap;
    align-items: end;
    gap: 12px 16px;
    margin-bottom: 12px;
  }
  .review-header label {
    width: min(100%, 420px);
  }
  .review-header .row {
    flex-wrap: wrap;
    padding-bottom: 4px;
  }
  .title-input {
    font-size: 20px;
    font-weight: 600;
  }
  .advisories {
    padding: 8px 12px;
    margin-bottom: 12px;
    border-inline-start: 2px solid var(--warn);
    background: color-mix(in srgb, var(--warn) 15%, var(--surface));
  }
  .advisory {
    padding-block: 4px;
    border-top: 1px solid var(--border);
  }
  .timeline-scroll {
    overflow-x: auto;
    margin-bottom: 12px;
  }
  .timeline-grid {
    min-width: calc(220px + var(--weeks) * 58px + 44px);
  }
  .timeline-header,
  .timeline-row {
    display: grid;
    grid-template-columns: 220px repeat(var(--weeks), minmax(0, 1fr)) 44px;
    gap: 4px;
    align-items: stretch;
  }
  .timeline-header {
    color: var(--dim);
    font-size: 13px;
    text-align: center;
    padding-block: 8px;
  }
  .timeline-day {
    border-top: 1px solid var(--border);
  }
  .day-heading {
    padding-block: 6px;
  }
  .day-heading input {
    width: min(45vw, 220px);
    font-weight: 600;
  }
  .timeline-row {
    border-top: 1px solid var(--rule, var(--border));
  }
  .exercise-name {
    text-align: start;
    display: flex;
    gap: 8px;
    align-items: center;
    min-height: 44px;
    font-weight: 600;
  }
  .dot {
    width: 8px;
    height: 8px;
    flex: none;
    background: var(--success);
    border-radius: 50%;
  }
  .dot.new-exercise {
    background: var(--warn);
  }
  .timeline-cell {
    padding: 4px;
    min-height: 44px;
    display: grid;
    place-content: center;
    color: var(--text);
    font-family: var(--mono);
  }
  .timeline-cell b,
  .timeline-cell small {
    font-size: 13px;
    font-weight: 400;
  }
  .timeline-cell small {
    color: var(--dim);
  }
  .exercise-name:hover,
  .timeline-cell:hover {
    background: var(--surface2);
  }
  .sticky-import {
    position: sticky;
    bottom: 0;
    z-index: 5;
    padding-block: 10px calc(10px + env(safe-area-inset-bottom));
    margin-top: 12px;
    border-top: 1px solid var(--border);
    background: var(--surface);
  }
  @media (width < 620px) {
    .timeline-grid {
      min-width: calc(168px + var(--weeks) * 58px + 44px);
    }
    .timeline-header,
    .timeline-row {
      grid-template-columns: 168px repeat(var(--weeks), minmax(0, 1fr)) 44px;
    }
  }
</style>
