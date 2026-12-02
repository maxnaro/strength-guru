<script lang="ts">
  import Button from "$lib/ui/Button.svelte";

  type Option = { value: string; label: string };
  let {
    open,
    title,
    label,
    options,
    confirmLabel,
    onpick,
    oncancel,
  }: {
    open: boolean;
    title: string;
    label: string;
    options: Option[];
    confirmLabel: string;
    onpick: (value: string) => void;
    oncancel: () => void;
  } = $props();
  const uid = $props.id();

  let dlg: HTMLDialogElement | undefined = $state();
  let value = $state("");

  $effect(() => {
    if (!dlg) return;
    if (open && !dlg.open) {
      value = options[0]?.value ?? "";
      dlg.showModal();
    } else if (!open && dlg.open) dlg.close();
  });

  function submit(e: Event) {
    e.preventDefault();
    if (value) onpick(value);
  }
</script>

<dialog bind:this={dlg} aria-labelledby="{uid}-title" oncancel={(e) => { e.preventDefault(); oncancel(); }}>
  <form onsubmit={submit}>
    <h2 id="{uid}-title">{title}</h2>
    <label>
      <span class="lbl">{label}</span>
      <select bind:value>
        {#each options as o (o.value)}<option value={o.value}>{o.label}</option>{/each}
      </select>
    </label>
    <div class="actions">
      <Button variant="secondary" onclick={oncancel}>Cancel</Button>
      <Button type="submit" disabled={!value}>{confirmLabel}</Button>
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
  label {
    display: block;
  }
  .lbl {
    display: block;
    margin-bottom: 4px;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 13px;
    letter-spacing: 0.06em;
    text-transform: uppercase;
  }
  select {
    width: 100%;
  }
  .actions {
    display: flex;
    flex-direction: column-reverse;
    gap: 10px;
    margin-top: 16px;
  }
</style>
