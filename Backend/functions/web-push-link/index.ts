const headers = {"Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"content-type", "Content-Type":"application/json"};
const send = (data: unknown,status = 200) => new Response(JSON.stringify(data),{headers,status});
Deno.serve(async req => {
  if (req.method === "OPTIONS") return new Response(null,{headers});
  const publicKey = Deno.env.get("VAPID_PUBLIC_KEY");
  if (!publicKey) return send({error:"Servidor de notificações indisponível."},503);
  if (req.method === "GET") return send({publicKey});
  if (req.method !== "POST") return send({},405);
  try {
    const {code,subscription:s} = await req.json();
    if (!/^[a-f0-9-]{36}$/i.test(code) || typeof s.endpoint !== "string" || s.endpoint.length > 2048) return send({},400);
    // Só inscrições de serviços conhecidos; o servidor nunca envia para uma URL arbitrária.
    const u = new URL(s.endpoint);
    if (u.protocol !== "https:" || u.username || u.password || u.port || !["web.push.apple.com","fcm.googleapis.com","updates.push.services.mozilla.com"].includes(u.hostname)) return send({},400);
    if (!/^[A-Za-z0-9_-]{87}$/.test(s.keys?.p256dh) || !/^[A-Za-z0-9_-]{22}$/.test(s.keys?.auth)) return send({},400);
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const res = await fetch(Deno.env.get("SUPABASE_URL") + "/rest/v1/rpc/claim_web_push",{
      method:"POST",headers:{apikey:service,Authorization:"Bearer " + service,"Content-Type":"application/json"},
      body:JSON.stringify({code_input:code,device:{endpoint:u.href,keys:{auth:s.keys.auth,p256dh:s.keys.p256dh}}})
    });
    return res.ok ? send({ok:true}) : send({error:"Gere outro código no Medellin e tente novamente."},400);
  } catch { return send({},400); }
});
