// Ponte do app para o Gemini. A chave fica no segredo GEMINI_API_KEY do projeto (nunca no app).
// Exige usuário logado (login anônimo do app) e limita o uso por pessoa por dia.
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Use POST." }, 405);
  const auth = req.headers.get("Authorization") ?? "";
  const quota = await fetch(`${URL_BASE}/rest/v1/rpc/ai_take_quota`, {
    method: "POST", headers: { apikey: ANON, Authorization: auth, "Content-Type": "application/json" }, body: JSON.stringify({ max_per_day: 60 }),
  });
  if (!quota.ok) return json({ error: { message: "Sessão inválida. Abra o app de novo." } }, 401);
  if ((await quota.json()) !== true) return json({ error: { message: "Limite diário da IA atingido. Tente amanhã." } }, 429);
  const text = await req.text();
  if (text.length > 6_000_000) return json({ error: { message: "Envio grande demais." } }, 413);
  const body = JSON.parse(text);
  const model = typeof body.model === "string" && /^[a-z0-9.\-]{3,60}$/.test(body.model) ? body.model : "gemini-flash-lite-latest";
  const payload = { systemInstruction: body.systemInstruction, contents: body.contents, generationConfig: body.generationConfig };
  const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
    method: "POST", headers: { "Content-Type": "application/json", "x-goog-api-key": KEY }, body: JSON.stringify(payload),
  });
  return new Response(await r.text(), { status: r.status, headers: { "Content-Type": "application/json" } });
});
