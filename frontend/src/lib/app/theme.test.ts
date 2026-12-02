// @vitest-environment jsdom
import { beforeEach, describe, expect, it, vi } from "vitest";
import { applyTheme, getTheme, setTheme } from "./theme";

function mockMedia(dark: boolean) {
  vi.stubGlobal("matchMedia", (query: string) => ({
    matches: dark && query.includes("dark"),
    media: query,
  }));
}

describe("theme", () => {
  beforeEach(() => {
    localStorage.clear();
    delete document.documentElement.dataset.theme;
    document.head.innerHTML = '<meta name="theme-color" content="#000000">';
    mockMedia(false);
  });

  it("defaults to auto when storage is empty", () => {
    expect(getTheme()).toBe("auto");
  });

  it("falls back to auto for an invalid stored value", () => {
    localStorage.setItem("sg-theme", "blue");
    expect(getTheme()).toBe("auto");
  });

  it("stores and returns the chosen theme", () => {
    setTheme("dark");
    expect(getTheme()).toBe("dark");
    expect(localStorage.getItem("sg-theme")).toBe("dark");
    expect(document.documentElement.dataset.theme).toBe("dark");
  });

  it("resolves auto through prefers-color-scheme", () => {
    mockMedia(true);
    applyTheme("auto");
    expect(document.documentElement.dataset.theme).toBe("dark");
    mockMedia(false);
    applyTheme("auto");
    expect(document.documentElement.dataset.theme).toBe("light");
  });

  it("updates meta theme-color to the paper token", () => {
    applyTheme("dark");
    const meta = document.querySelector('meta[name="theme-color"]');
    expect(meta?.getAttribute("content")).toBe("#141311");
    applyTheme("light");
    expect(meta?.getAttribute("content")).toBe("#f4f2ec");
  });
});
