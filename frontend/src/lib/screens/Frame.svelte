<script lang="ts">
  import { appPath, appRoute } from "$lib/app/paths";
  import { onMount, type Snippet } from "svelte";
  import { writable } from "svelte/store";
  import { afterNavigate, goto } from "$app/navigation";
  import { page } from "$app/state";
  import {
    createAiAvailability,
    createApi,
    createRun,
    setAppContext,
    type AppContext,
  } from "$lib/app/context";
  import { createJobs } from "$lib/app/jobs";
  import { createServiceWorkerUpdates } from "$lib/app/update";
  import { accountDrafts } from "$lib/domain/drafts";
  import Logo from "$lib/ui/Logo.svelte";
  import { menuLinks } from "./session/menuLinks";
  import type { GateReady } from "./Gate.svelte";

  let { account, training, session, signOut, children }: GateReady & { children: Snippet } =
    $props();

  // The gate remounts this component for each connection, so these are fixed for its lifetime.
  function build() {
    const error = writable("");
    const api = createApi(account);
    const ai = createAiAvailability(api);
    const sw = createServiceWorkerUpdates(() => account.assertActive());
    const drafts = accountDrafts(account.id);
    const ctx: AppContext = {
      training,
      account,
      session,
      api,
      run: createRun(account, error),
      error,
      aiAvailable: ai.aiAvailable,
      updateReady: sw.updateReady,
      applyUpdate: () => void sw.applyUpdate().catch(() => {}),
      drafts,
      jobs: createJobs({
        training,
        api,
        drafts,
        aiAvailable: ai.aiAvailable,
        accountId: account.id,
        signal: account.signal,
        here: () => appRoute(page.url.pathname),
        navigate: (path) => goto(appPath(path)),
      }),
      signOut,
    };
    return { ctx, ai, sw };
  }
  const { ctx, ai, sw } = build();
  const error = ctx.error;
  setAppContext(ctx);

  // A screen's error belongs to that screen: clear it when the path changes. Query-only changes
  // (such as moving between sets or days) keep it, and so does an error not tied to a screen.
  let errorPath: string | null = null;
  const stopErrorPath = error.subscribe((message) => {
    if (message && errorPath !== "*") errorPath = page.url.pathname;
    if (!message) errorPath = null;
  });
  afterNavigate(({ to }) => {
    if (errorPath && errorPath !== "*" && to?.url.pathname !== errorPath) error.set("");
  });

  onMount(() => {
    const stopAi = ai.start();
    const stopSw = sw.start();
    ctx.jobs.restore().catch((e) => {
      if (account.signal.aborted) return;
      errorPath = "*";
      error.set(`Could not open saved AI jobs: ${e instanceof Error ? e.message : e}`);
    });
    return () => {
      stopErrorPath();
      stopAi();
      stopSw();
      ctx.jobs.dispose();
    };
  });
</script>

<header class="bar">
  <a class="brand" href={appPath("/")} aria-label="Strength Guru home"><Logo size={24} wordmark /></a>
  <nav aria-label="Main">
    {#each menuLinks as link (link.href)}<a href={appPath(link.href)}>{link.label}</a>{/each}
  </nav>
</header>

{#if $error}
  <div class="error" role="alert">
    <span>{$error}</span>
    <button type="button" onclick={() => error.set("")} aria-label="Dismiss error">&times;</button>
  </div>
{/if}

<div class="column">{@render children()}</div>

<style>
  .bar {
    display: none;
  }
  .column {
    max-width: 640px;
    margin: 0 auto;
  }
  @media (min-width: 720px) {
    .bar {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 10px 24px;
      border-bottom: 1.5px solid var(--ink);
    }
    .brand {
      color: var(--ink);
      text-decoration: none;
    }
    nav {
      display: flex;
      gap: 20px;
    }
    nav a {
      font-family: var(--cond);
      font-weight: 600;
      font-size: 16px;
      text-transform: uppercase;
      letter-spacing: 0.04em;
      color: var(--ink);
      text-decoration: none;
    }
    nav a:hover {
      text-decoration: underline;
    }
  }
  .error {
    position: sticky;
    top: 0;
    z-index: 10;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    max-width: 640px;
    margin: 0 auto;
    padding: 10px 16px;
    background: var(--tint);
    border-left: 4px solid var(--ink);
    font-weight: 500;
  }
  .error button {
    min-width: 44px;
    min-height: 44px;
    background: transparent;
    border: 0;
    color: var(--ink);
    font-size: 24px;
    cursor: pointer;
  }
</style>
