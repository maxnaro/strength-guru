<script lang="ts">
  import Button from "./Button.svelte";
  import Field from "./Field.svelte";
  const uid = $props.id();
  let {
    open,
    title,
    value,
    onsave,
    oncancel,
  }: {
    open: boolean;
    title: string;
    value: string;
    onsave: (name: string) => void;
    oncancel: () => void;
  } = $props();

  let dlg: HTMLDialogElement | undefined = $state();
  let draft = $state("");
  const name = $derived(draft.trim());

  $effect(() => {
    if (!dlg) return;
    if (open && !dlg.open) {
      draft = value;
      dlg.showModal();
    } else if (!open && dlg.open) dlg.close();
  });

  function submit(e: Event) {
    e.preventDefault();
    if (name) onsave(name);
  }
</script>

<dialog bind:this={dlg} aria-labelledby="{uid}-title" oncancel={(e) => { e.preventDefault(); oncancel(); }}>
  <form onsubmit={submit}>
    <h2 id="{uid}-title">{title}</h2>
    <Field label="Name" bind:value={draft} />
    <div class="actions">
      <Button variant="secondary" onclick={oncancel}>Cancel</Button>
      <Button type="submit" disabled={!name}>Save</Button>
    </div>
  </form>
</dialog>

<style>
  dialog {
    width: min(360px, calc(100vw - 28px));
    padding: 16px;
    background: var(--paper);
    color: var(--ink);
    border: 1.5px solid var(--ink);
    box-shadow: 2px 2px 0 var(--ink);
  }
  dialog::backdrop {
    background: rgb(0 0 0 / 0.5);
  }
  h2 {
    margin: 0 0 12px;
  }
  .actions {
    display: flex;
    flex-direction: column-reverse;
    gap: 10px;
    margin-top: 16px;
  }
</style>
