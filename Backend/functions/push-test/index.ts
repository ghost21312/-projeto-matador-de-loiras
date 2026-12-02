// Push de teste pelo APNs para você mesmo ou para um amigo (grupo ou seguidores mútuos).
// Precisa dos segredos APNS_KEY_ID, APNS_TEAM_ID e APNS_P8 (chave .p8 da MESMA equipe que assinou o app).
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const KEY_ID = Deno.env.get("APNS_KEY_ID") ?? "", TEAM = Deno.env.get("APNS_TEAM_ID") ?? "", P8 = Deno.env.get("APNS_P8") ?? "";
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });
const b64url = (buf: ArrayBuffer | Uint8Array) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

async function jwt(): Promise<string> {
  const pem = P8.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const head = b64url(new TextEncoder().encode(JSON.stringify({ alg: "ES256", kid: KEY_ID })));
  const body = b64url(new TextEncoder().encode(JSON.stringify({ iss: TEAM, iat: Math.floor(Date.now() / 1000) })));
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${head}.${body}`));
  return `${head}.${body}.${b64url(sig)}`;
}

Deno.serve(async (req) => {
  const auth = req.headers.get("Authorization") ?? "";
  const who = await fetch(`${URL_BASE}/auth/v1/user`, { headers: { apikey: ANON, Authorization: auth } });
  if (!who.ok) return json({ ok: false, reason: "Sessão inválida." }, 401);
  const me = (await who.json()).id as string;
  let to = me;
  try { const b = await req.json(); if (typeof b.to === "string" && /^[0-9a-f-]{36}$/.test(b.to)) to = b.to; } catch { /* para mim */ }
  if (to !== me) {
    const ok = await (await fetch(`${URL_BASE}/rest/v1/rpc/is_friend`, { method: "POST", headers: { apikey: ANON, Authorization: auth, "Content-Type": "application/json" }, body: JSON.stringify({ other: to }) })).json();
    if (ok !== true) return json({ ok: false, reason: "Só dá para mandar para amigos (grupo ou seguidores mútuos)." }, 403);
  }
  const db = { apikey: SERVICE, Authorization: `Bearer ${SERVICE}` };
  const devices = await (await fetch(`${URL_BASE}/rest/v1/push_devices?select=token,env,bundle&user_id=eq.${to}`, { headers: db })).json() as { token: string; env: string; bundle: string }[];
  if (!devices.length) return json({ ok: false, reason: "O destinatário não tem aparelho registrado (o registro no APNs não funcionou ou ele não abriu o diagnóstico)." });
  if (!KEY_ID || !TEAM || !P8) return json({ ok: false, reason: "Servidor sem chave APNs (APNS_KEY_ID/APNS_TEAM_ID/APNS_P8). Ela precisa ser da mesma equipe que assinou o app.", devices: devices.length });
  const name = (await (await fetch(`${URL_BASE}/rest/v1/profiles?select=name&id=eq.${me}`, { headers: db })).json())?.[0]?.name ?? "Alguém";
  const token = await jwt();
  const results = [];
  for (const d of devices) {
    const host = d.env === "development" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    const r = await fetch(`https://${host}/3/device/${d.token}`, {
      method: "POST",
      headers: { authorization: `bearer ${token}`, "apns-topic": d.bundle, "apns-push-type": "alert", "apns-priority": "10" },
      body: JSON.stringify({ aps: { alert: { title: to === me ? "Teste de push do Medellin" : `${name} te mandou um teste`, body: "Se você está vendo isto com o app fechado, o push remoto funciona." }, sound: "default" }, route: "hoje" }),
    });
    const text = await r.text();
    results.push({ env: d.env, status: r.status, reason: text });
    if (r.status === 410 || /BadDeviceToken|Unregistered/.test(text)) await fetch(`${URL_BASE}/rest/v1/push_devices?token=eq.${d.token}`, { method: "DELETE", headers: db });
  }
  return json({ ok: results.some((r) => r.status === 200), results });
});
