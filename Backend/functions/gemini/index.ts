// Ponte do app para a IA. As chaves ficam só nos segredos do projeto (nunca no app nem no repositório):
//   GEMINI_API_KEY, GEMINI_API_KEY_2, GEMINI_API_KEY_3 (opcionais extras) e NVIDIA_API_KEY (reserva).
// Exige usuário logado (login anônimo do app) e limita o uso por pessoa por dia.
// Se uma chave/modelo bater no limite do Google (429) ou estiver fora (5xx), tenta o próximo
// sozinho; por último usa a NVIDIA e devolve a resposta no mesmo formato do Gemini.
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const KEYS = ["GEMINI_API_KEY", "GEMINI_API_KEY_2", "GEMINI_API_KEY_3"].map((k) => Deno.env.get(k) ?? "").filter((k) => k.length > 0);
const NVIDIA = Deno.env.get("NVIDIA_API_KEY") ?? "";
// Cada modelo tem a própria cota diária no Google: trocar de modelo também "destrava".
const FALLBACK_MODELS = ["gemini-flash-lite-latest", "gemini-2.5-flash-lite", "gemini-flash-latest", "gemini-2.5-flash", "gemini-2.0-flash"];
const NVIDIA_TEXT = "meta/llama-3.3-70b-instruct";
const NVIDIA_VISION = "meta/llama-4-maverick-17b-128e-instruct";
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const retryable = (s: number) => s === 429 || s === 404 || s >= 500;

type Part = { text?: string; inline_data?: { mime_type: string; data: string } };
type Content = { role?: string; parts?: Part[] };

async function gemini(model: string, key: string, payload: unknown) {
  const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
    method: "POST", headers: { "Content-Type": "application/json", "x-goog-api-key": key }, body: JSON.stringify(payload),
  });
  return { status: r.status, text: await r.text() };
}

/** Converte o pedido no formato do Gemini para a API da NVIDIA (compatível com OpenAI) e volta. */
async function nvidia(body: { systemInstruction?: Content; contents?: Content[]; generationConfig?: Record<string, unknown> }) {
  const system = (body.systemInstruction?.parts ?? []).map((p) => p.text ?? "").join("\n");
  const wantsJSON = body.generationConfig?.responseMimeType === "application/json";
  let vision = false;
  const messages: unknown[] = [];
  if (system || wantsJSON) messages.push({ role: "system", content: system + (wantsJSON ? "\nResponda somente com JSON válido, sem texto fora do JSON." : "") });
  for (const c of body.contents ?? []) {
    const parts = c.parts ?? [];
    const images = parts.filter((p) => p.inline_data);
    const text = parts.map((p) => p.text ?? "").join("\n");
    const role = c.role === "model" ? "assistant" : "user";
    if (images.length > 0) {
      vision = true;
      messages.push({ role, content: [{ type: "text", text }, ...images.map((p) => ({ type: "image_url", image_url: { url: `data:${p.inline_data!.mime_type};base64,${p.inline_data!.data}` } }))] });
    } else messages.push({ role, content: text });
  }
  const r = await fetch("https://integrate.api.nvidia.com/v1/chat/completions", {
    method: "POST", headers: { "Content-Type": "application/json", Authorization: `Bearer ${NVIDIA}` },
    body: JSON.stringify({ model: vision ? NVIDIA_VISION : NVIDIA_TEXT, messages, temperature: Number(body.generationConfig?.temperature ?? 0.4), max_tokens: 2048 }),
  });
  if (!r.ok) return { status: r.status, text: await r.text() };
  const out = await r.json();
  const text: string = out?.choices?.[0]?.message?.content ?? "";
  return { status: text ? 200 : 502, text: JSON.stringify({ candidates: [{ content: { role: "model", parts: [{ text }] } }], provider: "nvidia" }) };
}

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
  const asked = typeof body.model === "string" && /^[a-z0-9.\-]{3,60}$/.test(body.model) ? body.model : FALLBACK_MODELS[0];
  const payload = { systemInstruction: body.systemInstruction, contents: body.contents, generationConfig: body.generationConfig };
  const models = [asked, ...FALLBACK_MODELS.filter((m) => m !== asked)];
  let last = { status: 503, text: JSON.stringify({ error: { message: "IA indisponível." } }) };
  // Primeiro o modelo pedido em todas as chaves, depois os modelos reserva.
  for (const model of models) {
    for (const key of KEYS) {
      last = await gemini(model, key, payload);
      if (!retryable(last.status)) return new Response(last.text, { status: last.status, headers: { "Content-Type": "application/json" } });
    }
  }
  if (NVIDIA) {
    const n = await nvidia(body);
    if (n.status === 200) return new Response(n.text, { status: 200, headers: { "Content-Type": "application/json" } });
    console.log("nvidia", n.status, n.text.slice(0, 300));
  }
  console.log("gemini esgotado", last.status, last.text.slice(0, 300));
  return new Response(last.text, { status: last.status, headers: { "Content-Type": "application/json" } });
});
