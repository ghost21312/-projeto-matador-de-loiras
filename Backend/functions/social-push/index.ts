// Recebe somente eventos confirmados do banco pelo segredo do webhook.
import { jwt, KEY_ID, TEAM, P8 } from "../_shared/apns.ts";
import webpush from "npm:web-push@3.6.7";

const base = Deno.env.get("SUPABASE_URL")!;
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const headers = { apikey: service, Authorization: `Bearer ${service}` };
const uuid = /^[a-f0-9-]{36}$/i;

Deno.serve(async req => {
  const secret = Deno.env.get("SOCIAL_PUSH_SECRET");
  if (!secret || req.headers.get("x-event-secret") !== secret) return new Response(null, {status: 403});
  const {table, record: r, old_record: old, type} = await req.json();
  let actor, to, action, body = "Toque para abrir o grupo.", route = "grupo", category;
  if (table === "run_invites") {
    route = "invite:" + r.id;
    body = "Toque para ver os detalhes do convite.";
    if (type === "INSERT" && r.status === "pending") {
      actor = r.from_user; to = r.to_user; category = "MDL_INVITE";
      action = r.kind === "gym" ? "te convidou para treinar" : "te convidou para correr";
    } else if (type === "UPDATE" && old?.status === "pending" && ["accepted","declined","cancelled"].includes(r.status)) {
      const cancel = r.status === "cancelled";
      actor = cancel ? r.from_user : r.to_user;
      to = cancel ? r.to_user : r.from_user;
      action = cancel ? "cancelou o convite" : r.status === "accepted" ? "aceitou seu convite" : "recusou seu convite";
    }
  } else if (type === "INSERT" && table === "follows") {
    actor = r.follower; to = r.followee; action = "começou a seguir você";
  } else if (type === "INSERT" && table === "stars") {
    actor = r.giver; to = r.receiver; action = "te deu uma estrela";
  }
  if (!action || !uuid.test(actor) || !uuid.test(to)) return new Response(null, {status: 204});
  async function rows(path: string) {
    const res = await fetch(base + "/rest/v1/" + path, {headers});
    if (!res.ok) throw Error("Falha na consulta de destinatários");
    return res.json();
  }
  const [profiles, devices, subscriptions] = await Promise.all([
    rows("profiles?select=name&id=eq." + actor),
    rows("push_devices?select=token,env,bundle&user_id=eq." + to),
    rows("web_push_devices?select=id,subscription&user_id=eq." + to)
  ]);
  const title = (profiles[0]?.name || "Um amigo") + " " + action;
  const jobs = [];
  if (devices.length && KEY_ID && TEAM && P8) {
    const bearer = await jwt();
    for (const d of devices) jobs.push((async () => {
      const host = d.env === "development" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
      const res = await fetch(`https://${host}/3/device/${encodeURIComponent(d.token)}`, {
        method: "POST", headers: {authorization: "bearer " + bearer, "apns-topic": d.bundle, "apns-push-type":"alert"},
        body: JSON.stringify({aps:{alert:{title,body}, sound:"default", category},route})
      });
      if (res.status === 410) await fetch(base + "/rest/v1/push_devices?token=eq." + encodeURIComponent(d.token), {method:"DELETE",headers});
      else if (!res.ok) throw Error("APNs " + res.status);
    })());
  }
  for (const d of subscriptions) jobs.push((async () => {
    try {
      await webpush.sendNotification(d.subscription, JSON.stringify({title,body,route}), {
        TTL: 3600, vapidDetails: {subject: Deno.env.get("VAPID_SUBJECT")!, publicKey:Deno.env.get("VAPID_PUBLIC_KEY")!, privateKey:Deno.env.get("VAPID_PRIVATE_KEY")!}
      });
    } catch (e) {
      if (e && typeof e === "object" && "statusCode" in e && [404,410].includes(Number(e.statusCode))) await fetch(base + "/rest/v1/web_push_devices?id=eq." + d.id,{method:"DELETE",headers});
      else throw e;
    }
  })());
  const result = await Promise.allSettled(jobs);
  return new Response(null,{status:result.some(x => x.status === "rejected") ? 502 : 204});
});
