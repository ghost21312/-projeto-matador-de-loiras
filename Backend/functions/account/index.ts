// Conta com usuário e senha: transforma a conta anônima atual (mesmo id, mesmo grupo e perfil)
// em conta permanente "usuario@contas.medellin.app" já confirmada, sem precisar de e-mail de verdade.
const URL_BASE = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const DOMAIN = "contas.medellin.app";
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });
Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false, reason: "Use POST." }, 405);
  const who = await fetch(`${URL_BASE}/auth/v1/user`, { headers: { apikey: ANON, Authorization: req.headers.get("Authorization") ?? "" } });
  if (!who.ok) return json({ ok: false, reason: "Sessão inválida. Abra o app de novo." }, 401);
  const user = await who.json() as { id: string; email?: string; is_anonymous?: boolean };
  let body: { action?: string; username?: string; password?: string } = {};
  try { body = await req.json(); } catch { /* vazio */ }
  const password = String(body.password ?? "");
  if (password.length < 6 || password.length > 72) return json({ ok: false, reason: "A senha precisa ter de 6 a 72 caracteres." }, 400);
  const admin = { apikey: SERVICE, Authorization: `Bearer ${SERVICE}`, "Content-Type": "application/json" };
  let update: Record<string, unknown>;
  if (body.action === "password") {
    if (!user.email?.endsWith("@" + DOMAIN)) return json({ ok: false, reason: "Crie a conta primeiro." }, 400);
    update = { password };
  } else {
    const username = String(body.username ?? "").trim().toLowerCase();
    if (!/^[a-z0-9._]{3,24}$/.test(username)) return json({ ok: false, reason: "Usuário: 3 a 24 letras, números, ponto ou _ (sem espaço)." }, 400);
    if (user.email && !user.is_anonymous) return json({ ok: false, reason: "Esta instalação já tem conta (" + user.email.split("@")[0] + ")." }, 400);
    update = { email: `${username}@${DOMAIN}`, password, email_confirm: true };
  }
  const r = await fetch(`${URL_BASE}/auth/v1/admin/users/${user.id}`, { method: "PUT", headers: admin, body: JSON.stringify(update) });
  const text = await r.text();
  if (!r.ok) {
    if (/already|exists|registered/i.test(text)) return json({ ok: false, reason: "Esse usuário já existe. Escolha outro." }, 409);
    return json({ ok: false, reason: "Não foi possível criar a conta agora (" + r.status + ")." }, 500);
  }
  return json({ ok: true, id: user.id });
});
