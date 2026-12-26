import assert from "node:assert/strict";
import { test } from "node:test";
import { handle } from "./index.js";

const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
const pkcs8 = Buffer.from(await crypto.subtle.exportKey("pkcs8", pair.privateKey)).toString("base64");
const env = {
  APPLE_TEAM_ID: "TEAM123456", APPLE_KEY_ID: "KEY1234567", APPLE_CLIENT_IDS: "com.heychomp.ios, com.heychomp.mac",
  APPLE_PRIVATE_KEY: `-----BEGIN PRIVATE KEY-----\n${pkcs8.match(/.{1,64}/g).join("\n")}\n-----END PRIVATE KEY-----`,
};
const post = (body, raw = false) =>
  new Request("https://example.test", { method: "POST", body: raw ? body : JSON.stringify(body) });
const valid = { client: "com.heychomp.ios", code: "c123.0.abc-def_G" };

/// Apple de mentira: guarda os pedidos e devolve as respostas na ordem.
function apple(...answers) {
  const calls = [];
  const fetchApple = async (url, options) => {
    calls.push({ url, fields: Object.fromEntries(new URLSearchParams(options.body)) });
    const next = answers.shift();
    if (next instanceof Error) throw next;
    return new Response(next.body === undefined ? null : JSON.stringify(next.body), { status: next.status });
  };
  return { calls, fetchApple };
}

test("troca o código e revoga o refresh token com um client_secret assinado", async () => {
  const { calls, fetchApple } = apple({ status: 200, body: { refresh_token: "r1", access_token: "a1" } }, { status: 200 });
  const answer = await handle(post(valid), env, fetchApple);
  assert.equal(answer.status, 204);
  assert.equal(await answer.text(), "");
  assert.deepEqual(calls.map((call) => call.url), ["https://appleid.apple.com/auth/token", "https://appleid.apple.com/auth/revoke"]);
  assert.equal(calls[0].fields.code, valid.code);
  assert.equal(calls[0].fields.grant_type, "authorization_code");
  assert.equal(calls[1].fields.token, "r1");
  assert.equal(calls[1].fields.token_type_hint, "refresh_token");

  const [header, payload, signature] = calls[1].fields.client_secret.split(".");
  const decode = (part) => JSON.parse(Buffer.from(part, "base64url"));
  assert.deepEqual(decode(header), { alg: "ES256", kid: "KEY1234567", typ: "JWT" });
  const claims = decode(payload);
  assert.equal(claims.iss, "TEAM123456");
  assert.equal(claims.sub, "com.heychomp.ios");
  assert.equal(claims.aud, "https://appleid.apple.com");
  assert.equal(claims.exp - claims.iat, 300);
  assert.ok(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey,
    Buffer.from(signature, "base64url"), new TextEncoder().encode(`${header}.${payload}`)));
});

test("aceita a chave numa linha só, com \\n escrito por extenso", async () => {
  const { fetchApple } = apple({ status: 200, body: { access_token: "a1" } }, { status: 200 });
  const oneLine = { ...env, APPLE_PRIVATE_KEY: env.APPLE_PRIVATE_KEY.replace(/\n/g, "\\n") };
  assert.equal((await handle(post(valid), oneLine, fetchApple)).status, 204);
});

test("recusa pedidos inválidos sem falar com a Apple", async () => {
  const { calls, fetchApple } = apple();
  const cases = [
    [new Request("https://example.test"), 405],
    [post("{", true), 400],
    [post("null", true), 400],
    [post({ client: valid.client }), 400],
    [post({ ...valid, code: "a b&token=x" }), 400],
    [post({ ...valid, code: "x".repeat(5000) }), 400],
    [post({ ...valid, client: "com.outro.app" }), 403],
  ];
  for (const [request, status] of cases) assert.equal((await handle(request, env, fetchApple)).status, status);
  assert.equal((await handle(post(valid), {}, fetchApple)).status, 500);
  assert.equal(calls.length, 0);
});

test("uma conexão que cai no meio vira erro 400, sem falar com a Apple", async () => {
  const { calls, fetchApple } = apple();
  const body = new ReadableStream({
    start(controller) { controller.enqueue(new TextEncoder().encode('{"client":')); },
    pull(controller) { controller.error(new Error("caiu")); },
  });
  const request = new Request("https://example.test", { method: "POST", body, duplex: "half" });
  assert.equal((await handle(request, env, fetchApple)).status, 400);
  assert.equal(calls.length, 0);
});

test("nunca responde 204 quando a Apple não revogou", async () => {
  const tokens = { status: 200, body: { refresh_token: "r1" } };
  const cases = [
    [[{ status: 400, body: { error: "invalid_grant" } }], 400, "invalid_code"],
    [[{ status: 400, body: { error: "invalid_client" } }], 502, "apple_unavailable"],
    [[{ status: 200, body: {} }], 502, "apple_unavailable"],
    [[tokens, { status: 400, body: { error: "invalid_request" } }], 502, "apple_unavailable"],
    [[tokens, new Error("offline")], 502, "apple_unavailable"],
    [[new Error("offline")], 502, "apple_unavailable"],
  ];
  for (const [answers, status, error] of cases) {
    const answer = await handle(post(valid), env, apple(...answers).fetchApple);
    assert.equal(answer.status, status);
    assert.deepEqual(await answer.json(), { error });
  }
});

test("uma chave quebrada vira erro, sem detalhes na resposta", async () => {
  const answer = await handle(post(valid), { ...env, APPLE_PRIVATE_KEY: "quebrada" }, apple().fetchApple);
  assert.equal(answer.status, 502);
  assert.deepEqual(await answer.json(), { error: "apple_unavailable" });
});
