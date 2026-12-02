<script lang="ts">
  import { getAppContext } from "$lib/app/context";
  import { truth, type Row } from "$lib/domain/training";
  import Button from "$lib/ui/Button.svelte";
  import Confirm from "$lib/ui/Confirm.svelte";
  import NameDialog from "$lib/ui/NameDialog.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";

  const { training, run } = getAppContext();

  type Naming = { action: "create" | "rename" | "duplicate"; plan?: Row; value: string };

  const tables = $derived($training.tables);
  const plans = $derived<Row[]>(tables?.mesocycles || []);

  let managing = $state<string | null>(null);
  let naming = $state<Naming | null>(null);
  let deleting = $state<Row | null>(null);
  let busy = $state(false);

  const titles = { create: "New plan", rename: "Rename plan", duplicate: "Duplicate plan" };

  async function act(fn: () => Promise<unknown>) {
    busy = true;
    await run(fn);
    busy = false;
  }

  function activate(plan: Row) {
    if (truth(plan.is_active) || busy) return;
    void act(() => training.command("activateMeso", { id: plan.id }));
  }
  function startNaming(action: Naming["action"], plan?: Row) {
    naming = {
      action,
      plan,
      value: action === "duplicate" ? `${plan!.name} copy` : plan?.name || "",
    };
  }
  function save(name: string) {
    const n = naming;
    naming = null;
    if (!n) return;
    managing = null;
    void act(() =>
      n.action === "create"
        ? training.command("createMeso", { name })
        : training.command(n.action === "rename" ? "renameMeso" : "duplicateMeso", {
            id: n.plan!.id,
            name,
            newName: name,
          }),
    );
  }
  function remove() {
    const plan = deleting;
    deleting = null;
    if (!plan) return;
    managing = null;
    void act(() => training.command("deleteMeso", { id: plan.id }));
  }
</script>

<main>
<ScreenHeader back="/" title="Plans" />

<div class="page">
  {#if plans.length === 0}
    <p class="empty">No plans yet.</p>
  {/if}
  <ul>
    {#each plans as plan (plan.id)}
      {@const active = truth(plan.is_active)}
      <li>
        <div class="row">
          <button class="pick" type="button" disabled={busy} onclick={() => activate(plan)}>
            <span class="name">{plan.name}</span>
            <span class="detail">{plan.num_weeks} weeks</span>
            {#if active}<span class="active">Active</span>{/if}
          </button>
          <button
            class="more"
            type="button"
            aria-label={`Manage ${plan.name}`}
            aria-expanded={managing === plan.id}
            onclick={() => (managing = managing === plan.id ? null : plan.id)}
          >&hellip;</button>
        </div>
        {#if managing === plan.id}
          <div class="manage">
            <Button variant="secondary" disabled={busy} onclick={() => startNaming("rename", plan)}>Rename</Button>
            <Button variant="secondary" disabled={busy} onclick={() => startNaming("duplicate", plan)}>Duplicate</Button>
            <Button variant="secondary" disabled={busy} onclick={() => (deleting = plan)}>Delete</Button>
          </div>
        {/if}
      </li>
    {/each}
  </ul>
  <div class="new">
    <Button disabled={busy} onclick={() => startNaming("create")}>New plan</Button>
  </div>
</div>
</main>

<NameDialog
  open={naming !== null}
  title={naming ? titles[naming.action] : ""}
  value={naming?.value ?? ""}
  onsave={save}
  oncancel={() => (naming = null)}
/>
<Confirm
  open={deleting !== null}
  title="Delete plan?"
  message={deleting ? `Delete “${deleting.name}” and its training logs?` : ""}
  confirmLabel="Delete plan"
  onconfirm={remove}
  oncancel={() => (deleting = null)}
/>

<style>
  .page {
    width: 100%;
    max-width: 640px;
    margin: 0 auto;
    padding: 0 14px 24px;
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  li {
    border-bottom: 1px solid var(--rule);
  }
  .row {
    display: flex;
    align-items: stretch;
  }
  .pick {
    display: flex;
    flex: 1;
    flex-wrap: wrap;
    align-items: center;
    gap: 2px 12px;
    min-height: 56px;
    padding: 6px 0;
    background: transparent;
    color: var(--ink);
    border: 0;
    font: inherit;
    text-align: left;
    cursor: pointer;
  }
  .pick:disabled {
    cursor: default;
  }
  .name {
    flex: 1 0 100%;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 18px;
    text-transform: uppercase;
    overflow-wrap: anywhere;
  }
  .detail {
    color: var(--dim);
  }
  .active {
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
    padding: 1px 6px;
    border: 1.5px solid var(--ink);
  }
  .more {
    flex: none;
    min-width: 44px;
    min-height: 44px;
    background: transparent;
    color: var(--ink);
    border: 0;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 24px;
    cursor: pointer;
  }
  .manage {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
    padding: 4px 0 14px;
  }
  .empty {
    color: var(--dim);
  }
  .new {
    margin-top: 20px;
  }
</style>
