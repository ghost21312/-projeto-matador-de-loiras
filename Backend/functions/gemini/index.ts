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
const FALLBACK_MODELS = ["gemini-flash-lite-latest", "gemini-2.5-flash-lite", "gemini-flash-latest", "gemini-2.5-flash"];
// Gemma (também do Google, mesma chave): cota grátis bem maior. Não aceita "systemInstruction" nem JSON forçado,
// então a instrução vai junto da primeira mensagem.
let GEMMA_MODELS = ["gemma-3-27b-it", "gemma-3-12b-it"];
/** Modelos que a chave pode usar de verdade (cache de 1 h por instância). Os nomes mudam com o tempo no Google. */
let cache: { at: number; names: string[] } = { at: 0, names: [] };
async function listModels(): Promise<string[]> {
  if (Date.now() - cache.at < 3600_000 || KEYS.length === 0) return cache.names;
  try {
    const r = await fetch("https://generativelanguage.googleapis.com/v1beta/models?pageSize=200", { headers: { "x-goog-api-key": KEYS[0] } });
    if (!r.ok) return cache.names;
    const j = await r.json();
    const names: string[] = (j.models ?? []).filter((m: { supportedGenerationMethods?: string[] }) => (m.supportedGenerationMethods ?? []).includes("generateContent"))
      .map((m: { name: string }) => m.name.replace(/^models\//, ""));
    cache = { at: Date.now(), names };
    await log("lista", 200, names.filter((n) => /flash|gemma/.test(n)).join(" "));
    const gemma = names.filter((n) => /^gemma-/.test(n) && /it$/.test(n)).sort((a, b) => b.localeCompare(a, undefined, { numeric: true }));
    if (gemma.length) GEMMA_MODELS = gemma.slice(0, 2);
  } catch (_) { /* sem lista: usa os nomes fixos */ }
  return cache.names;
}
/** Ordem dos reservas: flash-lite "latest" primeiro, depois flash; versões mais novas antes. */
function score(m: string): number {
  return (m.includes("lite") ? 0 : 10) + (m.includes("latest") ? 0 : 5) - (parseFloat(m.replace(/^[^0-9]*/, "")) || 0);
}
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
/** Registro só técnico (modelo, código, trecho do erro do provedor) para diagnosticar falhas. Sem dados da pessoa. */
async function log(model: string, status: number, detail: string) {
  if (!SERVICE) return;
  try {
    await fetch(`${URL_BASE}/rest/v1/ai_log`, { method: "POST", headers: { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json", Prefer: "return=minimal" },
      body: JSON.stringify({ model, status, detail: detail.slice(0, 400) }) });
  } catch (_) { /* diagnóstico não pode derrubar a resposta */ }
}
function gemmaPayload(body: { systemInstruction?: Content; contents?: Content[]; generationConfig?: Record<string, unknown> }) {
  const system = (body.systemInstruction?.parts ?? []).map((p) => p.text ?? "").join("\n");
  const wantsJSON = body.generationConfig?.responseMimeType === "application/json";
  const contents = structuredClone(body.contents ?? []) as Content[];
  const first = contents.find((c) => c.role !== "model");
  const prefix = system + (wantsJSON ? "\n\nResponda somente com JSON válido, sem texto fora do JSON e sem ```." : "");
  if (first) first.parts = [{ text: prefix + "\n\n---\n\n" }, ...(first.parts ?? [])];
  return { contents, generationConfig: { temperature: body.generationConfig?.temperature ?? 0.4 } };
}
const NVIDIA_TEXT = "meta/llama-3.3-70b-instruct";
const NVIDIA_VISION = "meta/llama-4-maverick-17b-128e-instruct";
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const retryable = (s: number) => s === 429 || s === 404 || s >= 500;

type Part = { text?: string; inline_data?: { mime_type: string; data: string } };
type Content = { role?: string; parts?: Part[] };

type Result = { status: number; text: string };
/** Uma chamada com tempo máximo: modelo lento conta como fora do ar (504) e o próximo assume. */
async function gemini(model: string, key: string, payload: unknown, ms = 18_000): Promise<Result> {
  try {
    const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
      method: "POST", headers: { "Content-Type": "application/json", "x-goog-api-key": key }, body: JSON.stringify(payload),
      signal: AbortSignal.timeout(Math.max(1_000, ms)),
    });
    return { status: r.status, text: await r.text() };
  } catch (_) {
    return { status: 504, text: JSON.stringify({ error: { message: "Demorou demais." } }) };
  }
}
const sleep = (ms: number) => new Promise<null>((r) => setTimeout(() => r(null), ms));
/** Primeiro resultado útil entre tentativas em paralelo (ou null se todas falharem). */
function firstOk(tasks: Promise<Result | null>[]): Promise<Result | null> {
  return new Promise((resolve) => {
    let left = tasks.length;
    for (const t of tasks) t.then((r) => { if (r) resolve(r); else if (--left === 0) resolve(null); });
  });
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
  const available = await listModels();
  const usable = (m: string) => available.length === 0 || available.includes(m);
  const reserves = available.filter((m) => /flash/.test(m) && !/(image|tts|audio|live|embed|thinking|exp)/.test(m))
    .sort((a, b) => score(a) - score(b));
  const models = [asked, ...FALLBACK_MODELS.filter((m) => m !== asked && usable(m)), ...reserves].filter((m, i, a) => a.indexOf(m) === i).slice(0, 6);
  let last: Result = { status: 503, text: JSON.stringify({ error: { message: "IA indisponível." } }) };
  let sawLimit = false;
  const done = (r: Result) => new Response(r.text, { status: r.status, headers: { "Content-Type": "application/json" } });
  const deadline = Date.now() + 40_000;
  /** Um modelo em todas as chaves; devolve a resposta (ou erro definitivo) ou null para seguir adiante. */
  const runModel = async (model: string, p: unknown = payload): Promise<Result | null> => {
    for (const key of KEYS) {
      const left = deadline - Date.now();
      if (left < 1_500) return null;
      const r = await gemini(model, key, p, Math.min(18_000, left));
      if (!retryable(r.status)) return r;
      last = r;
      if (r.status === 429) sawLimit = true;
      await log(model, r.status, r.text);
    }
    return null;
  };
  // "Alta demanda" (503) ou lentidão: não fica esperando o mesmo modelo. Se em 6 s não veio resposta,
  // dispara em paralelo um modelo leve e usa o que responder primeiro.
  const first = runModel(models[0]);
  const quick = await Promise.race([first, sleep(6_000)]);
  if (quick) return done(quick);
  const partner = models.slice(1).find((m) => /lite/.test(m)) ?? models[1];
  const raced = await firstOk(partner ? [first, runModel(partner)] : [first]);
  if (raced) return done(raced);
  for (const model of models.slice(1)) {
    if (model === partner) continue;
    const r = await runModel(model);
    if (r) return done(r);
  }
  // Gemma: mesma chave, outra cota.
  const gp = gemmaPayload(body);
  for (const model of GEMMA_MODELS) {
    const r = await runModel(model, gp);
    if (r && r.status === 200) return done(r);
  }
  if (NVIDIA) {
    const n = await nvidia(body);
    if (n.status === 200) return done(n);
    await log("nvidia", n.status, n.text);
  }
  // Nunca devolve 404 de modelo reserva: se foi limite, o app mostra a mensagem certa.
  if (sawLimit) return json({ error: { message: "Limite da IA atingido por agora." } }, 429);
  if (last.status === 404) last = { status: 503, text: JSON.stringify({ error: { message: "IA indisponível." } }) };
  return done(last);
});
