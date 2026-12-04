const base: string = import.meta.env.VITE_WEB_BASE;

export const appPath = (path: string) => base + path;

export const appRoute = (pathname: string) => pathname.slice(base.length) || "/";
