<script lang="ts">
  import { appPath } from "$lib/app/paths";
  import { goto } from "$app/navigation";
  import { getAppContext } from "$lib/app/context";
  import { LOCKED, jobPage, type JobState } from "$lib/app/jobs";
  import { fromReplica } from "$lib/domain/plan-model";
  import { truth, type Row } from "$lib/domain/training";
  import Button from "$lib/ui/Button.svelte";
  import LinkRow from "$lib/ui/LinkRow.svelte";
  import NameDialog from "$lib/ui/NameDialog.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";

  const { training, jobs, run, aiAvailable } = getAppContext();
  const job = jobs.state;
  const uid = $props.id();

  const plans = $derived<Row[]>($training.tables?.mesocycles || []);
  const active = $derived(plans.find((m) => truth(m.is_active)));
  const meta = $derived.by(() => {
    if (!active) return "";
    const view = fromReplica($training.tables, active);
    const days = view.days.filter((d) => d.exercises.length);
    const count = days.reduce((n, d) => n + d.exercises.length, 0);
    const s = (n: number, w: string) => `${n} ${w}${n === 1 ? "" : "s"}`;
    return [s(view.numWeeks, "week"), s(days.length, "day"), s(count, "exercise")].join(" · ");
  });

  /** The top row for an unfinished AI job: running, failed, or finished but not yet reviewed. */
  function resumeRow(s: JobState) {
    if (s.status === "review" && s.review)
      return { label: "Ready to review", detail: s.review.name, href: "/plan/review" };
    if (s.status === "failed") return { label: "AI job stopped", detail: "Retry or cancel", href: jobPage(s.kind) };
    if (s.status === "sending" || s.status === "running")
      return { label: "Plan being built…", detail: s.progress, href: jobPage(s.kind) };
    return null;
  }
  const resume = $derived(resumeRow($job));

  let naming = $state<"duplicate" | "blank" | null>(null);
  let busy = $state(false);

  async function save(name: string) {
    const action = naming;
    naming = null;
    if (!action) return;
    busy = true;
    const before = new Set(plans.map((m) => m.id));
    const source = active;
    // Program commands need a connection and an empty outbox; run shows why one failed.
    const ok = await run(async () => {
      const result =
        action === "duplicate"
          ? await training.command("duplicateMeso", { id: source!.id, name, newName: name })
          : await training.command("createMeso", { name });
      // duplicateMeso returns no row today, so fall back to the plan that just appeared.
      const id: string | undefined =
        result?.id ?? ($training.tables.mesocycles || []).find((m: Row) => !before.has(m.id))?.id;
      if (!id) throw new Error(`“${name}” was saved. Open Plans to make it active.`);
      await training.command("activateMeso", { id });
    });
    busy = false;
    if (ok) await goto(appPath("/plan"));
  }
</script>

<main>
  <ScreenHeader back="/" title="New plan" />

  {#if resume}
    <div class="resume"><LinkRow href={resume.href} label={resume.label} detail={resume.detail} /></div>
  {/if}

  {#if active}
    <section class="current" aria-labelledby="{uid}-current">
      <p class="eyebrow" id="{uid}-current">Current plan</p>
      <h2>{active.name}</h2>
      <p class="meta">{meta}</p>
      <Button disabled={busy} onclick={() => (naming = "duplicate")}>Duplicate</Button>
    </section>
  {/if}

  <section aria-labelledby="{uid}-fresh">
    <p class="eyebrow" id="{uid}-fresh">{active ? "Or start fresh" : "Start fresh"}</p>
    <div class="rows">
      <LinkRow
        href="/new/describe"
        label="Describe it"
        detail="AI writes it from a sentence"
        disabled={!$aiAvailable}
        describedby={$aiAvailable ? undefined : `${uid}-lock`}
      />
      <LinkRow
        href="/new/import"
        label="Import"
        detail="CSV or another app's export"
        disabled={!$aiAvailable}
        describedby={$aiAvailable ? undefined : `${uid}-lock`}
      />
      <LinkRow label="Blank" detail="Build it by hand" disabled={busy} onclick={() => (naming = "blank")} />
    </div>
    {#if !$aiAvailable}<p class="lock" id="{uid}-lock" role="status">{LOCKED}</p>{/if}
  </section>
</main>

<NameDialog
  open={naming !== null}
  title={naming === "duplicate" ? "Duplicate plan" : "New plan"}
  value={naming === "duplicate" && active ? `${active.name} copy` : ""}
  onsave={save}
  oncancel={() => (naming = null)}
/>

<style>
  .resume {
    border-bottom: 1.5px solid var(--ink);
  }
  .current {
    padding: 14px;
  }
  .eyebrow {
    margin: 0;
    padding: 18px 14px 6px;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 500;
    font-size: 13px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
  }
  .current .eyebrow {
    padding: 4px 0 4px;
  }
  h2 {
    margin: 0;
    font-family: var(--cond);
    font-weight: 600;
    font-size: 24px;
    text-transform: uppercase;
    overflow-wrap: anywhere;
  }
  .meta {
    margin: 2px 0 14px;
    color: var(--dim);
  }
  .rows {
    border-top: 1.5px solid var(--ink);
  }
  .lock {
    margin: 0;
    padding: 12px 14px;
    color: var(--dim);
  }
</style>
