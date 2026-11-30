import test from "node:test";
import assert from "node:assert/strict";
import worker from "./worker.js";

const secret = "notdev-firefox-worker-test-secret-32chars";
const pathSecret = "a".repeat(64);
const prefix = `/r/${pathSecret}`;
const env = { RELAY_SECRET: secret, RELAY_PATH: pathSecret };

function relayRequest(target, options = {}) {
  return new Request(`https://relay.example${prefix}/v1/relay`, {
    ...options,
    headers: { ...(options.headers || {}), "X-Relay-Secret": secret, "X-Relay-Target": target },
  });
}

test("health endpoint requires header authentication", async () => {
  assert.equal((await worker.fetch(new Request(`https://relay.example${prefix}/health`), env)).status, 401);
  const response = await worker.fetch(new Request(`https://relay.example${prefix}/health`, {
    headers: { "X-Relay-Secret": secret },
  }), env);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(await response.json(), { relay: "notdev-firefox", version: 1, ready: true });
});

test("rejects weak or missing Worker secrets", async () => {
  const response = await worker.fetch(new Request("https://relay.example/health", {
    headers: { "X-Relay-Secret": "short" },
  }), { RELAY_SECRET: "short" });
  assert.equal(response.status, 503);
  const missingPath = await worker.fetch(new Request(`https://relay.example${prefix}/health`, { headers: { "X-Relay-Secret": secret } }), { RELAY_SECRET: secret });
  assert.equal(missingPath.status, 503);
});

test("rejects unapproved hosts and unsafe URL forms", async () => {
  for (const target of [
    "https://evil.example/path",
    "https://accounts.firefox.com.evil.example/path",
    "http://accounts.firefox.com/path",
    "https://user:pass@accounts.firefox.com/path",
    "https://accounts.firefox.com:8443/path",
  ]) assert.equal((await worker.fetch(relayRequest(target), env)).status, 403);
});

test("header relay forwards approved requests and strips relay/client-IP headers", async () => {
  const originalFetch = globalThis.fetch;
  const target = "https://api.accounts.firefox.com/v1/session?lang=en";
  let captured;
  globalThis.fetch = async (input, init) => {
    captured = { url: String(input), init };
    return new Response("upstream-ok", { status: 201, headers: { "X-Upstream": "yes" } });
  };
  try {
    const response = await worker.fetch(relayRequest(target, {
      method: "POST",
      headers: {
        Authorization: "Bearer test-token",
        "X-Forwarded-For": "203.0.113.8",
        "CF-Connecting-IP": "203.0.113.8",
        "X-Relay-Target": "https://evil.example/",
      },
      body: "payload",
    }), env);
    assert.equal(response.status, 201);
    assert.equal(captured.url, target);
    assert.equal(captured.init.method, "POST");
    const headers = new Headers(captured.init.headers);
    assert.equal(headers.get("authorization"), "Bearer test-token");
    for (const name of ["x-forwarded-for", "cf-connecting-ip", "x-relay-secret", "x-relay-target"]) {
      assert.equal(headers.has(name), false, name);
    }
    assert.equal(await response.text(), "upstream-ok");
    assert.equal(response.headers.get("x-notdev-relay"), "1");
  } finally { globalThis.fetch = originalFetch; }
});

test("requires the per-installation random path and rejects query strings", async () => {
  assert.equal((await worker.fetch(new Request("https://relay.example/health", {
    headers: { "X-Relay-Secret": secret },
  }), env)).status, 404);
  assert.equal((await worker.fetch(new Request(`https://relay.example${prefix}/health?secret=${secret}`, {
    headers: { "X-Relay-Secret": secret },
  }), env)).status, 404);
  const wrongPath = await worker.fetch(new Request(`https://relay.example/r/${"b".repeat(64)}/health`, {
    headers: { "X-Relay-Secret": secret },
  }), env);
  assert.equal(wrongPath.status, 404);
});

test("rejects unsupported methods and oversized request bodies", async () => {
  assert.equal((await worker.fetch(relayRequest("https://accounts.firefox.com/", { method: "PUT" }), env)).status, 405);
  const large = await worker.fetch(relayRequest("https://accounts.firefox.com/", {
    method: "POST", body: new Uint8Array(1024 * 1024 + 1),
  }), env);
  assert.equal(large.status, 413);
});

test("enforces optional Cloudflare rate limiting", async () => {
  const response = await worker.fetch(relayRequest("https://accounts.firefox.com/"), {
    ...env, RELAY_RATE_LIMITER: { limit: async () => ({ success: false }) },
  });
  assert.equal(response.status, 429);
});
