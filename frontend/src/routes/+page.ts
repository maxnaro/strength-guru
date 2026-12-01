import { redirect } from '@sveltejs/kit';

export function load({ url }: { url: URL }) {
  redirect(307, url.searchParams.has('week') ? `/log${url.search}` : `/today${url.search}`);
}
