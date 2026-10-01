// Revokes the signed-in user's Sign in with Apple tokens during account
// deletion — required by App Review Guideline 5.1.1(v) for apps that offer
// Sign in with Apple. Called by the app (AccountRepository.deleteAccount)
// right before `delete_my_account()`, with a fresh `authorizationCode`
// from re-authenticating with Apple.
//
// Flow: exchange the authorization code for a refresh token
// (POST /auth/token), then revoke that refresh token (POST /auth/revoke).
// Revoking it invalidates the user's Apple tokens for this app and removes
// the app from their Apple ID's "Sign in with Apple" list.
//
// Deployed WITH JWT verification (the default) — only signed-in users can
// call it. Secrets (`supabase secrets set`):
//   SIWA_KEY_ID, SIWA_TEAM_ID, SIWA_CLIENT_ID (the app's bundle id),
//   SIWA_AUTH_KEY (the .p8 contents; the key must have Sign in with Apple
//   enabled — the APNs key FYJFG3Q2P9 does, verified 2026-10-01).

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ status: "error", message: "POST only" }, 405);

  const keyId = Deno.env.get("SIWA_KEY_ID");
  const teamId = Deno.env.get("SIWA_TEAM_ID");
  const clientId = Deno.env.get("SIWA_CLIENT_ID");
  const authKeyPem = Deno.env.get("SIWA_AUTH_KEY");
  if (!keyId || !teamId || !clientId || !authKeyPem) {
    return json({ status: "not_configured" }, 500);
  }

  const payload = await req.json().catch(() => null);
  const code: string | undefined = payload?.authorization_code;
  if (!code) return json({ status: "error", message: "authorization_code required" }, 400);

  const clientSecret = await buildClientSecret({ keyId, teamId, clientId, authKeyPem });

  const tokenResponse = await fetch("https://appleid.apple.com/auth/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ client_id: clientId, client_secret: clientSecret, code, grant_type: "authorization_code" }),
  });
  const tokenBody = await tokenResponse.json().catch(() => ({}));
  const refreshToken: string | undefined = tokenBody.refresh_token;
  const accessToken: string | undefined = tokenBody.access_token;
  if (!tokenResponse.ok || (!refreshToken && !accessToken)) {
    return json({ status: "error", step: "token", apple: tokenBody }, 502);
  }

  const revokeResponse = await fetch("https://appleid.apple.com/auth/revoke", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: clientId,
      client_secret: clientSecret,
      token: refreshToken ?? accessToken!,
      token_type_hint: refreshToken ? "refresh_token" : "access_token",
    }),
  });
  if (!revokeResponse.ok) {
    return json({ status: "error", step: "revoke", http: revokeResponse.status, apple: await revokeResponse.text() }, 502);
  }
  return json({ status: "ok" }, 200);
});

/// ES256 client secret JWT Apple requires for /auth/token and /auth/revoke.
async function buildClientSecret(args: { keyId: string; teamId: string; clientId: string; authKeyPem: string }): Promise<string> {
  const base64 = args.authKeyPem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const header = base64url(JSON.stringify({ alg: "ES256", kid: args.keyId }));
  const claims = base64url(JSON.stringify({
    iss: args.teamId,
    iat: now,
    exp: now + 300,
    aud: "https://appleid.apple.com",
    sub: args.clientId,
  }));
  const input = `${header}.${claims}`;
  const signature = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(input)),
  );
  return `${input}.${base64url(String.fromCharCode(...signature))}`;
}

function base64url(binary: string): string {
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}
