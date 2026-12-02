<script lang="ts">
  import type { Snippet } from "svelte";
  let {
    variant = "primary",
    type = "button",
    disabled = false,
    label,
    pressed,
    onclick,
    children,
  }: {
    variant?: "primary" | "secondary";
    type?: "button" | "submit" | "reset";
    disabled?: boolean;
    /** Accessible name when the visible text needs context; it must contain the visible text. */
    label?: string;
    /** Makes the button a toggle (aria-pressed); pressed toggles are filled ink. */
    pressed?: boolean;
    onclick?: (e: MouseEvent) => void;
    children: Snippet;
  } = $props();
</script>

<button class={variant} class:on={pressed} {type} {disabled} aria-label={label} aria-pressed={pressed} {onclick}>{@render children()}</button>

<style>
  button {
    font-family: var(--cond);
    font-weight: 600;
    text-transform: uppercase;
    cursor: pointer;
  }
  .primary {
    display: block;
    width: 100%;
    min-height: 48px;
    background: var(--ink);
    color: var(--paper);
    border: 0;
    font-size: 18px;
    letter-spacing: 0.04em;
  }
  .secondary {
    position: relative;
    height: 40px;
    padding: 0 14px;
    background: transparent;
    color: var(--ink);
    border: 1.5px solid var(--ink);
    box-shadow: 2px 2px 0 var(--ink);
    font-size: 16px;
    letter-spacing: 0.04em;
  }
  .secondary.on {
    background: var(--ink);
    color: var(--paper);
  }
  .secondary::after {
    content: "";
    position: absolute;
    /* Absolute insets are measured from the padding box (37px: 40px minus the 1.5px borders), so -4px each side gives a hit area of about 45px. */
    inset: -4px 0;
  }
  .secondary:active:not(:disabled) {
    transform: translate(2px, 2px);
    box-shadow: none;
  }
  button:disabled {
    opacity: 0.4;
    cursor: default;
  }
</style>
