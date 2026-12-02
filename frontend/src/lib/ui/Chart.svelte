<script lang="ts">
  import type { Point } from "$lib/domain/history";

  let {
    points,
    kind,
    height,
    label,
    unit = "",
  }: {
    points: Point[];
    kind: "line" | "step" | "bar" | "spark";
    height: number;
    /** Names the one series; used for the accessible summary. */
    label: string;
    unit?: string;
  } = $props();

  let box = $state(0);
  const W = $derived(box || 300);
  const spark = $derived(kind === "spark");
  const bars = $derived(kind === "bar");
  const L = $derived(spark ? 6 : 40);
  const R = $derived(spark ? 6 : 10);
  const T = $derived(spark ? 6 : 10);
  const B = $derived(spark ? 6 : 20);
  const pw = $derived(Math.max(1, W - L - R));
  const ph = $derived(Math.max(1, height - T - B));

  const ys = $derived(points.map((p) => p.y));
  const dMax = $derived.by(() => {
    const m = Math.max(...ys);
    return bars ? (m > 0 ? m : 1) : m === Math.min(...ys) ? m + 1 : m;
  });
  const dMin = $derived.by(() => {
    if (bars) return 0;
    const m = Math.min(...ys);
    return m === Math.max(...ys) ? m - 1 : m;
  });
  const yAt = (v: number) => T + ph - ((v - dMin) / (dMax - dMin)) * ph;
  const ticks = $derived([dMin, (dMin + dMax) / 2, dMax]);

  const t0 = $derived(points[0]?.x.getTime() ?? 0);
  const t1 = $derived(points[points.length - 1]?.x.getTime() ?? 0);
  const slot = $derived(pw / Math.max(1, points.length));
  const xs = $derived(
    points.map((p, i) => {
      if (bars) return L + slot * (i + 0.5);
      if (points.length === 1) return L + pw / 2;
      return L + ((p.x.getTime() - t0) / (t1 - t0 || 1)) * pw;
    }),
  );
  const barW = $derived(Math.max(2, Math.min(28, slot * 0.7)));

  const path = $derived.by(() => {
    if (kind === "bar" || !points.length) return "";
    let d = `M${xs[0]},${yAt(points[0].y)}`;
    for (let i = 1; i < points.length; i++)
      d += kind === "step" ? `H${xs[i]}V${yAt(points[i].y)}` : `L${xs[i]},${yAt(points[i].y)}`;
    return d;
  });

  function num(v: number) {
    const a = Math.abs(v);
    if (a >= 10000) return `${(v / 1000).toFixed(1).replace(/\.0$/, "")}k`;
    return String(Math.round(v * (a < 100 ? 10 : 1)) / (a < 100 ? 10 : 1));
  }
  const val = (v: number) => `${num(v)}${unit ? ` ${unit}` : ""}`;
  const short = (d: Date) => d.toLocaleDateString(undefined, { day: "numeric", month: "short" });
  const long = (d: Date) =>
    d.toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" });
  const last = $derived(points[points.length - 1]);
  const summary = $derived(
    points.length
      ? `${label} from ${long(points[0].x)} to ${long(last.x)}, now ${val(last.y)}`
      : "",
  );

  let active = $state<number | null>(null);
  const tip = $derived(
    active !== null && points[active]
      ? `${long(points[active].x)} · ${val(points[active].y)}${points[active].deload ? " · deload" : ""}`
      : "",
  );

  function nearest(clientX: number, el: SVGElement) {
    const x = clientX - el.getBoundingClientRect().left;
    let best = 0;
    for (let i = 1; i < xs.length; i++) if (Math.abs(xs[i] - x) < Math.abs(xs[best] - x)) best = i;
    return best;
  }
  function onpointer(e: PointerEvent) {
    if (!spark && points.length) active = nearest(e.clientX, e.currentTarget as SVGElement);
  }
  function onkeydown(e: KeyboardEvent) {
    if (spark || !points.length) return;
    const n = points.length;
    const at = active ?? n;
    let j: number;
    if (e.key === "ArrowLeft") j = Math.max(0, at - 1);
    else if (e.key === "ArrowRight") j = Math.min(n - 1, active === null ? n - 1 : at + 1);
    else if (e.key === "Home") j = 0;
    else if (e.key === "End") j = n - 1;
    else if (e.key === "Escape") {
      active = null;
      return;
    } else return;
    e.preventDefault();
    active = j;
  }
  const align = $derived(
    active === null ? "-50%" : xs[active] < W * 0.2 ? "0" : xs[active] > W * 0.8 ? "-100%" : "-50%",
  );
</script>

<div class="chart" bind:clientWidth={box} style:height="{height}px">
  {#if points.length === 0}
    {#if !spark}<p class="empty">No data in range</p>{/if}
  {:else}
    <!-- The svg is a deliberate keyboard target (arrow keys move the focused point); its value is announced through the aria-live mirror. -->
    <!-- svelte-ignore a11y_no_noninteractive_tabindex, a11y_no_noninteractive_element_interactions -->
    <svg
      width={W}
      {height}
      viewBox="0 0 {W} {height}"
      role="img"
      aria-label={summary}
      tabindex={spark ? undefined : 0}
      onpointerdown={onpointer}
      onpointermove={onpointer}
      onpointerleave={(e) => e.pointerType === "mouse" && (active = null)}
      onblur={() => (active = null)}
      {onkeydown}
    >
      {#if !spark}
        {#each ticks as t, i (i)}
          <line class="grid" x1={L} x2={W - R} y1={yAt(t)} y2={yAt(t)} />
          <text class="axis" x={L - 6} y={yAt(t)} text-anchor="end" dominant-baseline="middle">{num(t)}</text>
        {/each}
        <text class="axis" x={L} y={height - 4} text-anchor="start">{short(points[0].x)}</text>
        {#if points.length > 1}
          <text class="axis" x={W - R} y={height - 4} text-anchor="end">{short(last.x)}</text>
        {/if}
      {/if}

      {#if active !== null}
        <line class="guide" x1={xs[active]} x2={xs[active]} y1={T} y2={T + ph} />
      {/if}

      {#if bars}
        {#each points as p, i (i)}
          <rect
            class="bar"
            class:pale={p.deload}
            class:on={active === i}
            x={xs[i] - barW / 2}
            y={yAt(p.y)}
            width={barW}
            height={Math.max(1, T + ph - yAt(p.y))}
          />
        {/each}
      {:else}
        <path class="line" d={path} />
        {#each points as p, i (i)}
          {#if p.deload && i !== points.length - 1}
            <rect class="dl" x={xs[i] - 3} y={yAt(p.y) - 3} width="6" height="6" />
          {/if}
        {/each}
        <rect class="mark" x={xs[points.length - 1] - 4} y={yAt(last.y) - 4} width="8" height="8" />
        {#if active !== null && active !== points.length - 1}
          <rect class="mark hov" x={xs[active] - 4} y={yAt(points[active].y) - 4} width="8" height="8" />
        {/if}
      {/if}
    </svg>
    {#if tip}
      <div class="tip" style:left="{xs[active!]}px" style:transform="translateX({align})">{tip}</div>
    {/if}
    {#if !spark}<div class="sr" aria-live="polite">{tip}</div>{/if}
  {/if}
</div>

<style>
  .chart {
    position: relative;
    width: 100%;
  }
  svg {
    display: block;
    touch-action: pan-y;
    overflow: visible;
  }
  svg:focus-visible {
    outline: 2px solid var(--ink);
    outline-offset: 2px;
  }
  .grid {
    stroke: var(--rule);
    stroke-width: 1;
  }
  .guide {
    stroke: var(--dim);
    stroke-width: 1;
  }
  .axis {
    fill: var(--dim);
    font-family: var(--cond);
    font-weight: 500;
    font-size: 12px;
  }
  .line {
    fill: none;
    stroke: var(--ink);
    stroke-width: 2;
    stroke-linejoin: miter;
  }
  .mark {
    fill: var(--ink);
  }
  .mark.hov {
    fill: var(--paper);
    stroke: var(--ink);
    stroke-width: 2;
  }
  .dl {
    fill: var(--rule);
    stroke: var(--dim);
    stroke-width: 1;
  }
  .bar {
    fill: var(--ink);
  }
  .bar.pale {
    fill: var(--rule);
    stroke: var(--dim);
    stroke-width: 1;
  }
  .bar.on {
    stroke: var(--ink);
    stroke-width: 2;
  }
  .tip {
    position: absolute;
    top: 0;
    padding: 3px 8px;
    background: var(--ink);
    color: var(--paper);
    font-family: var(--cond);
    font-weight: 600;
    font-size: 14px;
    white-space: nowrap;
    outline: 2px solid var(--paper);
    pointer-events: none;
    z-index: 1;
  }
  .empty {
    margin: 0;
    padding: 16px 0;
    color: var(--dim);
  }
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    white-space: nowrap;
  }
</style>
