import { redirect } from "@sveltejs/kit";
import { legacyTarget } from "$lib/app/legacy";

export function load({ url }: { url: URL }) {
  redirect(307, legacyTarget(url));
}
