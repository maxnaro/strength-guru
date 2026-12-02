<script lang="ts">
  import { groupName, groups, title as titleCase, type Row } from "$lib/domain/training";
  import Button from "$lib/ui/Button.svelte";

  let {
    open,
    title,
    confirmLabel,
    library,
    group: initialGroup = "chest",
    onsave,
    oncancel,
  }: {
    open: boolean;
    title: string;
    confirmLabel: string;
    /** Exercise library rows offered as suggestions; a new name creates a custom exercise. */
    library: Row[];
    group?: string;
    onsave: (exercise: { name: string; group: string }) => void;
    oncancel: () => void;
  } = $props();
  const uid = $props.id();

  let dlg: HTMLDialogElement | undefined = $state();
  let name = $state("");
  let group = $state("chest");
  const choices = groups.filter((g) => g !== "rest");
  const names = $derived([...new Set(library.map((e) => String(e.name)))].sort());

  $effect(() => {
    if (!dlg) return;
    if (open && !dlg.open) {
      name = "";
      group = groupName(initialGroup);
      dlg.showModal();
    } else if (!open && dlg.open) dlg.close();
  });

  // Picking a library name also picks its muscle group.
  function named() {
    const hit = library.find((e) => String(e.name).toLowerCase() === name.trim().toLowerCase());
    if (hit) group = groupName(hit.group);
  }
  function submit(e: Event) {
    e.preventDefault();
    if (name.trim()) onsave({ name: name.trim(), group });
  }
</script>

<dialog bind:this={dlg} aria-labelledby="{uid}-title" oncancel={(e) => { e.preventDefault(); oncancel(); }}>
  <form onsubmit={submit}>
    <h2 id="{uid}-title">{title}</h2>
    <label>
      <span class="lbl">Exercise</span>
      <input list="{uid}-names" autocomplete="off" bind:value={name} onchange={named} />
    </label>
    <datalist id="{uid}-names">
      {#each names as n (n)}<option value={n}></option>{/each}
    </datalist>
    <label>
      <span class="lbl">Muscle group</span>
      <select bind:value={group}>
        {#each choices as g (g)}<option value={g}>{titleCase(g)}</option>{/each}
      </select>
    </label>
    <div class="actions">
      <Button variant="secondary" onclick={oncancel}>Cancel</Button>
      <Button type="submit" disabled={!name.trim()}>{confirmLabel}</Button>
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
    margin-bottom: 12px;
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
  input,
  select {
    width: 100%;
  }
  .actions {
    display: flex;
    flex-direction: column-reverse;
    gap: 10px;
    margin-top: 4px;
  }
</style>
