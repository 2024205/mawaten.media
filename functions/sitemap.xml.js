const SUPABASE_URL = "https://sfomyyvfxyvzsbmecqob.supabase.co";
const SUPABASE_KEY = "sb_publishable_Un8Xw6RLTCjrUM6hJjXGCg_GDvIwk21";
const SITE = "https://mawaten-media.pages.dev";

async function fetchIds(table, field) {
  const ids = [];

  for (let offset = 0; offset < 10000; offset += 1000) {
    const api = new URL(`${SUPABASE_URL}/rest/v1/${table}`);
    api.searchParams.set("select", "id");
    api.searchParams.set(field, "eq.true");
    api.searchParams.set("order", "id.asc");
    api.searchParams.set("limit", "1000");
    api.searchParams.set("offset", String(offset));

    const response = await fetch(api, {
      headers: { apikey: SUPABASE_KEY }
    });

    if (!response.ok) throw new Error(`Supabase ${table}: ${response.status}`);

    const rows = await response.json();
    if (!Array.isArray(rows)) throw new Error("Invalid response");

    for (const row of rows) {
      if (row?.id) ids.push(String(row.id));
    }

    if (rows.length < 1000) break;
  }

  return ids;
}

function xml(value) {
  return String(value).replace(/[&<>"']/g, c => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;",
    '"': "&quot;", "'": "&apos;"
  })[c]);
}

export async function onRequest({ request }) {
  try {
    const [articles, external] = await Promise.all([
      fetchIds("articles", "published"),
      fetchIds("imported_news", "is_published")
    ]);

    const urls = [
      SITE + "/",
      ...articles.map(id => SITE + "/?a=" + encodeURIComponent(id)),
      ...external.map(id => SITE + "/?external=" + encodeURIComponent(id))
    ];

    const body = `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${urls.map(url => `<url><loc>${xml(url)}</loc></url>`).join("\n")}
</urlset>`;

    return new Response(body, {
      headers: {
        "Content-Type": "application/xml; charset=utf-8",
        "Cache-Control": "public, max-age=0, s-maxage=300"
      }
    });
  } catch (error) {
    console.error("Sitemap error:", error);
    return new Response("Sitemap temporarily unavailable", {
      status: 503,
      headers: { "Cache-Control": "no-store" }
    });
  }
}
