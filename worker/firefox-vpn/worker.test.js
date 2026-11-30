import test from "node:test";
import assert from "node:assert/strict";

import worker from "./worker.js";

const secret = "notdev-firefox-worker-test-secret";
const env = { RELAY_SECRET: secret };

function queryRequest(target, options = {}) {
  const url = new URL("https://relay.example/");
  url.searchParams.set("secret", secret);
  url.searchParams.set("url", target);
  return new Request(url, options);
}

test("public health endpoint exposes only basic readiness", async () => {
  const response = await worker.fetch(new Request("https://relay.example/health"), {});
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(await response.json(), {
    service: "notdev-firefox-relay",
    status: "ok",
    version: 2,
  });
});

test("query health endpoint requires the configured secret", async () => {
  const bad = new URL("https://relay.example/");
  bad.searchParams.set("health", "1");
  bad.searchParams.set("secret", "wrong-secret");
  assert.equal((await worker.fetch(new Request(bad), env)).status, 401);

  const good = new URL("https://relay.example/");
  good.searchParams.set("health", "1");
  good.searchParams.set("secret", secret);
  const response = await worker.fetch(new Request(good), env);
  assert.equal(response.status, 200);
  assert.equal((await response.json()).ready, true);
});

test("rejects unapproved hosts and lookalike suffixes", async () => {
  for (const target of [
    "https://evil.example/path",
    "https://accounts.firefox.com.evil.example/path",
  ]) {
    const response = await worker.fetch(queryRequest(target), env);
    assert.equal(response.status, 403);
  }
});

test("query relay forwards only approved requests and strips relay/client IP headers", async () => {
  const originalFetch = globalThis.fetch;
  const target = "https://api.accounts.firefox.com/v1/session?lang=en";
  let captured;
  globalThis.fetch = async (input, init) => {
    captured = { url: String(input), init };
    return new Response("upstream-ok", { status: 201, headers: { "X-Upstream": "yes" } });
  };
  try {
    const request = queryRequest(target, {
      method: "POST",
      headers: {
        Authorization: "Bearer test-token",
        "X-Forwarded-For": "203.0.113.8",
        "CF-Connecting-IP": "203.0.113.8",
        "X-Relay-Secret": "spoofed",
        "X-Relay-Target": "https://evil.example/",
      },
      body: "payload",
    });
    const response = await worker.fetch(request, env);
    assert.equal(response.status, 201);
    assert.equal(captured.url, target);
    assert.equal(captured.init.method, "POST");
    const headers = new Headers(captured.init.headers);
    assert.equal(headers.get("authorization"), "Bearer test-token");
    for (const name of [
      "x-forwarded-for",
      "cf-connecting-ip",
      "x-relay-secret",
      "x-relay-target",
    ]) {
      assert.equal(headers.has(name), false, name);
    }
    assert.equal(await response.text(), "upstream-ok");
    assert.equal(response.headers.get("x-arman-relay"), "1");
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test("header relay requires a valid secret and approved target", async () => {
  const bad = new Request("https://relay.example/v1/relay", {
    method: "GET",
    headers: {
      "X-Relay-Secret": "wrong-secret",
      "X-Relay-Target": "https://accounts.firefox.com/",
    },
  });
  assert.equal((await worker.fetch(bad, env)).status, 401);

  const good = new Request("https://relay.example/v1/relay", {
    method: "GET",
    headers: {
      "X-Relay-Secret": secret,
      "X-Relay-Target": "https://accounts.firefox.com/",
    },
  });
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async () => new Response("ok", { status: 200 });
  try {
    const response = await worker.fetch(good, env);
    assert.equal(response.status, 200);
    assert.equal(await response.text(), "ok");
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test("rejects unsupported methods and oversized request bodies", async () => {
  const target = "https://accounts.firefox.com/";
  const put = await worker.fetch(queryRequest(target, { method: "PUT" }), env);
  assert.equal(put.status, 405);

  const large = await worker.fetch(
    queryRequest(target, {
      method: "POST",
      body: new Uint8Array(1024 * 1024 + 1),
    }),
    env,
  );
  assert.equal(large.status, 413);
});
