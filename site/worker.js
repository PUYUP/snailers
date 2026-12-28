// snailog.com is only files, but for what people share: snailog.com/journal/@handle and
// snailog.com/journal/p/<id> show what the server has at /u/journal/handle/ (backend/apps/feed/web.py)
// and /s/<id>/, with the tab or page that's asked for. wrangler.jsonc sends only /<hobby>/@… and /<hobby>/p/… here.
const API = "https://api.snailog.com";

function source(path) {
  const maker = path.match(/^\/([a-z-]+)\/@([A-Za-z0-9_.]{3,30})\/?$/);
  if (maker) return `/u/${maker[1]}/${maker[2].toLowerCase()}/`;
  const item = path.match(/^\/[a-z-]+\/p\/([0-9a-fA-F-]{36})\/?$/);
  return item && `/s/${item[1].toLowerCase()}/`;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = source(decodeURIComponent(url.pathname));
    if (path && (request.method === "GET" || request.method === "HEAD")) {
      const page = await fetch(API + path + url.search, {
        method: request.method,
        headers: {
          Accept: "text/html",
          // The server writes the page in the language of the browser.
          "Accept-Language": request.headers.get("Accept-Language") ?? "en",
        },
      }).catch(() => null);
      if (page?.ok) return page;
    }
    const missing = await env.ASSETS.fetch(new URL("/404.html", url));
    return new Response(missing.body, { status: 404, headers: missing.headers });
  },
};
