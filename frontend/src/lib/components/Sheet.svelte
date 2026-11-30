<script lang="ts">
  import Icon from "./Icon.svelte";
  import { onMount } from "svelte";
  export let title = "";
  export let close: () => void;
  export let wide = false;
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
    <div class="handle"></div>
    <header>
      <h2>{title}</h2>
      <button class="icon" aria-label="Close dialog" on:click={close}><Icon name="close" size={18} /></button>
    </header>
    <slot />
  </section>
</dialog>

<style>
  dialog {
    border: 1px solid var(--border);
    border-radius: 16px 16px 0 0;
  }
  .sheet {
    min-height: 180px;
  }
  .sheet > header button {
    width: 44px;
    height: 44px;
  }
  @media (min-width: 1024px) {
    dialog {
      inset: 0 0 0 auto;
      margin: 0;
      height: 100dvh;
      max-height: 100dvh;
      border-radius: 0;
      border-width: 0 0 0 1px;
    }
    .sheet {
      min-height: 100%;
      padding: 24px;
    }
    .handle {
      display: none;
    }
  }
</style>
