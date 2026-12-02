<script lang="ts" module>
export const menuLinks = [
  { href: "/new", label: "New plan", detail: "Describe it, import it or start blank" },
  { href: "/plan", label: "Edit plan", detail: "Change the exercises and targets in your active plan" },
  { href: "/plans", label: "Plans", detail: "Switch between your plans" },
  { href: "/history", label: "History", detail: "See your progress for each exercise" },
  { href: "/settings", label: "Settings", detail: "Appearance, sync and your account" },
];
</script>

<script lang="ts">
  import Logo from "$lib/ui/Logo.svelte";

  let { open, onclose }: { open: boolean; onclose: () => void } = $props();

  let panel = $state<HTMLElement>();

  $effect(() => {
    if (!open) return;
    const previous = document.activeElement as HTMLElement | null;
    panel?.querySelector<HTMLElement>("a, button")?.focus();
    return () => previous?.focus?.();
  });

  function keydown(e: KeyboardEvent) {
    if (!open) return;
    if (e.key === "Escape") {
      e.preventDefault();
      onclose();
    } else if (e.key === "Tab" && panel) {
      const items = [...panel.querySelectorAll<HTMLElement>("a, button")];
      const first = items[0];
      const last = items[items.length - 1];
      if (e.shiftKey && document.activeElement === first) {
        e.preventDefault();
        last.focus();
      } else if (!e.shiftKey && document.activeElement === last) {
        e.preventDefault();
        first.focus();
      }
    }
  }
</script>

<svelte:window onkeydown={keydown} />

<div class="scrim" class:open onclick={onclose} aria-hidden="true"></div>
<nav
  bind:this={panel}
  class="panel"
  class:open
  aria-label="Menu"
  aria-hidden={!open}
  inert={!open}
>
  <div class="head">
    <Logo size={40} wordmark />
    <button class="close" type="button" onclick={onclose} aria-label="Close menu">&times;</button>
  </div>
  <ul>
    {#each menuLinks as link (link.href)}
      <li>
        <a href={link.href} onclick={onclose}>
          <span class="label">{link.label}</span>
          <span class="detail">{link.detail}</span>
        </a>
      </li>
    {/each}
  </ul>
</nav>

<style>
  .scrim {
    position: fixed;
    inset: 0;
    z-index: 20;
    background: rgb(0 0 0 / 0.4);
    opacity: 0;
    pointer-events: none;
    transition: opacity 0.2s;
  }
  .scrim.open {
    opacity: 1;
    pointer-events: auto;
  }
  .panel {
    position: fixed;
    top: 0;
    right: 0;
    bottom: 0;
    z-index: 21;
    width: min(86vw, 340px);
    overflow-y: auto;
    background: var(--ink);
    color: var(--paper);
    transform: translateX(100%);
    visibility: hidden;
    transition:
      transform 0.2s,
      visibility 0s 0.2s;
  }
  .panel.open {
    transform: none;
    visibility: visible;
    transition: transform 0.2s;
  }
  @media (prefers-reduced-motion: reduce) {
    .scrim,
    .panel,
    .panel.open {
      transition: none;
    }
  }
  .head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 16px;
  }
  .close {
    min-width: 44px;
    min-height: 44px;
    background: transparent;
    border: 0;
    color: inherit;
    font-size: 32px;
    line-height: 1;
    cursor: pointer;
  }
  ul {
    list-style: none;
    margin: 0;
    padding: 0;
  }
  li a {
    display: grid;
    gap: 2px;
    padding: 12px 16px;
    min-height: 56px;
    color: inherit;
    text-decoration: none;
    border-top: 1px solid color-mix(in srgb, var(--paper) 25%, transparent);
  }
  .label {
    font-family: var(--cond);
    font-weight: 600;
    font-size: 22px;
    text-transform: uppercase;
    letter-spacing: 0.04em;
  }
  .detail {
    font-size: 14px;
    opacity: 0.8;
  }
  :focus-visible {
    outline-color: var(--paper);
  }
</style>
