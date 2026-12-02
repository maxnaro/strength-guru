import { redirect } from "@sveltejs/kit";

// The old Import screen merged into New plan.
export function load() {
  redirect(307, "/new/import");
}
