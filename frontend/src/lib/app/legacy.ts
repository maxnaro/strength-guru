const renamed: Record<string, string> = { week: "w", day: "d", slot: "set" };

/** Maps an old `?week=&day=&slot=` query onto the session screen's params; null when nothing to map. */
export function legacySessionQuery(search: URLSearchParams): string | null {
  if (![...Object.keys(renamed)].some((k) => search.has(k))) return null;
  const next = new URLSearchParams();
  for (const [key, value] of search) next.set(renamed[key] ?? key, value);
  return next.toString();
}

/** Redirect target for an old route: "/" plus the mapped query. */
export function legacyTarget(url: URL): string {
  const query = legacySessionQuery(url.searchParams) ?? url.searchParams.toString();
  return query ? `/?${query}` : "/";
}
