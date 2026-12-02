export type Theme = "light" | "dark" | "auto";

const KEY = "sg-theme";
const PAPER = { light: "#f4f2ec", dark: "#141311" } as const;

function isTheme(v: unknown): v is Theme {
  return v === "light" || v === "dark" || v === "auto";
}

export function getTheme(): Theme {
  try {
    const v = localStorage.getItem(KEY);
    return isTheme(v) ? v : "auto";
  } catch {
    return "auto";
  }
}

export function applyTheme(t: Theme): void {
  const dark =
    t === "auto"
      ? typeof matchMedia === "function" &&
        matchMedia("(prefers-color-scheme: dark)").matches
      : t === "dark";
  const resolved = dark ? "dark" : "light";
  document.documentElement.dataset.theme = resolved;
  document
    .querySelector('meta[name="theme-color"]')
    ?.setAttribute("content", PAPER[resolved]);
}

export function setTheme(t: Theme): void {
  try {
    localStorage.setItem(KEY, t);
  } catch {
    /* storage unavailable; still apply for this session */
  }
  applyTheme(t);
}

/** Re-applies the Auto theme when the system colour scheme changes. Returns a stop function. */
export function followSystemTheme(): () => void {
  if (typeof matchMedia !== "function") return () => {};
  const query = matchMedia("(prefers-color-scheme: dark)");
  const change = () => {
    if (getTheme() === "auto") applyTheme("auto");
  };
  query.addEventListener?.("change", change);
  return () => query.removeEventListener?.("change", change);
}
