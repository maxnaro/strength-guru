<script lang="ts">
  import { getAppContext } from "$lib/app/context";
  import { download } from "$lib/domain/training";
  import { describeOp, keepBlocked, opTime, updateWarning, type QueuedOp } from "$lib/domain/sync";
  import Button from "$lib/ui/Button.svelte";
  import Confirm from "$lib/ui/Confirm.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import WarnBar from "$lib/ui/WarnBar.svelte";

  const { training, run, updateReady, applyUpdate } = getAppContext();

  let busy = $state(false);
  let loadError = $state("");
  let waiting = $state<QueuedOp[]>([]);
  let discarding = $state<{ id: string; ack: boolean } | null>(null);
  let confirmUpdate = $state(false);

  const s = $derived($training);
  const exercises = $derived(s.tables?.exercises || []);

  // Reload the queue whenever the outbox size or conflicts change.
  $effect(() => {
    void s.pending;
    void s.conflicts.length;
    let live = true;
    (async () => {
      try {
        const raw = JSON.parse(await training.exportPending());
        if (live) {
          waiting = Array.isArray(raw) ? raw : [];
          loadError = "";
        }
      } catch (e) {
        if (live) loadError = String(e instanceof Error ? e.message : e);
      }
    })();
    return () => (live = false);
  });

  const queue = $derived(waiting.filter((o: any) => o.state !== "conflict" && !s.conflicts.some((c) => c.id === o.id)));

  async function retry() {
    busy = true;
    await run(() => training.sync());
    busy = false;
  }
  const exportPending = () =>
    run(async () => download(await training.exportPending(), "strength-guru-pending.json"));

  function update() {
    if (s.pending > 0) confirmUpdate = true;
    else applyUpdate();
  }
  async function discard() {
    const id = discarding?.id;
    discarding = null;
    if (id) await run(() => training.discard(id));
  }
  const side = (v: any) =>
    v ? `${v.weight ?? "—"} kg · ${v.reps ?? "—"} reps · RIR ${v.rir ?? "—"}` : "";
</script>

<main>
<ScreenHeader back="/" title="Sync" />

<div class="page">
  <p class="status">
    {s.connected ? "Online" : "Offline"} ·
    {s.pending === 1 ? "1 change waiting" : `${s.pending} changes waiting`}
  </p>
  {#if s.error}<p class="note">{s.error}</p>{/if}
  {#if loadError}<p class="note">{loadError}</p>{/if}

  <section aria-labelledby="queue-h">
    <h2 id="queue-h">Waiting to send</h2>
    {#if queue.length}
      <ul>
        {#each queue as op (op.id)}
          <li><span>{describeOp(op, exercises)}</span><time>{opTime(op)}</time></li>
        {/each}
      </ul>
    {:else}
      <p class="note">Nothing waiting.</p>
    {/if}
    <div class="actions">
      <Button variant="secondary" disabled={busy} onclick={retry}>Retry now</Button>
      <Button variant="secondary" onclick={exportPending}>Export pending</Button>
      {#if $updateReady}<Button variant="secondary" onclick={update}>Apply app update</Button>{/if}
    </div>
  </section>

  {#if s.conflicts.length}
    <section aria-labelledby="conflicts-h">
      <h2 id="conflicts-h">Conflicts</h2>
      {#each s.conflicts as c (c.id)}
        <div class="conflict">
          <WarnBar>
            <strong>{describeOp(c, exercises)}</strong><br />
            {c.error || "This change conflicts with the server version."}
          </WarnBar>
          {#if c.body?.type === "upsertSetEntry" || c.body?.type === "deleteSetEntry"}
            <dl>
              <dt>This device</dt>
              <dd>{c.body.type === "deleteSetEntry" ? "Remove this set" : side(c.localValue)}</dd>
              <dt>Other</dt>
              <dd>{c.serverValue ? side(c.serverValue) : "This set no longer exists."}</dd>
            </dl>
          {/if}
          {#if ["program_changed", "dataset_changed", "deleted_reference"].includes(c.code || "")}
            <p class="note">
              Export this change before discarding it, then review the current program and log it in
              the intended session.
            </p>
          {:else if c.code === "result_unconfirmed"}
            <p class="note">
              This program change was saved on the server. Retry the original action to recover its
              result, or acknowledge it here.
            </p>
          {/if}
          <div class="pair">
            <Button
              variant="secondary"
              disabled={keepBlocked.includes(c.code || "")}
              onclick={() => run(() => training.keepLocal(c.id))}>Keep this device</Button
            >
            <Button
              variant="secondary"
              onclick={() => (discarding = { id: c.id, ack: c.code === "result_unconfirmed" })}
              >{c.code === "result_unconfirmed" ? "Acknowledge saved result" : "Keep other"}</Button
            >
          </div>
        </div>
      {/each}
    </section>
  {/if}
</div>
</main>

<Confirm
  open={discarding !== null}
  title={discarding?.ack ? "Acknowledge saved result?" : "Keep the other version?"}
  message={discarding?.ack
    ? "This clears the local confirmation record. The saved server change remains."
    : "The local change on this device will be discarded and the server version used. Export pending first to keep a copy."}
  confirmLabel="Confirm"
  onconfirm={discard}
  oncancel={() => (discarding = null)}
/>
<Confirm
  open={confirmUpdate}
  title="Update with unsynced changes?"
  message={updateWarning}
  confirmLabel="Apply update"
  onconfirm={() => {
    confirmUpdate = false;
    applyUpdate();
  }}
  oncancel={() => (confirmUpdate = false)}
/>

<style>
  .page {
    padding: 14px;
    max-width: 640px;
    margin: 0 auto;
  }
  .status {
    margin: 0 0 12px;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 18px;
    text-transform: uppercase;
    letter-spacing: 0.04em;
  }
  h2 {
    margin: 20px 0 8px;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 15px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--dim);
  }
  ul {
    list-style: none;
    margin: 0;
    padding: 0;
    border-top: 1.5px solid var(--ink);
  }
  li {
    display: flex;
    justify-content: space-between;
    gap: 12px;
    padding: 12px 0;
    border-bottom: 1px solid var(--dim);
  }
  time,
  .note {
    color: var(--dim);
    font-size: 13px;
  }
  .actions,
  .pair {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
    margin-top: 14px;
  }
  .conflict {
    margin-bottom: 18px;
  }
  dl {
    display: grid;
    grid-template-columns: auto 1fr;
    gap: 4px 12px;
    margin: 10px 0 0;
  }
  dt {
    font-family: var(--cond);
    font-weight: 600;
    text-transform: uppercase;
    color: var(--dim);
  }
  dd {
    margin: 0;
  }
</style>
