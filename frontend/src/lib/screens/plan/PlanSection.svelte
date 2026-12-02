<script lang="ts">
  import type { PlanView } from "$lib/domain/plan-model";
  import Button from "$lib/ui/Button.svelte";

  let {
    view,
    replica,
    onweeks,
    oncurrent,
    ondeload,
    ondelete,
  }: {
    view: PlanView;
    /** Current week only exists for the active plan. */
    replica: boolean;
    onweeks: (n: number, input: HTMLInputElement) => void;
    oncurrent: (weekIdx: number) => void;
    ondeload: (weekIdx: number) => void;
    ondelete: (weekIdx: number) => void;
  } = $props();
  const uid = $props.id();

  let open = $state(false);
  const weeks = $derived(Array.from({ length: view.numWeeks }, (_, w) => w));
</script>

<section class="plan">
  <button
    type="button"
    class="toggle"
    aria-expanded={open}
    aria-controls="{uid}-body"
    onclick={() => (open = !open)}
    >Plan settings <span aria-hidden="true">{open ? "▴" : "▾"}</span></button
  >
  {#if open}
    <div id="{uid}-body" class="body">
      <div class="fields">
        <label>
          <span class="lbl">Weeks</span>
          <input
            type="number"
            inputmode="numeric"
            min="1"
            max="52"
            value={view.numWeeks}
            onchange={(e) => onweeks(Number(e.currentTarget.value), e.currentTarget)}
          />
        </label>
        {#if replica}
          <label>
            <span class="lbl">Current week</span>
            <select
              value={view.currentWeek ?? ""}
              onchange={(e) => {
                const v = e.currentTarget.value;
                if (v !== "") oncurrent(Number(v));
              }}
            >
              {#if view.currentWeek === null}<option value="">Not in this block</option>{/if}
              {#each weeks as w (w)}<option value={w}>Week {w + 1}</option>{/each}
            </select>
          </label>
        {/if}
      </div>
      <ul aria-label="Weeks">
        {#each weeks as w (w)}
          {@const deload = view.deloadWeeks.includes(w)}
          <li class:deload>
            <span class="wk">W{w + 1}</span>
            <Button variant="secondary" label="Deload week {w + 1}" pressed={deload} onclick={() => ondeload(w)}
              >Deload</Button
            >
            <Button
              variant="secondary"
              label="Delete week {w + 1}"
              disabled={view.numWeeks <= 1}
              onclick={() => ondelete(w)}>Delete</Button
            >
          </li>
        {/each}
      </ul>
    </div>
  {/if}
</section>

<style>
  .plan {
    border-bottom: 1px solid var(--rule);
  }
  .toggle {
    display: flex;
    align-items: center;
    justify-content: space-between;
    width: 100%;
    min-height: 48px;
    padding: 0 14px;
    background: transparent;
    color: var(--ink);
    border: 0;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 16px;
    letter-spacing: 0.04em;
    text-transform: uppercase;
    cursor: pointer;
  }
  .body {
    padding: 0 14px 14px;
  }
  .fields {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
    gap: 12px;
    margin-bottom: 12px;
  }
  label {
    display: block;
  }
  .lbl {
    display: block;
    margin-bottom: 4px;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
  }
  input,
  select {
    width: 100%;
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  li {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 6px 4px;
    border-top: 1px solid var(--rule);
  }
  li.deload {
    background: var(--tint);
  }
  .wk {
    flex: 1;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 18px;
  }
</style>
