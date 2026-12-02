<script lang="ts">
  import { untrack } from "svelte";
  import { getAppContext } from "$lib/app/context";
  import type { PlanEditor, ProgressionSet } from "$lib/domain/plan-adapters";
  import { laterTargetWeeks, type PlanExercise } from "$lib/domain/plan-model";
  import { days, type Row } from "$lib/domain/training";
  import Button from "$lib/ui/Button.svelte";
  import Confirm from "$lib/ui/Confirm.svelte";
  import NameDialog from "$lib/ui/NameDialog.svelte";
  import ScreenHeader from "$lib/ui/ScreenHeader.svelte";
  import WarnBar from "$lib/ui/WarnBar.svelte";
  import type { Target } from "./cells";
  import DaySwitcher, { dayName } from "./DaySwitcher.svelte";
  import ExerciseDialog from "./ExerciseDialog.svelte";
  import ExerciseRow from "./ExerciseRow.svelte";
  import MuscleCheck from "./MuscleCheck.svelte";
  import PickDialog from "./PickDialog.svelte";
  import PlanSection from "./PlanSection.svelte";
  import Warnings from "./Warnings.svelte";

  let {
    editor,
    mode,
    warnings = [],
    onstart,
    ondiscard,
    onfix,
    fixLocked = false,
    notice,
  }: {
    editor: PlanEditor;
    mode: "review" | "edit";
    warnings?: Row[];
    onstart?: () => void;
    ondiscard?: () => void;
    onfix?: (warnings: Row[]) => void;
    fixLocked?: boolean;
    /** A review-only notice above the warnings, such as a result from a restored dataset. */
    notice?: string;
  } = $props();

  const { training, run } = getAppContext();

  // Bumped after every action so the draft view re-reads; replica views also follow the tables.
  let version = $state(0);
  const view = $derived.by(() => {
    void version;
    void $training.tables;
    return editor.view();
  });
  const replica = $derived(editor.kind === "replica");
  const library = $derived<Row[]>($training.tables.exercises || []);

  let day = $state(untrack(() => view.days.find((d) => d.exercises.length)?.dayIdx ?? 0));
  const current = $derived(view.days.find((d) => d.dayIdx === day) ?? view.days[0]);
  let openRow = $state<string | null>(null);

  const meta = $derived.by(() => {
    const active = view.days.filter((d) => d.exercises.length);
    const count = active.reduce((n, d) => n + d.exercises.length, 0);
    const parts = [
      `${view.numWeeks} week${view.numWeeks === 1 ? "" : "s"}`,
      `${active.length} day${active.length === 1 ? "" : "s"}`,
      `${count} exercise${count === 1 ? "" : "s"}`,
    ];
    if (view.deloadWeeks.length) parts.push(`${view.deloadWeeks.map((w) => `W${w + 1}`).join(", ")} deload`);
    return parts.join(" · ");
  });

  // Program commands need the server and an empty outbox; say why up front instead of
  // letting the request fail with a network error.
  function guard() {
    if (!replica) return;
    if ($training.pending > 0) throw new Error("Resolve pending workout changes before editing programs.");
    if (!$training.connected) throw new Error("Reconnect to edit the plan. Plan changes are saved on the server.");
  }

  // Edits run one at a time: a program command waits for the server, and a second one
  // sent meanwhile would see the first in the outbox.
  let chain: Promise<unknown> = Promise.resolve();
  function act(fn: () => Promise<unknown>): Promise<boolean> {
    const next = chain.then(() => run(() => (guard(), fn()))).finally(() => version++);
    chain = next;
    return next;
  }

  type Ask = { title: string; message: string; label: string; action: () => void };
  let ask = $state<Ask | null>(null);
  let naming = $state<"plan" | "day" | null>(null);
  let picking = $state<"swap" | "duplicate" | null>(null);
  let choosing = $state<{ swap?: PlanExercise } | null>(null);

  const weekList = (ws: number[]) =>
    `week${ws.length === 1 ? "" : "s"} ${ws.map((w) => w + 1).join(", ")}`;
  function overwrite(weeks: number[], message: (weeks: string) => string, action: () => void) {
    if (mode !== "edit" || !weeks.length) return action();
    ask = { title: "Overwrite week overrides?", message: message(weekList(weeks)), label: "Overwrite", action };
  }
  // Day-list edits rewrite the day's exercise list in every week.
  const listEdit = (fn: () => Promise<unknown>) =>
    overwrite(
      editor.customListWeeks?.(day) ?? [],
      (ws) => `Changing this day's exercises replaces its custom exercise lists in ${ws}.`,
      () => void act(fn),
    );

  // The open row is tracked by exercise key; the index only keeps {#each} keys unique.
  const rowId = (e: PlanExercise) => `${day}:${e.key}`;
  const rowKey = (e: PlanExercise, i: number) => `${rowId(e)}:${i}`;
  const setTarget = (e: PlanExercise, w: number, t: Target) =>
    act(() => editor.setTarget(day, e.key, w, t.reps, t.rir, "week"));
  const fill = (e: PlanExercise, from: number) =>
    overwrite(
      laterTargetWeeks(e, from, view.numWeeks),
      (ws) => `Filling down from week ${from + 1} replaces the targets set for ${ws}.`,
      () => void act(() => editor.fillDown(day, e.key, from)),
    );
  const progress = (e: PlanExercise, sets: ProgressionSet[]) =>
    void act(() => editor.applyProgression(day, e.key, sets));
  const move = (e: PlanExercise, i: number, by: -1 | 1) =>
    listEdit(async () => {
      const wasOpen = openRow === rowId(e);
      await editor.moveExercise(day, e.key, i + by);
      // Draft keys follow the index, so find the moved exercise at its new place.
      const moved = editor.view().days.find((d) => d.dayIdx === day)?.exercises[i + by];
      if (wasOpen && moved) openRow = rowId(moved);
    });
  function remove(e: PlanExercise) {
    const weeks = mode === "edit" ? (editor.customListWeeks?.(day) ?? []) : [];
    if (weeks.length) return listEdit(() => editor.removeExercise(day, e.key));
    ask = {
      title: "Remove exercise?",
      message: `Remove ${e.name} and its targets from ${dayName(current)}?`,
      label: "Remove exercise",
      action: () => void act(() => editor.removeExercise(day, e.key)),
    };
  }

  function chooseExercise(picked: { name: string; group: string }) {
    const swap = choosing?.swap;
    choosing = null;
    if (!swap) return listEdit(() => editor.addExercise(day, picked));
    listEdit(async () => {
      const found = await training.command("findOrCreateExerciseByName", picked);
      await editor.swapExerciseAllWeeks?.(day, swap.key, found);
    });
  }

  const others = $derived(view.days.filter((d) => d.dayIdx !== day));
  const empty = $derived(others.filter((d) => !d.exercises.length));
  const pickOptions = $derived(
    (picking === "duplicate" ? empty : others).map((d) => ({ value: String(d.dayIdx), label: dayName(d) })),
  );
  function pick(value: string) {
    const to = Number(value);
    const kind = picking;
    picking = null;
    void act(() => (kind === "swap" ? editor.swapDays(day, to) : editor.duplicateDay(day, to)));
  }
  function rename(name: string) {
    const kind = naming;
    naming = null;
    void act(() => (kind === "plan" ? editor.rename(name) : editor.renameDay(day, name)));
  }
  function clearDay() {
    ask = {
      title: "Clear day?",
      message: "Exercises and targets for this day will be removed across all weeks.",
      label: "Clear day",
      action: () => void act(() => editor.clearDay(day)),
    };
  }
  function resetDay() {
    ask = {
      title: "Reset program day?",
      message: "Remove this day’s base program and split label?",
      label: "Reset day",
      action: () => void act(() => editor.resetDay(day)),
    };
  }
  function setWeeks(n: number, input: HTMLInputElement) {
    if (!Number.isInteger(n) || n < 1 || n > 52) {
      input.value = String(view.numWeeks);
      return;
    }
    void act(() => editor.setNumWeeks(n)).then(() => (input.value = String(view.numWeeks)));
  }
  function deleteWeek(w: number) {
    ask = {
      title: `Delete week ${w + 1}?`,
      message: `Week ${w + 1} and its targets will be removed; later weeks move up.`,
      label: "Delete week",
      action: () => void act(() => editor.deleteWeek(w)),
    };
  }
  function confirmed() {
    const a = ask;
    ask = null;
    a?.action();
  }
</script>

<main class:review={mode === "review"}>
  <ScreenHeader back={mode === "review" ? "/new" : "/"} title={mode === "review" ? "Review plan" : "Edit plan"}>
    {#snippet right()}
      <Button variant="secondary" label="Rename plan" onclick={() => (naming = "plan")}>Rename</Button>
    {/snippet}
  </ScreenHeader>

  <div class="title">
    <h2 class="name">{view.name || "Untitled plan"}</h2>
    <p class="meta">{meta}</p>
  </div>

  <MuscleCheck {view} weekIdx={view.currentWeek ?? 0} />
  {#if mode === "review"}
    {#if notice}<div class="notice"><WarnBar>{notice}</WarnBar></div>{/if}
    <Warnings {warnings} {onfix} {fixLocked} />
  {/if}
  <PlanSection
    {view}
    {replica}
    onweeks={setWeeks}
    oncurrent={(w) => void act(() => editor.setCurrentWeek?.(w) ?? Promise.resolve())}
    ondeload={(w) => void act(() => editor.toggleDeload(w))}
    ondelete={deleteWeek}
  />

  <DaySwitcher all={view.days} bind:day />
  <div class="day-actions">
    <Button variant="secondary" onclick={() => (naming = "day")}>Rename day</Button>
    <Button variant="secondary" disabled={!others.length} onclick={() => (picking = "swap")}>Swap days…</Button>
    <Button variant="secondary" disabled={!empty.length} onclick={() => (picking = "duplicate")}>Duplicate day…</Button>
    <Button variant="secondary" disabled={!current?.exercises.length} onclick={clearDay}>Clear day</Button>
    <Button variant="secondary" onclick={resetDay}>Reset day</Button>
  </div>

  <ul class="exercises" aria-label="Exercises">
    {#each current?.exercises ?? [] as e, i (rowKey(e, i))}
      {@const id = rowId(e)}
      <ExerciseRow
        exercise={e}
        numWeeks={view.numWeeks}
        deloads={view.deloadWeeks}
        open={openRow === id}
        first={i === 0}
        last={i === (current?.exercises.length ?? 0) - 1}
        {replica}
        ontoggle={() => (openRow = openRow === id ? null : id)}
        onset={(w, t) => setTarget(e, w, t)}
        onfill={(from) => fill(e, from)}
        onprogress={(sets) => progress(e, sets)}
        onmove={(by) => move(e, i, by)}
        onremove={() => remove(e)}
        onswap={() => (choosing = { swap: e })}
      />
    {:else}
      <li class="rest">Rest day</li>
    {/each}
  </ul>
  <div class="add">
    <Button variant="secondary" onclick={() => (choosing = {})}>+ Exercise</Button>
  </div>

  {#if mode === "review"}
    <div class="bottom">
      <Button variant="secondary" onclick={ondiscard}>Discard</Button>
      <div class="start"><Button onclick={onstart}>Start plan</Button></div>
    </div>
  {/if}
</main>

<NameDialog
  open={naming !== null}
  title={naming === "plan" ? "Rename plan" : "Rename day"}
  value={naming === "plan" ? view.name : current && current.label !== days[current.dayIdx] ? current.label : ""}
  onsave={rename}
  oncancel={() => (naming = null)}
/>
<PickDialog
  open={picking !== null}
  title={current ? `${picking === "swap" ? "Swap" : "Duplicate"} ${dayName(current).split(" · ")[0]} ${picking === "swap" ? "with" : "to"}` : ""}
  label="Day"
  options={pickOptions}
  confirmLabel={picking === "swap" ? "Swap" : "Duplicate"}
  onpick={pick}
  oncancel={() => (picking = null)}
/>
<ExerciseDialog
  open={choosing !== null}
  title={choosing?.swap ? "Swap in all weeks" : "Add exercise"}
  confirmLabel={choosing?.swap ? "Swap" : "Add"}
  {library}
  group={choosing?.swap?.group}
  onsave={chooseExercise}
  oncancel={() => (choosing = null)}
/>
<Confirm
  open={ask !== null}
  title={ask?.title ?? ""}
  message={ask?.message ?? ""}
  confirmLabel={ask?.label ?? ""}
  onconfirm={confirmed}
  oncancel={() => (ask = null)}
/>

<style>
  .notice {
    margin: 10px 14px 0;
  }
  main.review {
    padding-bottom: 88px;
  }
  .title {
    padding: 14px 14px 10px;
    border-bottom: 1px solid var(--rule);
  }
  .name {
    font-size: 24px;
    overflow-wrap: anywhere;
  }
  .meta {
    margin: 4px 0 0;
    color: var(--dim);
  }
  .day-actions,
  .add {
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
    padding: 12px 14px;
  }
  .day-actions {
    border-bottom: 1px solid var(--rule);
  }
  .exercises {
    margin: 0;
    padding: 0;
    list-style: none;
  }
  .rest {
    padding: 14px;
    color: var(--dim);
    border-bottom: 1px solid var(--rule);
  }
  .bottom {
    position: fixed;
    right: 0;
    bottom: 0;
    left: 0;
    display: flex;
    align-items: center;
    gap: 12px;
    max-width: 640px;
    margin: 0 auto;
    padding: 12px 14px calc(12px + env(safe-area-inset-bottom));
    background: var(--paper);
    border-top: 1.5px solid var(--ink);
  }
  .start {
    flex: 1;
  }
</style>
