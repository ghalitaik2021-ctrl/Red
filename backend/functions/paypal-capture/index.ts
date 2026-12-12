// Supabase Edge Function "paypal-capture"
// Checks the payment with PayPal, then activates the MAC address.
// Secrets needed: PAYPAL_CLIENT_ID, PAYPAL_SECRET  (optional PAYPAL_ENV=sandbox for tests)
import { createClient } from "jsr:@supabase/supabase-js@2";

const PP = Deno.env.get("PAYPAL_ENV") === "sandbox"
  ? "https://api-m.sandbox.paypal.com"
  : "https://api-m.paypal.com";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const { orderID } = await req.json();
    if (!orderID || typeof orderID !== "string") throw new Error("Commande manquante");

    const id = Deno.env.get("PAYPAL_CLIENT_ID") ?? "";
    const secret = Deno.env.get("PAYPAL_SECRET") ?? "";
    const tok = await fetch(`${PP}/v1/oauth2/token`, {
      method: "POST",
      headers: {
        Authorization: "Basic " + btoa(`${id}:${secret}`),
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: "grant_type=client_credentials",
    }).then((r) => r.json());
    if (!tok.access_token) throw new Error("Connexion à PayPal impossible");
    const auth = { Authorization: `Bearer ${tok.access_token}`, "Content-Type": "application/json" };

    let order = await fetch(`${PP}/v2/checkout/orders/${encodeURIComponent(orderID)}/capture`, {
      method: "POST",
      headers: auth,
    }).then((r) => r.json());
    if (order?.details?.[0]?.issue === "ORDER_ALREADY_CAPTURED") {
      order = await fetch(`${PP}/v2/checkout/orders/${encodeURIComponent(orderID)}`, { headers: auth })
        .then((r) => r.json());
    }
    if (order.status !== "COMPLETED") throw new Error("Paiement non terminé");

    const pu = order.purchase_units?.[0] ?? {};
    const cap = pu.payments?.captures?.[0];
    if (!cap || cap.status !== "COMPLETED") throw new Error("Paiement non confirmé par PayPal");
    if (cap.amount?.currency_code !== "USD") throw new Error("Devise invalide");

    const [app, mac, plan] = String(pu.custom_id ?? cap.custom_id ?? "").split("|");
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const { data, error } = await sb.rpc("paypal_activate", {
      p_order: orderID,
      p_app: app,
      p_mac: mac,
      p_plan: plan,
      p_amount: Number(cap.amount.value),
    });
    if (error) throw new Error(error.message);
    return reply({ ok: true, sub: data });
  } catch (e) {
    return reply({ ok: false, error: String((e as Error)?.message ?? e) }, 400);
  }
});
