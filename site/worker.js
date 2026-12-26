// snailog.com is only files, but for makers' pages: snailog.com/journal/@handle shows what the
// server has at /u/journal/handle/ (backend/apps/feed/web.py). wrangler.jsonc sends only /<hobby>/@… here.
const API = "https://api.snailog.com";

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const handle = url.pathname.match(/^\/([a-z-]+)\/@([A-Za-z0-9_.]{3,30})\/?$/);
    if (handle && (request.method === "GET" || request.method === "HEAD")) {
      const page = await fetch(`${API}/u/${handle[1]}/${handle[2].toLowerCase()}/`, {
        method: request.method,
        headers: { Accept: "text/html" },
      }).catch(() => null);
      if (page?.ok) return page;
    }
    const missing = await env.ASSETS.fetch(new URL("/404.html", url));
    return new Response(missing.body, { status: 404, headers: missing.headers });
  },
};
