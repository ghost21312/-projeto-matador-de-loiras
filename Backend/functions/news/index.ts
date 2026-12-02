// Notícias do nicho do app (corrida, academia, dieta, livros e corridas da cidade), atualizadas a cada 2 h.
// Fonte: RSS do Bing Notícias (com imagem) e Google Notícias de reserva. A IA escolhe e resume as melhores.
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const TOPICS: Record<string, string> = {
  corrida: "corrida de rua maratona",
  academia: "musculação academia treino",
  dieta: "dieta nutrição alimentação saudável",
  livros: "livros lançamento leitura",
};
type Item = { title: string; summary: string; link: string; image?: string; source?: string; date?: string; topic: string };

const entities = (s: string) => s.replace(/&amp;/g, "&").replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n))
  .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16))).replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'")
  .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&nbsp;/g, " ");
const decode = (s: string) => entities(entities(s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1")).replace(/<[^>]+>/g, "")).trim();
const tag = (x: string, t: string) => { const m = x.match(new RegExp(`<${t}[^>]*>([\\s\\S]*?)</${t}>`, "i")); return m ? decode(m[1]) : ""; };

async function rss(query: string, topic: string): Promise<Item[]> {
  const out: Item[] = [];
  try {
    const r = await fetch(`https://www.bing.com/news/search?q=${encodeURIComponent(query)}&format=rss&setlang=pt-br&cc=BR&mkt=pt-BR`, { headers: { "User-Agent": "Mozilla/5.0" } });
    const xml = await r.text();
    for (const m of xml.matchAll(/<item>([\s\S]*?)<\/item>/g)) {
      const x = m[1];
      const img = x.match(/<News:Image>([\s\S]*?)<\/News:Image>/i)?.[1];
      let link = tag(x, "link");
      const real = link.match(/[?&]url=([^&]+)/); if (real) link = decodeURIComponent(real[1]);
      out.push({ title: tag(x, "title"), summary: tag(x, "description"), link, image: img ? decode(img).replace(/&amp;/g, "&") + "&w=600&h=340&c=7" : undefined,
                 source: tag(x, "News:Source"), date: tag(x, "pubDate"), topic });
    }
  } catch { /* tenta o Google */ }
  if (out.length === 0) {
    try {
      const r = await fetch(`https://news.google.com/rss/search?q=${encodeURIComponent(query + " when:3d")}&hl=pt-BR&gl=BR&ceid=BR:pt-419`);
      const xml = await r.text();
      for (const m of xml.matchAll(/<item>([\s\S]*?)<\/item>/g)) {
        const x = m[1];
        out.push({ title: tag(x, "title"), summary: "", link: tag(x, "link"), source: tag(x, "source"), date: tag(x, "pubDate"), topic });
      }
    } catch { /* sem notícias */ }
  }
  return out.filter((i) => i.title && i.link.startsWith("http")).slice(0, 15);
}

/// Imagem da matéria: og:image / twitter:image do próprio site (até 4 s por página).
async function ogImage(link: string): Promise<string | undefined> {
  try {
    const ctrl = new AbortController(); const t = setTimeout(() => ctrl.abort(), 4000);
    const r = await fetch(link, { headers: { "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)" }, redirect: "follow", signal: ctrl.signal });
    clearTimeout(t);
    const html = (await r.text()).slice(0, 300000);
    const m = html.match(/<meta[^>]+(?:property|name)=["'](?:og:image(?::secure_url)?|twitter:image)["'][^>]*content=["']([^"']+)["']/i)
      ?? html.match(/<meta[^>]+content=["']([^"']+)["'][^>]*(?:property|name)=["'](?:og:image|twitter:image)["']/i);
    if (!m) return undefined;
    const url = new URL(entities(m[1]), r.url).toString();
    return url.startsWith("https://") ? url : undefined;
  } catch { return undefined; }
}
/// Tira o " - site.com.br" que os agregadores põem no fim do título.
const cleanTitle = (t: string, source?: string) => {
  let out = t.replace(/\s+[-–|]\s+[^-–|]{2,60}$/, (m) => (source && m.toLowerCase().includes(source.toLowerCase().slice(0, 8))) || /\.(com|br|net|org)/i.test(m) ? "" : m);
  return out.trim();
};

/// A IA escolhe as mais úteis/recentes e escreve um resumo curto; sem IA, as primeiras.
async function pick(items: Item[], label: string): Promise<Item[]> {
  if (!KEY || items.length <= 6) return items.slice(0, 8);
  try {
    const list = items.map((i, n) => `${n}. ${i.title} — ${i.summary.slice(0, 200)}`).join("\n");
    const r = await fetch("https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-lite-latest:generateContent", {
      method: "POST", headers: { "Content-Type": "application/json", "x-goog-api-key": KEY },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: "Você é editor de um app brasileiro de rotina, corrida, academia, dieta e leitura. Escolha as notícias mais úteis e recentes para esse público (evite fofoca, política e repetidas). Responda só JSON: {\"picks\":[{\"i\":índice,\"summary\":\"resumo em 1–2 frases, em português\"}]} com até 8 itens, melhores primeiro." }] },
        contents: [{ role: "user", parts: [{ text: `Tema: ${label}\n${list}` }] }],
        generationConfig: { temperature: 0.3, responseMimeType: "application/json" },
      }),
    });
    const data = await r.json();
    const text = data?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text ?? "").join("") ?? "";
    const picks = JSON.parse(text).picks as { i: number; summary: string }[];
    const chosen = picks.filter((p) => items[p.i]).map((p) => ({ ...items[p.i], summary: p.summary || items[p.i].summary }));
    return chosen.length ? chosen.slice(0, 8) : items.slice(0, 8);
  } catch { return items.slice(0, 8); }
}

/// Matéria em formato de jornal: lê a página e a IA escreve linha fina + 3–4 parágrafos (cache por link).
async function summarize(url: string, title: string) {
  const db = { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json" };
  const hit = await (await fetch(`${URL_BASE}/rest/v1/news_articles?select=body&url=eq.${encodeURIComponent(url)}`, { headers: db })).json().catch(() => []);
  if (Array.isArray(hit) && hit[0]?.body) return hit[0].body;
  let text = "";
  try {
    const r = await fetch(url, { headers: { "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)" }, redirect: "follow" });
    const html = await r.text();
    const paras = [...html.matchAll(/<p[^>]*>([\s\S]*?)<\/p>/gi)].map((m) => decode(m[1])).filter((p) => p.length > 60);
    text = paras.join("\n").slice(0, 9000);
  } catch { /* sem texto */ }
  if (!KEY || text.length < 200) return { lead: "", paragraphs: [], ok: false };
  try {
    const r = await fetch("https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-lite-latest:generateContent", {
      method: "POST", headers: { "Content-Type": "application/json", "x-goog-api-key": KEY },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: "Você é redator de um jornal brasileiro. Reescreva a matéria em português, fiel ao texto (sem inventar), em tom de jornal. Responda só JSON: {\"lead\":\"linha fina de 1 frase\",\"paragraphs\":[\"3 a 5 parágrafos curtos com o essencial: o quê, quem, quando, onde e por que importa\"]}" }] },
        contents: [{ role: "user", parts: [{ text: `Título: ${title}\n\n${text}` }] }],
        generationConfig: { temperature: 0.3, responseMimeType: "application/json" },
      }),
    });
    const data = await r.json();
    const out = JSON.parse(data?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text ?? "").join("") ?? "{}");
    const body = { lead: String(out.lead ?? ""), paragraphs: (out.paragraphs ?? []).map(String).slice(0, 6), ok: true };
    await fetch(`${URL_BASE}/rest/v1/news_articles`, { method: "POST", headers: { ...db, Prefer: "resolution=merge-duplicates,return=minimal" }, body: JSON.stringify({ url, body }) });
    return body;
  } catch { return { lead: "", paragraphs: [], ok: false }; }
}

Deno.serve(async (req) => {
  const auth = req.headers.get("Authorization") ?? "";
  const who = await fetch(`${URL_BASE}/auth/v1/user`, { headers: { apikey: ANON, Authorization: auth } });
  if (!who.ok) return json({ error: { message: "Sessão inválida." } }, 401);
  let city = "";
  let article = "", title = "";
  try { const b = await req.json(); city = String(b.city ?? "").replace(/[^\p{L} \-]/gu, "").slice(0, 40).trim(); article = String(b.article ?? ""); title = String(b.title ?? "").slice(0, 300); } catch { /* sem corpo */ }
  if (article.startsWith("http")) return json(await summarize(article.slice(0, 1000), title));
  const topics: Record<string, string> = { ...TOPICS };
  // Região: notícias do nicho na cidade/estado (padrão: Espírito Santo).
  const region = city || "Espírito Santo";
  topics["cidade:" + region.toLowerCase()] = `(corrida OR maratona OR academia OR nutrição OR saúde OR livro) ${region}`;
  const db = { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json" };
  const keys = Object.keys(topics);
  const cached = await (await fetch(`${URL_BASE}/rest/v1/news?select=topic,items,fetched_at&topic=in.(${keys.map((k) => `"${k}"`).join(",")})`, { headers: db })).json() as { topic: string; items: Item[]; fetched_at: string }[];
  const fresh = (t: string) => cached.find((c) => c.topic === t && Date.now() - Date.parse(c.fetched_at) < 2 * 3600 * 1000);
  const result: Record<string, { items: Item[]; fetched_at: string }> = {};
  await Promise.all(keys.map(async (t) => {
    const hit = fresh(t);
    if (hit) { result[t] = { items: hit.items, fetched_at: hit.fetched_at }; return; }
    let items = await pick(await rss(topics[t], t), topics[t]);
    items = await Promise.all(items.map(async (i) => ({ ...i, title: cleanTitle(i.title, i.source), image: i.image ?? await ogImage(i.link) })));
    const old = cached.find((c) => c.topic === t);
    if (items.length === 0 && old) { result[t] = { items: old.items, fetched_at: old.fetched_at }; return; }
    const row = { topic: t, items, fetched_at: new Date().toISOString() };
    await fetch(`${URL_BASE}/rest/v1/news`, { method: "POST", headers: { ...db, Prefer: "resolution=merge-duplicates,return=minimal" }, body: JSON.stringify(row) });
    result[t] = { items, fetched_at: row.fetched_at };
  }));
  return json(result);
});
