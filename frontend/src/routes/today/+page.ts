import { redirect } from '@sveltejs/kit';

export function load({ url }: { url: URL }) {
  if (url.searchParams.has('week')) redirect(307, `/log${url.search}`);
}
