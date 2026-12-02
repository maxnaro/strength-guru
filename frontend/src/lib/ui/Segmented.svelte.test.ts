// @vitest-environment jsdom
import { afterEach, describe, expect, it } from "vitest";
import { flushSync, mount, unmount } from "svelte";
import Segmented from "./Segmented.svelte";

const options = [
  { value: "a", label: "A" },
  { value: "b", label: "B" },
  { value: "c", label: "C" },
];
let cmp: ReturnType<typeof mount> | undefined;

function setup(initial: string) {
  const props = $state({ value: initial });
  cmp = mount(Segmented, { target: document.body, props: { options, label: "x", get value() { return props.value; }, set value(v: string) { props.value = v; } } });
  flushSync();
  const radios = () => [...document.querySelectorAll<HTMLElement>('[role="radio"]')];
  return { radios, props };
}
function key(el: Element, k: string) {
  el.dispatchEvent(new KeyboardEvent("keydown", { key: k, bubbles: true, cancelable: true }));
  flushSync();
}

describe("Segmented", () => {
  afterEach(() => { if (cmp) unmount(cmp); cmp = undefined; document.body.innerHTML = ""; });

  it("uses roving tabindex", () => {
    const { radios } = setup("b");
    expect(radios().map((r) => r.tabIndex)).toEqual([-1, 0, -1]);
  });

  it("arrows move focus and selection with wrapping", () => {
    const { radios, props } = setup("a");
    key(radios()[0], "ArrowLeft");
    expect(props.value).toBe("c");
    expect(document.activeElement).toBe(radios()[2]);
    key(radios()[2], "ArrowDown");
    expect(props.value).toBe("a");
    key(radios()[0], "ArrowRight");
    expect(props.value).toBe("b");
    expect(radios().map((r) => r.tabIndex)).toEqual([-1, 0, -1]);
  });

  it("Home and End jump to ends", () => {
    const { radios, props } = setup("b");
    key(radios()[1], "End");
    expect(props.value).toBe("c");
    key(radios()[2], "Home");
    expect(props.value).toBe("a");
  });
});
