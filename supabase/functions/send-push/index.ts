// CareerK — Web Push sender.
// Called by the database (pg_net) with {id} of a row in private.push_queue.
// Reads the notification + the member's devices with the service-role key and
// sends it with VAPID. VAPID keys are generated here on first use and stored in
// private.app_config (nobody ever handles them). {action:"init"} just makes sure
// the keys exist and returns the public key.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json" } });

async function vapid(): Promise<{ public: string; private: string }> {
  let { data } = await sb.rpc("push_vapid");
  if (!data?.public || !data?.private) {
    const k = webpush.generateVAPIDKeys();
    await sb.rpc("push_vapid_set", { p_public: k.publicKey, p_private: k.privateKey });
    ({ data } = await sb.rpc("push_vapid"));
  }
  return data;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method" }, 405);
  let body: Record<string, unknown> = {};
  try { body = await req.json(); } catch { /* ignore */ }
  const v = await vapid();
  if (!v?.public) return json({ error: "no keys" }, 500);
  if (body.action === "init") return json({ public: v.public });

  const id = String(body.id || "");
  if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ error: "bad request" }, 400);
  const { data: p, error } = await sb.rpc("push_take", { p_id: id });
  if (error || !p) return json({ error: "not found" }, 404);

  webpush.setVapidDetails("mailto:careerk.support@gmail.com", v.public, v.private);
  const isAdmin = String(p.title || "").includes("[ADMIN]");
  const payload = JSON.stringify({
    title: String(p.title || "CareerK").replace("[ADMIN]", "").replace(/\s+/g, " ").trim(),
    body: String(p.body || "").slice(0, 240),
    link: p.link || "",
    tag: p.tag || undefined,
    url: isAdmin ? "https://admin.careerk.net/" : undefined,
  });
  const subs = (p.subs || []) as { endpoint: string; p256dh: string; auth: string }[];
  const ok: string[] = [];
  let failed = 0;
  await Promise.all(subs.map(async (s) => {
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 86400, urgency: "high" });
      ok.push(s.endpoint);
    } catch (e) {
      failed++;
      const code = (e as { statusCode?: number }).statusCode;
      if (code === 404 || code === 410) await sb.rpc("push_drop", { p_endpoint: s.endpoint });
      else console.error("push failed", code, String(e).slice(0, 200));
    }
  }));
  if (ok.length) await sb.rpc("push_ok", { p_endpoints: ok });
  return json({ sent: ok.length, failed });
});
