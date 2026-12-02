import { redirect } from "@sveltejs/kit";

// The old Generate screen merged into New plan.
export function load() {
  redirect(307, "/new/describe");
}
