<script lang="ts">
  import Icon from "./Icon.svelte";
  import { onMount } from "svelte";
  export let title = "";
  export let close: () => void;
  export let wide = false;
  export let compact = false;
  let dialog: HTMLDialogElement;
  onMount(() => {
    const opener = document.activeElement;
    dialog.showModal();
    return () => {
      dialog.close();
      if (opener instanceof HTMLElement && opener.isConnected) {
        opener.focus({ preventScroll: true });
      }
    };
  });
</script>

<dialog
  bind:this={dialog}
  class:wide
  class:compact
  on:cancel={(e) => {
    e.preventDefault();
    close();
  }}
  on:click={(e) => {
    if (e.target === dialog) close();
  }}
  aria-label={title}
>
  <section class="sheet">
    <div class="handle" aria-hidden="true"></div>
    <header>
      <h2>{title}</h2>
      <button class="icon soft" aria-label="Close dialog" on:click={close}><Icon name="close" size={18} /></button>
    </header>
    <slot />
  </section>
</dialog>

<style>
  dialog {
    inset: auto 0 0;
    width: 100%;
    max-width: 100%;
    max-height: 92dvh;
    padding: 0;
    margin: 0;
    border: 0;
    border-top: 1px solid var(--border);
    border-radius: 16px 16px 0 0;
    background: var(--surface);
    color: var(--text);
    overflow: auto;
    overscroll-behavior: contain;
  }
  dialog::backdrop {
    background: rgb(0 0 0 / 35%);
  }
  .sheet {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    gap: 12px;
    align-content: start;
    padding: 10px 16px max(16px, env(safe-area-inset-bottom));
  }
  .handle {
    width: 36px;
    height: 4px;
    border-radius: 2px;
    margin-inline: auto;
    background: var(--border-strong);
  }
  .sheet > header {
    display: flex;
    gap: 12px;
    justify-content: space-between;
    align-items: center;
  }
  .sheet > header h2 {
    font-size: 20px;
  }
  .sheet > header button {
    flex: none;
    width: 44px;
    height: 44px;
    padding: 0;
  }
  .sheet :global(.segmented) {
    width: 100%;
  }
  .sheet :global(.segmented button) {
    flex: 1;
  }
  @media (min-width: 1024px) {
    dialog {
      inset: 0 0 0 auto;
      width: 560px;
      height: 100dvh;
      max-height: 100dvh;
      border-radius: 0;
      border: 0;
      border-left: 1px solid var(--border);
    }
    dialog.compact { width: 440px; }
    dialog.wide { width: 900px; }
    .sheet {
      min-height: 100%;
      padding: 24px;
    }
    .sheet > header button {
      width: 34px;
      height: 34px;
      min-height: 34px;
    }
    .handle {
      display: none;
    }
  }
</style>
