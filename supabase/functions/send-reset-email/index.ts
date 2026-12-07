// CareerK — send password-reset / recovery-email codes through Gmail SMTP.
// Called by the database (pg_net) with {id}. The mail itself is read from
// private.email_outbox via email_outbox_take() using the service-role key,
// so this endpoint can't be used to send arbitrary mail.
// Sends through Brevo when BREVO_API_KEY is set (from MAIL_FROM, default
// no-reply@careerk.net); falls back to Gmail SMTP if Brevo fails or isn't set.
// Secrets (Edge Functions → Secrets): BREVO_API_KEY, MAIL_FROM (optional),
// GMAIL_USER, GMAIL_APP_PASSWORD
import nodemailer from "npm:nodemailer@6.9.14";
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const GMAIL_USER = Deno.env.get("GMAIL_USER") ?? "";
const BREVO_API_KEY = Deno.env.get("BREVO_API_KEY") ?? "";
const MAIL_FROM = Deno.env.get("MAIL_FROM") || "no-reply@careerk.net";
const REPLY_TO = GMAIL_USER || "careerk.support@gmail.com";

async function sendBrevo(to: string, subject: string, html: string, text: string) {
  const r = await fetch("https://api.brevo.com/v3/smtp/email", {
    method: "POST",
    headers: { "api-key": BREVO_API_KEY, "content-type": "application/json", accept: "application/json" },
    body: JSON.stringify({
      sender: { name: "CareerK", email: MAIL_FROM },
      replyTo: { email: REPLY_TO, name: "CareerK" },
      to: [{ email: to }],
      subject, htmlContent: html, textContent: text,
      tags: ["otp"],
    }),
  });
  if (!r.ok) throw new Error("brevo " + r.status + " " + (await r.text()).slice(0, 200));
}
const transporter = nodemailer.createTransport({
  host: "smtp.gmail.com", port: 465, secure: true,
  auth: { user: GMAIL_USER, pass: Deno.env.get("GMAIL_APP_PASSWORD") ?? "" },
});

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("method not allowed", { status: 405 });
  let id = "";
  try { id = String((await req.json()).id || ""); } catch { /* ignore */ }
  if (!/^[0-9a-f-]{36}$/i.test(id)) return new Response("bad request", { status: 400 });

  const { data, error } = await sb.rpc("email_outbox_take", { p_id: id });
  if (error || !data) return new Response("not found", { status: 404 });
  const { to, kind, code, name } = data as { to: string; kind: string; code: string; name: string | null };

  const hello = name ? `أهلاً يا دكتور ${esc(name)}` : "أهلاً بيك";
  const isReset = kind === "reset";
  const subject = isReset ? `كود استعادة كلمة السر — CareerK: ${code}` : `كود تأكيد الإيميل — CareerK: ${code}`;
  const line = isReset
    ? "طلبت تغيير كلمة السر بتاعة حسابك على CareerK. اكتب الكود ده في الموقع:"
    : "عشان نأكّد إن الإيميل ده بتاعك ونستخدمه لو نسيت كلمة السر، اكتب الكود ده في الموقع:";
  const html = `<div dir="rtl" style="font-family:Tahoma,Arial,sans-serif;max-width:480px;margin:auto;padding:24px;color:#0f172a">
    <h2 style="color:#0f766e;margin:0 0 12px">CareerK</h2>
    <p style="font-size:16px">${hello}،</p>
    <p style="font-size:15px;line-height:1.7">${line}</p>
    <div style="font-size:32px;font-weight:bold;letter-spacing:8px;background:#f1f5f9;border-radius:12px;padding:14px;text-align:center;margin:16px 0" dir="ltr">${code}</div>
    <p style="font-size:13px;color:#64748b;line-height:1.7">الكود صالح لمدة ١٥ دقيقة. لو انت ما طلبتش الكود ده، تجاهل الرسالة — محدش يقدر يدخل حسابك من غيره.</p>
    <p style="font-size:13px;color:#64748b">careerk.net</p></div>`;
  const text = `${hello}\n${line}\n${code}\nالكود صالح لمدة 15 دقيقة.\ncareerk.net`;

  if (BREVO_API_KEY) {
    try {
      await sendBrevo(to, subject, html, text);
      return new Response("ok brevo");
    } catch (e) {
      console.error("brevo failed, trying gmail", String(e));
    }
  }
  if (!GMAIL_USER) return new Response("no sender configured", { status: 500 });
  try {
    await transporter.sendMail({ from: `CareerK <${GMAIL_USER}>`, to, subject, text, html });
    return new Response("ok gmail");
  } catch (e) {
    console.error("send failed", String(e));
    return new Response("send failed", { status: 502 });
  }
});
