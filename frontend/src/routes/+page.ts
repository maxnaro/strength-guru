import { appPath } from "$lib/app/paths";
import { redirect } from "@sveltejs/kit";
import { legacySessionQuery } from "$lib/app/legacy";

// Old bookmarks used ?week=&day=&slot=.
export function load({ url }: { url: URL }) {
  const query = legacySessionQuery(url.searchParams);
  if (query) redirect(307, appPath(`/?${query}`));
}
