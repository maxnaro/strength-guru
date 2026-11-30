<script lang="ts">
  import Icon from "./Icon.svelte";
  import { onMount, type Snippet } from "svelte";

  export let view: string;
  export let logHref: string;
  export let mesoHref: string;
  export let connected: boolean;
  export let pending: number;
  export let conflictCount: number;
  export let openSync: () => void;
  export let openAccount: () => void;
  export let inert = false;
  export let children: Snippet;

  const preferenceKey = "strength-guru-sidebar-collapsed";
  let collapsed = false;
  let drawerOpen = false;
  let drawer: HTMLDialogElement;
  let menuButton: HTMLButtonElement;
  let sidebarToggle: HTMLButtonElement;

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
  $: syncLabel = conflictCount
    ? `${conflictCount} changes need review`
    : pending
      ? `${pending} changes pending sync`
      : connected
        ? "Synced"
        : "Offline · saved on this device";

  onMount(() => {
    try {
      collapsed = localStorage.getItem(preferenceKey) === "true";
    } catch {
      // The sidebar can still be collapsed for this session.
    }
    const desktop = matchMedia("(min-width: 1024px)");
    const closeOnDesktop = () => {
      if (desktop.matches && drawerOpen) closeDrawer(sidebarToggle);
    };
    desktop.addEventListener("change", closeOnDesktop);
    return () => desktop.removeEventListener("change", closeOnDesktop);
  });

  function toggleSidebar() {
    collapsed = !collapsed;
    try {
      localStorage.setItem(preferenceKey, String(collapsed));
    } catch {
      // Keep the preference in memory until reload.
    }
  }

  function openDrawer() {
    drawer.showModal();
    drawerOpen = true;
  }

  function closeDrawer(focusTarget = menuButton) {
    drawer.close();
    drawerOpen = false;
    focusTarget.focus({ preventScroll: true });
  }
</script>

{#snippet brand()}
  <span class="brand">
    <Icon name="fitness_center" size={20} />
    <span>StrengthGuru</span>
  </span>
{/snippet}

{#snippet navigation(compact: boolean, dismiss?: () => void)}
  <nav class="shell-nav" aria-label="Main navigation">
    {#each destinations as { path, href, label, icon }}
      <a
        {href}
        class:current={view === path}
        aria-current={view === path ? "page" : undefined}
        title={compact ? label : undefined}
        on:click={dismiss}
      >
        <Icon name={icon} size={20} />
        <span>{label}</span>
      </a>
    {/each}
  </nav>
  <button
    class="shell-account"
    title={compact ? "Account" : undefined}
    on:click={() => {
      dismiss?.();
      openAccount();
    }}
  >
    <Icon name="person_outline" size={20} />
    <span>Account</span>
  </button>
{/snippet}

<div class="app-shell" class:collapsed {inert}>
  <a class="skip-link" href="#main">Skip to content</a>
  <aside class="sidebar">
    <div class="sidebar-header">
      {@render brand()}
      <button
        class="icon sidebar-toggle"
        aria-label={collapsed ? "Expand sidebar" : "Collapse sidebar"}
        aria-expanded={!collapsed}
        title={collapsed ? "Expand sidebar" : "Collapse sidebar"}
        bind:this={sidebarToggle}
        on:click={toggleSidebar}
      >
        <Icon name="side_navigation" size={19} />
      </button>
    </div>
    {@render navigation(collapsed)}
  </aside>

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
      <div class="mobile-brand">{@render brand()}</div>
      <button
        class="sync-banner"
        class:sync-attention={conflictCount > 0}
        title={syncLabel}
        on:click={openSync}
      >
        <Icon name={connected ? "cloud_done_outlined" : "cloud_off"} size={17} />
        <span>{syncLabel}</span>
      </button>
    </header>
    <main id="main" tabindex="-1">{@render children()}</main>
  </div>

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
      {@render navigation(false, () => closeDrawer())}
    </section>
  </dialog>
</div>
