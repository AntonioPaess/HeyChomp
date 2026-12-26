// Revoga o login com a Apple quando a pessoa apaga a conta no HeyChomp.
//
// O app não pode revogar sozinho: o pedido à Apple é assinado com a chave .p8 da conta de
// desenvolvedor, que nunca pode ir dentro do app. Esta função faz só isso. Não tem banco,
// não guarda nada e não registra código, token nem identificador.
//
// Padrão Web (Request, Response, WebCrypto), sem dependências.

const APPLE = "https://appleid.apple.com";
const MAX_BODY = 4096;
const TIMEOUT_MS = 10_000;

const reply = (status, error) =>
  new Response(error ? JSON.stringify({ error }) : null, {
    status,
    headers: { "cache-control": "no-store", ...(error && { "content-type": "application/json" }) },
  });

const base64url = (bytes) =>
  btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

/// O client_secret que a Apple pede: um JWT ES256 que vale 5 minutos.
export async function clientSecret({ teamID, keyID, privateKey }, clientID, now = Date.now()) {
  const pem = privateKey.replace(/\\n/g, "\n").replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (character) => character.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const encode = (value) => base64url(new TextEncoder().encode(JSON.stringify(value)));
  const issued = Math.floor(now / 1000);
  const unsigned = `${encode({ alg: "ES256", kid: keyID, typ: "JWT" })}.${encode({
    iss: teamID, iat: issued, exp: issued + 300, aud: APPLE, sub: clientID,
  })}`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned));
  return `${unsigned}.${base64url(signature)}`;
}

/// Lê o corpo até o limite, sem confiar no Content-Length.
async function readBody(request) {
  if (!request.body) return null;
  // Conexão que cai no meio também é pedido inválido, nunca uma exceção solta.
  try {
    const reader = request.body.getReader();
    const decoder = new TextDecoder();
    let size = 0, text = "";
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_BODY) { await reader.cancel(); return null; }
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode()); } catch { return null; }
}

/// POST { "client": "<bundle id>", "code": "<código de autorização>" } → 204 quando revogou.
///
/// O código é de uso único, vale 5 minutos e só sai de uma confirmação da própria pessoa:
/// é ele que prova o direito de revogar, por isso não há outra autenticação aqui.
export async function handle(request, env, fetchApple = fetch) {
  if (request.method !== "POST") return reply(405, "method_not_allowed");
  const settings = { teamID: env.APPLE_TEAM_ID, keyID: env.APPLE_KEY_ID, privateKey: env.APPLE_PRIVATE_KEY };
  const clients = (env.APPLE_CLIENT_IDS ?? "").split(",").map((id) => id.trim()).filter(Boolean);
  if (!settings.teamID || !settings.keyID || !settings.privateKey || !clients.length) return reply(500, "not_configured");

  const body = await readBody(request);
  const client = body?.client, code = body?.code;
  if (typeof client !== "string" || typeof code !== "string" || !/^[\w.\-]{1,1024}$/.test(code)) return reply(400, "invalid_request");
  if (!clients.includes(client)) return reply(403, "unknown_client");

  try {
    const secret = await clientSecret(settings, client);
    const post = (path, fields) =>
      fetchApple(`${APPLE}${path}`, {
        method: "POST",
        headers: { "content-type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ client_id: client, client_secret: secret, ...fields }).toString(),
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });

    const exchange = await post("/auth/token", { code, grant_type: "authorization_code" });
    const tokens = await exchange.json().catch(() => ({}));
    // Só "invalid_grant" é culpa do código (vencido ou já usado); o resto é configuração ou a Apple.
    if (!exchange.ok) return tokens.error === "invalid_grant" ? reply(400, "invalid_code") : reply(502, "apple_unavailable");

    const token = tokens.refresh_token ?? tokens.access_token;
    if (!token) return reply(502, "apple_unavailable");
    const revoked = await post("/auth/revoke", {
      token, token_type_hint: tokens.refresh_token ? "refresh_token" : "access_token",
    });
    return revoked.ok ? reply(204) : reply(502, "apple_unavailable");
  } catch {
    return reply(502, "apple_unavailable");
  }
}

export default { fetch: (request, env) => handle(request, env ?? globalThis.process?.env ?? {}) };
