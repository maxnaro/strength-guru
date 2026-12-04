<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { getAppContext } from "$lib/app/context";
  import { ReplicaEditor } from "$lib/domain/plan-adapters";
  import { truth, type Row } from "$lib/domain/training";
  import PlanEditor from "$lib/screens/plan/PlanEditor.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";

  const { training } = getAppContext();

  const active = (): Row | undefined =>
    ($training.tables.mesocycles || []).find((m: Row) => truth(m.is_active));
  const id = $derived(active()?.id as string | undefined);
  // One editor per active plan; it reads the latest tables and plan row on every call.
  const editor = $derived(
    id
      ? new ReplicaEditor(
          () => $training.tables,
          () => active() ?? { id, num_weeks: 0 },
          (type, payload) => training.command(type, payload as Row),
        )
      : null,
  );
</script>

{#if editor}
  {#key id}<PlanEditor {editor} mode="edit" />{/key}
{:else}
  <main>
    <ScreenHeader back="/" title="Edit plan" />
    <p class="empty">There is no active plan. Choose one in <a href={appPath("/plans")}>Plans</a>.</p>
  </main>
{/if}

<style>
  .empty {
    padding: 0 14px;
    color: var(--dim);
  }
  a {
    color: var(--ink);
  }
</style>
