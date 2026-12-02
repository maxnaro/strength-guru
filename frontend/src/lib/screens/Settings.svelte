<script lang="ts">
  import { onMount } from "svelte";
  import metadata from "../../../package.json";
  import { getAppContext } from "$lib/app/context";
  import { getTheme, setTheme, type Theme } from "$lib/app/theme";
  import Confirm from "$lib/ui/Confirm.svelte";
  import LinkRow from "$lib/ui/LinkRow.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import Segmented from "$lib/ui/Segmented.svelte";

  const { training, account, session, api, run, signOut } = getAppContext();

  const backupKey = "sg-last-backup";
  const revision = (import.meta.env.VITE_GIT_SHA || "development").slice(0, 7);
  const themeNames: Record<Theme, string> = { light: "Light", dark: "Dark", auto: "Auto" };

  let theme = $state<string>(getTheme());
  let themeOpen = $state(false);
  let busy = $state(false);
  let lastSync = $state<number>();
  let lastBackup = $state<string>();
  let activeInvites = $state<number>();
  let restoreFile: HTMLInputElement | undefined = $state();
  let preview = $state<{ token: string; counts?: Record<string, number> } | null>(null);
  let danger = $state<"wipe" | "reseed" | null>(null);

  const s = $derived($training);

  onMount(() => {
    try {
      lastBackup = localStorage.getItem(backupKey) ?? undefined;
    } catch {
      /* storage unavailable */
    }
    if (session.owner)
      api("auth/invites")
        .then((r) => (activeInvites = (r.invites as { status: string }[]).filter((i) => i.status === "active").length))
        .catch(() => {});
  });

  $effect(() => {
    setTheme(theme as Theme);
  });

  function ago(at: number) {
    const minutes = Math.floor((Date.now() - at) / 60000);
    return minutes < 1 ? "just now" : `${minutes} min ago`;
  }
  const syncDetail = $derived(
    lastSync
      ? `synced ${ago(lastSync)}`
      : !s.connected
        ? "offline"
        : s.pending > 0
          ? `${s.pending} pending`
          : "synced",
  );

  async function syncNow() {
    busy = true;
    if (await run(() => training.sync())) lastSync = Date.now();
    busy = false;
  }

  async function backup() {
    busy = true;
    await run(async () => {
      // A failed sync leaves changes pending, which the check below reports.
      await training.sync().catch(() => {});
      if ($training.pending) throw Error("Sync or resolve pending changes before backing up.");
      const r = await account.fetch("/api/v1/backups");
      if (!r.ok) throw Error("Backup failed");
      const a = document.createElement("a");
      const blob = await r.blob();
      account.assertActive();
      a.href = URL.createObjectURL(blob);
      a.download = "strength-guru.sqlite";
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
      lastBackup = new Date().toLocaleDateString(undefined, { month: "short", day: "numeric" });
      try {
        localStorage.setItem(backupKey, lastBackup);
      } catch {
        /* storage unavailable */
      }
    });
    busy = false;
  }

  async function inspectRestore(event: Event) {
    const input = event.target as HTMLInputElement;
    const f = input.files?.[0];
    if (!f) return;
    await run(async () => {
      const r = await account.fetch("/api/v1/backups/inspect", {
        method: "POST",
        headers: { "content-type": "application/vnd.sqlite3" },
        body: f,
      });
      const result = await r.json();
      if (!r.ok) throw Error(result.message || result.error || "Could not inspect backup");
      preview = result;
    });
    input.value = "";
  }

  const counts = $derived(
    preview
      ? `Programs ${preview.counts?.mesocycles ?? 0} · Exercises ${preview.counts?.exercises ?? 0} · Sessions ${preview.counts?.session_logs ?? 0} · Logged sets ${preview.counts?.set_entries ?? 0}.`
      : "",
  );

  async function restore() {
    const token = preview?.token;
    preview = null;
    if (token) await run(() => training.restore(token));
  }

  async function confirmDanger() {
    const action = danger;
    danger = null;
    if (action) await run(() => training.command(action === "wipe" ? "wipeAllData" : "forceReseed", {}));
  }
</script>

<main>
  <ScreenHeader back="/" title="Settings" />

  <div class="page">
    <section aria-label="Preferences and account">
      <LinkRow label="Theme" detail={themeNames[theme as Theme]} onclick={() => (themeOpen = !themeOpen)} />
      {#if themeOpen}
        <div class="inline">
          <Segmented
            label="Theme"
            bind:value={theme}
            options={[
              { value: "light", label: "Light" },
              { value: "dark", label: "Dark" },
              { value: "auto", label: "Auto" },
            ]}
          />
        </div>
      {/if}
      <LinkRow label="Sync now" detail={syncDetail} chevron={false} disabled={busy} onclick={syncNow} />
      <LinkRow
        label="Save backup"
        detail={lastBackup ? `last ${lastBackup}` : undefined}
        chevron={false}
        disabled={busy}
        onclick={backup}
      />
      <LinkRow label="Restore from file…" chevron={false} disabled={busy} onclick={() => restoreFile?.click()} />
      {#if session.owner}
        <LinkRow
          href="/settings/invitations"
          label="Invitations"
          detail={activeInvites === undefined ? undefined : `${activeInvites} active`}
        />
      {/if}
      <LinkRow label="Sign out" chevron={false} onclick={() => void signOut()} />
    </section>

    <section aria-labelledby="danger-h">
      <h2 id="danger-h">Danger zone</h2>
      <LinkRow label="Wipe all data" chevron={false} onclick={() => (danger = "wipe")} />
      <LinkRow label="Force reseed" chevron={false} onclick={() => (danger = "reseed")} />
    </section>

    <footer>StrengthGuru {metadata.version} · {revision}</footer>
  </div>
</main>

<input
  class="hidden"
  type="file"
  accept=".sqlite,.db,.sqlite3,application/vnd.sqlite3"
  tabindex="-1"
  aria-hidden="true"
  bind:this={restoreFile}
  onchange={inspectRestore}
/>

<Confirm
  open={preview !== null}
  title="Restore backup"
  message={`Restoring replaces the current server training data. ${counts} A recovery snapshot is saved on the server first.`}
  confirmLabel="Restore this backup"
  onconfirm={restore}
  oncancel={() => (preview = null)}
/>
<Confirm
  open={danger !== null}
  title={danger === "wipe" ? "Wipe all data?" : "Force reseed?"}
  message={danger === "wipe"
    ? "Deletes every plan, session and logged set on the server."
    : "Replaces your exercise library and demo data with the seed."}
  confirmLabel={danger === "wipe" ? "Wipe all data" : "Force reseed"}
  onconfirm={confirmDanger}
  oncancel={() => (danger = null)}
/>

<style>
  .page {
    padding: 0 0 24px;
  }
  .inline {
    padding: 10px 14px;
    border-bottom: 1px solid var(--rule);
  }
  h2 {
    margin: 24px 0 0;
    padding: 0 16px 6px;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 15px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--dim);
    border-bottom: 1.5px solid var(--ink);
  }
  footer {
    margin-top: 24px;
    padding: 0 16px;
    color: var(--dim);
    font-size: 13px;
  }
  .hidden {
    display: none;
  }
</style>
