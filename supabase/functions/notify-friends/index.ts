// Phase 6 — push fan-out. Triggered by a Database Webhook (see
// supabase/migrations/00005_notify_friends_webhook.sql) on every INSERT
// into `instants`: looks up the poster's accepted friends, finds their
// registered device tokens, and sends each a silent
// (content-available: 1) APNs push so their app can refresh the App
// Group cache and reload the widget without anyone opening the app.
//
// Requires three secrets, set via `supabase secrets set` (not committed
// here — see CLAUDE.md "Deployment"), none of which exist yet (no paid
// Apple Developer Program membership — see "Apple Developer Account
// Timing"):
//   APNS_KEY_ID    — the .p8 Auth Key's Key ID, from App Store Connect
//   APNS_TEAM_ID   — the Apple Developer team ID
//   APNS_AUTH_KEY  — the .p8 file's contents (PEM), as a single string
// Until those exist, this function detects it's unconfigured and no-ops
// with a 200, so wiring the Database Webhook up early doesn't break
// anything — see CLAUDE.md's Phase 6 changelog entry.
//
// Deploy with JWT verification off — the call comes from Postgres
// (pg_net) on every insert, not a signed-in user:
//   supabase functions deploy notify-friends --no-verify-jwt

import { createClient } from "npm:@supabase/supabase-js@2";

const APNS_TOPIC = "com.berkegenckaya.instants";

Deno.serve(async (req) => {
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const authKeyPem = Deno.env.get("APNS_AUTH_KEY");

  if (!keyId || !teamId || !authKeyPem) {
    return json({ status: "not_configured", message: "APNs secrets not set yet — see CLAUDE.md Apple Developer Account Timing" }, 200);
  }

  const payload = await req.json().catch(() => null);
  const instant = payload?.record;
  if (!instant?.user_id) {
    return json({ status: "ignored", message: "No instants row in webhook payload" }, 200);
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    // Service role — this function runs server-side and intentionally
    // needs to read across users (friends' tokens), which RLS would
    // otherwise block. Never exposed to any client.
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
  );

  const posterId: string = instant.user_id;

  const { data: friendships, error: friendshipsError } = await supabase
    .from("friendships")
    .select("requester_id, addressee_id")
    .eq("status", "accepted")
    .or(`requester_id.eq.${posterId},addressee_id.eq.${posterId}`);

  if (friendshipsError) {
    return json({ status: "error", message: friendshipsError.message }, 500);
  }

  const friendIds = (friendships ?? []).map((f) =>
    f.requester_id === posterId ? f.addressee_id : f.requester_id
  );
  if (friendIds.length === 0) {
    return json({ status: "ok", sent: 0, reason: "poster has no accepted friends" }, 200);
  }

  const { data: tokens, error: tokensError } = await supabase
    .from("device_tokens")
    .select("token, environment")
    .in("user_id", friendIds);

  if (tokensError) {
    return json({ status: "error", message: tokensError.message }, 500);
  }

  const jwt = await buildApnsJwt({ keyId, teamId, authKeyPem });

  const results = await Promise.allSettled(
    (tokens ?? []).map((t) => sendSilentPush({ token: t.token, environment: t.environment, jwt }))
  );
  const sent = results.filter((r) => r.status === "fulfilled").length;

  return json({ status: "ok", sent, attempted: results.length }, 200);
});

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

async function sendSilentPush(args: { token: string; environment: string; jwt: string }): Promise<void> {
  const host = args.environment === "production"
    ? "https://api.push.apple.com"
    : "https://api.sandbox.push.apple.com";

  const response = await fetch(`${host}/3/device/${args.token}`, {
    method: "POST",
    headers: {
      "authorization": `bearer ${args.jwt}`,
      "apns-topic": APNS_TOPIC,
      "apns-push-type": "background",
      "apns-priority": "5",
      "content-type": "application/json",
    },
    // content-available: 1, no alert/sound/badge — a silent push whose
    // only job is to wake the app so it can sync and reload the widget.
    body: JSON.stringify({ aps: { "content-available": 1 } }),
  });

  if (!response.ok) {
    throw new Error(`APNs rejected push: ${response.status} ${await response.text()}`);
  }
}

/// Builds the ES256-signed JWT APNs' token-based auth requires. Hand-
/// rolled via Web Crypto (available natively in Deno) rather than a
/// dependency — this is the entire JWT, no external package needed.
async function buildApnsJwt(args: { keyId: string; teamId: string; authKeyPem: string }): Promise<string> {
  const header = base64url(JSON.stringify({ alg: "ES256", kid: args.keyId }));
  const claims = base64url(JSON.stringify({ iss: args.teamId, iat: Math.floor(Date.now() / 1000) }));
  const signingInput = `${header}.${claims}`;

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(args.authKeyPem),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(signingInput)
  );

  return `${signingInput}.${base64url(new Uint8Array(signature))}`;
}

function base64url(input: string | Uint8Array): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

function pemToDer(pem: string): ArrayBuffer {
  const base64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\s+/g, "");
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}
