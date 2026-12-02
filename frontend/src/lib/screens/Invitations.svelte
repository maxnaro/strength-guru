<script lang="ts">
  import { onMount } from "svelte";
  import { getAppContext } from "$lib/app/context";
  import Button from "$lib/ui/Button.svelte";
  import Confirm from "$lib/ui/Confirm.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";

  type Invite = { id: string; createdAt: string; expiresAt: string; status: string };

  const { api, run, error, session } = getAppContext();

  let invites = $state<Invite[]>([]);
  let url = $state("");
  let busy = $state(false);
  let revoking = $state<string | null>(null);

  const load = () => run(async () => (invites = (await api("auth/invites")).invites));
  onMount(() => {
    if (session.owner) void load();
  });

  async function create() {
    busy = true;
    await run(async () => {
      url = (await api("auth/invites", "POST", {})).url;
      invites = (await api("auth/invites")).invites;
    });
    busy = false;
  }
  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
    } catch {
      error.set("Could not copy the link.");
    }
  }
  async function revoke() {
    const id = revoking;
    revoking = null;
    if (!id) return;
    await run(async () => {
      await api(`auth/invites/${id}`, "DELETE", {});
      invites = (await api("auth/invites")).invites;
    });
  }
</script>

<main>
  <ScreenHeader back="/settings" title="Invitations" />

  <div class="page">
    {#if !session.owner}
      <p class="note">Only the account owner can invite people.</p>
    {:else}
      <Button disabled={busy} onclick={create}>Create invitation</Button>
      {#if url}
        <div class="link">
          <label><span class="lbl">Invitation link</span><input readonly value={url} /></label>
          <Button variant="secondary" onclick={copy}>Copy invitation link</Button>
        </div>
      {/if}
      {#if invites.length}
        <ul>
          {#each invites as invite (invite.id)}
            <li>
              <span class="grow">{invite.status} · {new Date(invite.expiresAt).toLocaleDateString()}</span>
              {#if invite.status === "active"}
                <Button variant="secondary" disabled={busy} onclick={() => (revoking = invite.id)}>Revoke invitation</Button>
              {/if}
            </li>
          {/each}
        </ul>
      {:else}
        <p class="note">No invitations yet.</p>
      {/if}
    {/if}
  </div>
</main>

<Confirm
  open={revoking !== null}
  title="Revoke invitation?"
  message="The link stops working. Anyone who has not used it yet can no longer join."
  confirmLabel="Revoke"
  onconfirm={revoke}
  oncancel={() => (revoking = null)}
/>

<style>
  .page {
    display: grid;
    gap: 14px;
    padding: 14px;
  }
  .link {
    display: grid;
    gap: 10px;
  }
  ul {
    margin: 0;
    padding: 0;
    list-style: none;
    border-top: 1.5px solid var(--ink);
  }
  li {
    display: flex;
    align-items: center;
    gap: 10px;
    min-height: 48px;
    border-bottom: 1px solid var(--rule);
  }
  .lbl {
    display: block;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 14px;
    text-transform: uppercase;
    letter-spacing: 0.04em;
    color: var(--dim);
  }
  input {
    width: 100%;
    min-height: 44px;
    padding: 0 10px;
    background: var(--field);
    color: var(--ink);
    border: 1.5px solid var(--ink);
    font: inherit;
  }
  .grow {
    flex: 1;
    font-family: var(--cond);
    font-weight: 600;
    text-transform: uppercase;
  }
  .note {
    margin: 0;
    color: var(--dim);
  }
</style>
