<script lang="ts">
  import Icon from "./Icon.svelte";
  import { onMount, type Snippet } from "svelte";

  export let view: string;
  export let logHref: string;
  export let sessionOpen: boolean;
  export let mesoHref: string;
  export let connected: boolean;
  export let pending: number;
  export let conflictCount: number;
  export let openSync: () => void;
  export let openAccount: () => void;
  export let inert = false;
  export let children: Snippet;

  let drawerOpen = false;
  let drawer: HTMLDialogElement;
  let menuButton: HTMLButtonElement;
  let desktopNav: HTMLElement;

  $: destinations = [
    { path: "/today", href: "/today", label: "Today", icon: "calendar_today" },
    { path: "/meso", href: mesoHref, label: "Mesocycle", icon: "loop_outlined" },
    { path: "/log", href: logHref, label: "Log", icon: "fitness_center_outlined" },
    {
      path: "/generate",
      href: "/generate",
      label: "Generate",
      icon: "auto_awesome_outlined",
    },
    { path: "/import", href: "/import", label: "Import", icon: "system_update_alt" },
  ] as const;
  $: trainingLinks = [
    { path: "/today", href: "/today", label: "Today", icon: "calendar_today" },
    { path: "/meso", href: mesoHref, label: "Mesocycle", icon: "loop_outlined" },
    { path: "/log", href: logHref, label: "History", icon: "fitness_center_outlined" },
  ] as const;
  $: syncLabel = conflictCount
    ? `${conflictCount} changes need review`
    : pending
      ? `${pending} changes pending sync`
      : connected
        ? "Synced"
        : "Offline · saved on this device";

  onMount(() => {
    const desktop = matchMedia("(min-width: 1024px)");
    const closeOnDesktop = () => {
      if (desktop.matches && drawerOpen) {
        const activeLink = desktopNav.querySelector<HTMLAnchorElement>('a[aria-current="page"]');
        closeDrawer(activeLink ?? desktopNav.querySelector("a") ?? desktopNav);
      }
    };
    desktop.addEventListener("change", closeOnDesktop);
    return () => desktop.removeEventListener("change", closeOnDesktop);
  });

  function openDrawer() {
    drawer.showModal();
    drawerOpen = true;
  }

  function closeDrawer(focusTarget: HTMLElement = menuButton) {
    drawer.close();
    drawerOpen = false;
    focusTarget.focus({ preventScroll: true });
  }
</script>

{#snippet brand()}
  <span class="brand">
    <span class="brand-mark"><Icon name="fitness_center_outlined" size={18} /></span>
    <span>StrengthGuru</span>
  </span>
{/snippet}

{#snippet navigation(dismiss?: () => void)}
  <nav class="shell-nav" aria-label="Main navigation">
    {#each destinations as { path, href, label, icon }}
      <a
        {href}
        class:current={view === path}
        aria-current={view === path ? "page" : undefined}
        on:click={dismiss}
      >
        {#if dismiss}<Icon name={icon} size={20} />{/if}
        <span>{label}</span>
      </a>
    {/each}
  </nav>
{/snippet}

{#snippet account(dismiss?: () => void)}
  <button
    class="shell-account"
    on:click={() => {
      dismiss?.();
      openAccount();
    }}
  >
    <Icon name="person_outline" size={20} />
    <span>Account</span>
  </button>
{/snippet}

<div class="app-shell" {inert}>
  <a class="skip-link" href="#main">Skip to content</a>

  <div class="workspace">
    <header class="workspace-bar">
      <button
        class="icon mobile-menu"
        aria-label="Open navigation"
        aria-expanded={drawerOpen}
        aria-controls="mobile-navigation"
        bind:this={menuButton}
        on:click={openDrawer}
      >
        <Icon name="menu" size={22} />
      </button>
      {@render brand()}
      <div class="desktop-nav" bind:this={desktopNav}>
        {@render navigation()}
      </div>
      <button
        class="sync-banner"
        class:sync-attention={conflictCount > 0}
        title={syncLabel}
        on:click={openSync}
      >
        <Icon name={connected ? "cloud_done_outlined" : "cloud_off"} size={17} />
        <span>{syncLabel}</span>
      </button>
      <div class="desktop-account">{@render account()}</div>
    </header>
    <main id="main" tabindex="-1">{@render children()}</main>
  </div>

  <nav class="training-tabs" aria-label="Training shortcuts" inert={drawerOpen}>
    {#each trainingLinks as { path, href, label, icon }}
      <a {href} aria-current={view === path && !sessionOpen ? "page" : undefined}>
        <Icon name={icon} size={19} />
        <span>{label}</span>
      </a>
    {/each}
  </nav>

  <dialog
    class="nav-drawer"
    id="mobile-navigation"
    aria-label="Navigation"
    bind:this={drawer}
    on:cancel={(event) => {
      event.preventDefault();
      closeDrawer();
    }}
    on:click={(event) => {
      if (event.target === drawer) closeDrawer();
    }}
  >
    <section class="drawer-content">
      <header class="drawer-header">
        {@render brand()}
        <button class="icon" aria-label="Close navigation" on:click={() => closeDrawer()}>
          <Icon name="close" size={20} />
        </button>
      </header>
      {@render navigation(() => closeDrawer())}
      {@render account(() => closeDrawer())}
    </section>
  </dialog>
</div>
