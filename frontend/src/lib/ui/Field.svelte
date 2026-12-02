<script lang="ts">
  let {
    label,
    value = $bindable(),
    type = "text",
    inputmode,
    min,
    max,
    step,
  }: {
    label: string;
    value: string | number;
    type?: string;
    inputmode?:
      | "none"
      | "text"
      | "tel"
      | "url"
      | "email"
      | "numeric"
      | "decimal"
      | "search";
    min?: number | string;
    max?: number | string;
    step?: number | string;
  } = $props();
</script>

<label>
  <span class="lbl">{label}</span>
  <input {type} {inputmode} {min} {max} {step} bind:value />
</label>

<style>
  label {
    display: block;
  }
  .lbl {
    display: block;
    margin-bottom: 4px;
    color: var(--dim);
    font-family: var(--cond);
    font-weight: 500;
    font-size: 13px;
    text-transform: uppercase;
    letter-spacing: 0.06em;
  }
  input {
    display: block;
    width: 100%;
    min-height: 44px;
  }
</style>
