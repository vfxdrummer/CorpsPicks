// Deletes the signed-in player's account and disconnects Sign in with Apple.
//
// The app asks Apple for a fresh one-time code just before calling this, so no Apple tokens are ever stored.
// Deleting always goes ahead, even when Apple can't be reached or isn't set up. `revoked` says which happened.
//
// Secrets: APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY (the whole .p8 file). APPLE_CLIENT_ID is optional.
// Deployed with verify_jwt off, because it checks the player's session itself below.

const APPLE = "https://appleid.apple.com";
const env = (name: string) => Deno.env.get(name)?.trim() ?? "";
const clientID = () => env("APPLE_CLIENT_ID") || "com.TimIos.CorpsPicks";

const reply = (status: number, body: unknown) => Response.json(body, { status });
// The app shows messages whose code starts with PT.
const refuse = (status: number, message: string) => reply(status, { code: `PT${status}`, message });

const base64url = (data: Uint8Array) =>
  btoa(String.fromCharCode(...data)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");

/** The short-lived signed token that proves to Apple who is asking. */
async function clientSecret(): Promise<string> {
  const pem = env("APPLE_PRIVATE_KEY").replace(/-----[^-]+-----|\\n|\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8", Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"],
  );
  const now = Math.floor(Date.now() / 1000);
  const part = (value: unknown) => base64url(new TextEncoder().encode(JSON.stringify(value)));
  const unsigned = part({ alg: "ES256", kid: env("APPLE_KEY_ID") }) + "." +
    part({ iss: env("APPLE_TEAM_ID"), iat: now, exp: now + 300, aud: APPLE, sub: clientID() });
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned),
  );
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

function apple(path: string, secret: string, fields: Record<string, string>): Promise<Response> {
  return fetch(APPLE + path, {
    method: "POST",
    body: new URLSearchParams({ client_id: clientID(), client_secret: secret, ...fields }),
    signal: AbortSignal.timeout(8000),
  });
}

/** Trades the one-time code for a token that can be revoked. Nil when that isn't possible. */
async function exchange(code: string) {
  if (!env("APPLE_TEAM_ID") || !env("APPLE_KEY_ID") || !env("APPLE_PRIVATE_KEY")) {
    console.error("Apple secrets are missing, so Sign in with Apple can't be disconnected");
    return null;
  }
  try {
    const secret = await clientSecret();
    const response = await apple("/auth/token", secret, { code, grant_type: "authorization_code" });
    const body = await response.json();
    if (!response.ok) {
      console.error("Apple refused the code:", response.status, body.error);
      return null;
    }
    // Straight from Apple over TLS, so the contents can be read without checking the signature.
    const payload = body.id_token.split(".")[1].replaceAll("-", "+").replaceAll("_", "/");
    return { secret, token: body.refresh_token as string, subject: JSON.parse(atob(payload)).sub as string };
  } catch (error) {
    console.error("Couldn't exchange the code:", (error as Error).name);
    return null;
  }
}

async function revoke(grant: { secret: string; token: string }): Promise<boolean> {
  try {
    const response = await apple("/auth/revoke", grant.secret, { token: grant.token, token_type_hint: "refresh_token" });
    if (!response.ok) console.error("Apple refused to revoke:", response.status);
    return response.ok;
  } catch (error) {
    console.error("Couldn't revoke:", (error as Error).name);
    return false;
  }
}

Deno.serve(async (request: Request) => {
  if (request.method !== "POST") return refuse(405, "Not allowed");

  // The caller's own session decides whose account this is.
  const headers = {
    apikey: request.headers.get("apikey") ?? "",
    Authorization: request.headers.get("Authorization") ?? "",
    "Content-Type": "application/json",
  };
  if (!headers.Authorization) return refuse(401, "Sign in again to continue.");
  const session = await fetch(`${env("SUPABASE_URL")}/auth/v1/user`, { headers });
  if (session.status >= 500) return refuse(503, "Something went wrong. Try again in a moment.");
  if (!session.ok) return refuse(401, "Sign in again to continue.");
  const user = await session.json();
  const appleID = user.identities?.find((identity: { provider: string }) => identity.provider === "apple")
    ?.identity_data?.sub as string | undefined;

  const { code } = await request.json().catch(() => ({}));
  const grant = appleID && typeof code === "string" && code.length > 0 && code.length < 2000 ? await exchange(code) : null;
  if (grant && grant.subject !== appleID) {
    return refuse(409, "That's a different Apple Account from the one you play with.");
  }

  // Runs as the player, so the database applies its own rules, such as refusing to delete an admin.
  const deletion = await fetch(`${env("SUPABASE_URL")}/rest/v1/rpc/delete_account`, { method: "POST", headers, body: "{}" });
  if (!deletion.ok) {
    console.error("Deletion failed:", deletion.status);
    return reply(deletion.status, await deletion.json().catch(() => ({})));
  }
  return reply(200, { revoked: appleID ? (grant ? await revoke(grant) : false) : true });
});
