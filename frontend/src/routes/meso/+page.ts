import { appPath } from "$lib/app/paths";
import { redirect } from "@sveltejs/kit";
import { legacyTarget } from "$lib/app/legacy";

export function load({ url }: { url: URL }) {
  redirect(307, appPath(legacyTarget(url)));
}
