<script lang="ts">
  import Button from "./Button.svelte";
  const uid = $props.id();
  let {
    open,
    title,
    message,
    confirmLabel,
    onconfirm,
    oncancel,
  }: {
    open: boolean;
    title: string;
    message: string;
    confirmLabel: string;
    onconfirm: () => void;
    oncancel: () => void;
  } = $props();

  let dlg: HTMLDialogElement | undefined = $state();

  $effect(() => {
    if (!dlg) return;
    if (open && !dlg.open) dlg.showModal();
    else if (!open && dlg.open) dlg.close();
  });
</script>

<dialog bind:this={dlg} aria-labelledby="{uid}-title" oncancel={(e) => { e.preventDefault(); oncancel(); }}>
  <h2 id="{uid}-title">{title}</h2>
  <p>{message}</p>
  <div class="actions">
    <Button variant="secondary" onclick={oncancel}>Cancel</Button>
    <Button onclick={onconfirm}>{confirmLabel}</Button>
  </div>
</dialog>

<style>
  dialog {
    width: min(360px, calc(100vw - 32px));
    padding: 16px;
    background: var(--paper);
    color: var(--ink);
    border: 1.5px solid var(--ink);
    box-shadow: 2px 2px 0 var(--ink);
  }
  dialog::backdrop {
    background: rgb(0 0 0 / 0.5);
  }
  p {
    margin: 8px 0 16px;
  }
  .actions {
    display: flex;
    flex-direction: column-reverse;
    gap: 10px;
  }
</style>
