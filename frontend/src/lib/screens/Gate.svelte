<script lang="ts" module>
  import type { AccountConnection, AccountSession } from "$lib/data/account";
  import type { Training } from "$lib/data";
  export type GateReady = {
    account: AccountConnection;
    training: Training;
    session: AccountSession;
    signOut: () => Promise<void>;
  };
</script>

<script lang="ts">
  import { onMount, type Snippet } from "svelte";
  import { page } from "$app/state";
  import { goto } from "$app/navigation";
  import Button from "$lib/ui/Button.svelte";
  import Logo from "$lib/ui/Logo.svelte";
  import { Training as TrainingReplica, exportLegacyReplica } from "$lib/data";
  import { adoptLegacyDrafts, legacyDrafts } from "$lib/domain/drafts";
  import {
    AccountConnection as Connection,
    cachedSession,
    rememberSession,
    sessionKey,
    validUntil,
    type CachedSession,
  } from "$lib/data/account";
  import { download } from "$lib/domain/training";

  let { ready }: { ready: Snippet<[GateReady]> } = $props();

  let checking = $state(true);
  let busy = $state(false);
  let error = $state("");
  let connection = $state<AccountConnection>();
  let training = $state<Training>();
  let migration = $state<Training>();
  let cache = $state<CachedSession>();
  let loaded = $state(false);
  let loadFailed = $state(false);
  let logoutFailed = $state(false);

  // Plain variables: none of these drive the UI.
  let version = 0;
  let refreshInProgress = false;
  let signingOut = false;
  const logoutKey = "strength-guru-logout-pending";
  let logoutAccount: string | undefined;
  let expiryTimer: ReturnType<typeof setTimeout>;
  let bus: BroadcastChannel | undefined;

  const pathname = $derived(page.url.pathname);
  const fragment = $derived(pathname === "/invite" ? page.url.hash.slice(1) : "");
  const token = $derived(
    fragment.startsWith("token=")
      ? new URLSearchParams(fragment).get("token") || ""
      : fragment,
  );

  function closeAccount() {
    clearTimeout(expiryTimer);
    connection?.close();
    training?.close();
    migration?.close();
    connection = undefined;
    training = undefined;
    migration = undefined;
    cache = undefined;
    loaded = false;
    loadFailed = false;
    if (!signingOut) busy = false;
  }

  function invalidate(accountId = connection?.id ?? cachedSession()?.session.accountId) {
    const latest = cachedSession();
    version++;
    closeAccount();
    if (!latest || latest.session.accountId === accountId) {
      rememberSession();
      bus?.postMessage({ signedOut: accountId });
    }
    checking = false;
  }

  function updateExpiry(value: CachedSession) {
    cache = value;
    connection?.update(value);
    clearTimeout(expiryTimer);
    expiryTimer = setTimeout(() => {
      closeAccount();
      void refresh();
    }, Math.max(0, validUntil(value) - Date.now()));
  }

  async function useSession(value: CachedSession, online: boolean, check: number) {
    if (check !== version || validUntil(value) <= Date.now()) return;
    if (connection?.id === value.session.accountId && (training || migration)) {
      updateExpiry(value);
      return;
    }
    closeAccount();
    const next = new Connection(value.session.accountId, value, () => invalidate(next.id));
    const replica = new TrainingReplica(next);
    connection = next;
    updateExpiry(value);
    let legacyStatus: "none" | "adoptable" | "export" = "none";
    if (value.session.legacyOwner) {
      try {
        if (online) legacyStatus = await replica.legacyStatus();
        else if ((await exportLegacyReplica()).epoch) legacyStatus = "export";
      } catch {
        if ((await exportLegacyReplica().catch(() => undefined))?.epoch) legacyStatus = "export";
      }
    }
    if (check !== version || next.signal.aborted) {
      replica.close();
      return;
    }
    if (legacyStatus === "adoptable") migration = replica;
    else training = replica;
  }

  async function finishMigration(adopt: boolean) {
    const current = connection;
    const replica = migration;
    if (!current || !replica) return;
    busy = true;
    error = "";
    try {
      if (adopt) {
        if (!(await replica.migrateLegacy(() => adoptLegacyDrafts(current.id)))) {
          error =
            "This account already has a local snapshot or the server data changed. You can export your previous app data.";
          return;
        }
      }
      current.assertActive();
      migration = undefined;
      training = replica;
    } catch (e) {
      if (!current.signal.aborted) error = e instanceof Error ? e.message : String(e);
    } finally {
      if (!current.signal.aborted) busy = false;
    }
  }

  // Open the replica once a connection has a Training; "ready" gates the app.
  $effect(() => {
    const replica = training;
    if (!replica) return;
    const stop = replica.subscribe((s) => {
      loaded = s.ready;
      loadFailed = !s.ready && !!s.error;
    });
    void replica.initialize().catch(() => {});
    return stop;
  });

  function retryLoad() {
    loadFailed = false;
    void training?.initialize().catch(() => {});
  }

  async function refresh() {
    if (refreshInProgress || signingOut || pendingLogout()) return;
    refreshInProgress = true;
    const check = version;
    try {
      const response = await fetch("/api/v1/auth/session", {
        cache: "no-store",
        signal: AbortSignal.timeout(5000),
      });
      if (check !== version) return;
      if (response.status === 401) {
        if (connection || cachedSession()) invalidate();
        return;
      }
      if (!response.ok) {
        if (!connection) error = "Could not verify your session.";
        return;
      }
      const session = (await response.json()) as AccountSession;
      if (check !== version) return;
      const value = { session, verifiedAt: Date.now() };
      rememberSession(value);
      await useSession(value, true, check);
    } catch (failure) {
      if (check !== version) return;
      if (failure instanceof SyntaxError) {
        if (!connection) error = "Could not verify your session.";
        return;
      }
      const value = cachedSession();
      if (value) await useSession(value, false, check);
    } finally {
      refreshInProgress = false;
      if (check === version) checking = false;
      else if (checking) void refresh();
    }
  }

  function pendingLogout() {
    try {
      return localStorage.getItem(logoutKey) ?? undefined;
    } catch {
      return logoutAccount;
    }
  }

  function setPendingLogout(id?: string) {
    logoutAccount = id;
    try {
      if (id) localStorage.setItem(logoutKey, id);
      else localStorage.removeItem(logoutKey);
    } catch {
      // Keep the pending logout in memory for this tab.
    }
  }

  function crossTabChange(signedOut = false) {
    logoutAccount = pendingLogout();
    logoutFailed = !!logoutAccount;
    const value = cachedSession();
    if (!signedOut && !logoutFailed && value?.session.accountId === connection?.id) return;
    version++;
    closeAccount();
    checking = !signedOut && !logoutFailed && !!value;
    if (checking) void refresh();
  }

  onMount(() => {
    const authError = page.url.searchParams.get("authError");
    if (authError === "invitation_required") error = "An invitation is required to create an account.";
    else if (authError === "invalid_invitation") error = "This invitation has expired or has already been used.";
    else if (authError) error = "Sign-in failed. Please try again.";
    if (typeof BroadcastChannel !== "undefined") {
      bus = new BroadcastChannel("strength-guru-account");
      bus.onmessage = ({ data }) => {
        if (data?.signedOut && data.signedOut === connection?.id) crossTabChange(true);
      };
    }
    const storageChanged = (event: StorageEvent) => {
      if ([sessionKey, logoutKey, null].includes(event.key)) crossTabChange();
    };
    const whenVisible = () => {
      if (document.visibilityState === "visible") void refresh();
    };
    const timer = setInterval(whenVisible, 15000);
    window.addEventListener("storage", storageChanged);
    window.addEventListener("online", refresh);
    document.addEventListener("visibilitychange", whenVisible);
    logoutAccount = pendingLogout();
    if (logoutAccount) {
      checking = false;
      logoutFailed = true;
      void signOut();
    } else void refresh();
    return () => {
      version++;
      clearInterval(timer);
      closeAccount();
      bus?.close();
      window.removeEventListener("storage", storageChanged);
      window.removeEventListener("online", refresh);
      document.removeEventListener("visibilitychange", whenVisible);
    };
  });

  async function signIn() {
    busy = true;
    error = "";
    try {
      const url = page.url;
      const returnTo =
        url.pathname === "/invite"
          ? "/"
          : url.pathname + (url.searchParams.has("authError") ? "" : url.search);
      const response = await fetch("/api/v1/auth/login", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ ...(token ? { invite: token } : {}), returnTo }),
        signal: AbortSignal.timeout(10000),
      });
      const result = await response.json();
      if (!response.ok) throw new Error(result.message || "Could not start sign-in.");
      location.assign(result.authorizationUrl);
    } catch (e) {
      error = e instanceof Error ? e.message : String(e);
      busy = false;
    }
  }

  async function signOut() {
    const accountId = connection?.id ?? logoutAccount;
    if (!accountId) return;
    setPendingLogout(accountId);
    signingOut = true;
    busy = true;
    error = "";
    invalidate(accountId);
    try {
      const response = await fetch("/api/v1/auth/logout", {
        method: "POST",
        headers: { "content-type": "application/json", "X-Strength-Guru-Account": accountId },
        body: "{}",
        cache: "no-store",
        signal: AbortSignal.timeout(5000),
      });
      if (
        !response.ok &&
        response.status !== 401 &&
        !(response.status === 409 && (await response.json().catch(() => null))?.code === "account_changed")
      )
        throw new Error("Could not sign out on the server.");
      logoutFailed = false;
      setPendingLogout();
    } catch {
      logoutFailed = true;
      error = "Could not sign out on the server. Reconnect and retry.";
    } finally {
      busy = false;
      signingOut = false;
    }
  }

  async function exportLegacy() {
    const current = connection;
    if (!cache?.session.legacyOwner || !current) return;
    try {
      const [replica, drafts] = await Promise.all([exportLegacyReplica(), legacyDrafts()]);
      current.assertActive();
      download(JSON.stringify({ replica, drafts }, null, 2), "strength-guru-legacy.json");
    } catch (e) {
      if (!current.signal.aborted) error = e instanceof Error ? e.message : String(e);
    }
  }

</script>

<svelte:head><title>StrengthGuru</title></svelte:head>

{#if connection && training && loaded && pathname === "/invite"}
  <main class="gate" id="main">
    <Logo size={150} />
    <h1 class="word">Strength Guru</h1>
    <p>You are signed in.</p>
    <div class="actions"><Button onclick={() => goto("/")}>Open training</Button></div>
  </main>
{:else if connection && training && loaded && cache}
  {#key connection}
    {@render ready({ account: connection, training, session: cache.session, signOut })}
  {/key}
{:else if connection && migration}
  <main class="gate" id="main">
    <Logo size={150} />
    <h1 class="word">Strength Guru</h1>
    <p>Training edits and drafts saved in this browser can be added to your account.</p>
    <div class="actions">
      <Button disabled={busy} onclick={() => finishMigration(true)}>Adopt</Button>
      <Button variant="secondary" disabled={busy} onclick={exportLegacy}>Export previous app data</Button>
      <Button variant="secondary" disabled={busy} onclick={() => finishMigration(false)}>Continue without importing</Button>
      <Button variant="secondary" disabled={busy} onclick={signOut}>Sign out</Button>
    </div>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  </main>
{:else if connection && training && loadFailed}
  <main class="gate" id="main">
    <Logo size={150} />
    <h1 class="word">Strength Guru</h1>
    <p>Could not open your training data.</p>
    <div class="actions"><Button onclick={retryLoad}>Retry</Button></div>
  </main>
{:else if connection}
  <main class="gate" id="main">
    <Logo size={150} />
    <h1 class="word">Strength Guru</h1>
    <p role="status">Opening your training data…</p>
  </main>
{:else if checking}
  <main class="gate" id="main">
    <Logo size={150} />
    <h1 class="word">Strength Guru</h1>
    <p role="status">Checking your session…</p>
  </main>
{:else}
  <main class="gate" id="main">
    <Logo size={150} />
    <h1 class="word">Strength Guru</h1>
    {#if logoutFailed}
      <div class="actions"><Button disabled={busy} onclick={signOut}>Retry sign-out</Button></div>
    {:else if pathname === "/invite" && !token}
      <p>This invitation link is incomplete.</p>
      <div class="actions"><Button onclick={() => goto("/")}>Return to sign in</Button></div>
    {:else}
      {#if token}<p>Sign in to accept your invitation.</p>{/if}
      <div class="actions"><Button disabled={busy} onclick={signIn}>Sign in</Button></div>
    {/if}
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  </main>
{/if}

<style>
  .gate {
    display: grid;
    justify-items: center;
    align-content: center;
    gap: 14px;
    min-height: 100dvh;
    padding: 32px 24px;
    text-align: center;
  }
  .word {
    font-size: 30px;
    letter-spacing: 0.04em;
  }
  .gate p {
    margin: 0;
    max-width: 28rem;
  }
  .actions {
    display: grid;
    gap: 12px;
    width: min(100%, 22rem);
    margin-top: 8px;
  }
  .error {
    color: var(--signal);
    font-weight: 500;
  }
</style>
