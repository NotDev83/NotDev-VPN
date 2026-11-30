/**
 * NotDev Firefox VPN control-plane relay (Cloudflare Workers).
 *
 * Supports the Mozilla/Arman API-relay contract (?secret=...&url=...)
 * and NotDev's explicit header contract (/v1/relay).
 * This Worker is never a browsing proxy and never carries VPN user traffic.
 *
 * Required Cloudflare Worker secret binding: RELAY_SECRET
 *
 * Mozilla/Arman API relay:
 *   GET <worker-url>/?secret=<secret>&health=1
 *   GET|HEAD|POST <worker-url>/?secret=<secret>&url=<encoded-https-target>
 *
 * NotDev header relay:
 *   GET|HEAD|POST <worker-url>/v1/relay
 *     X-Relay-Secret: <secret>
 *     X-Relay-Target: https://<approved-host>/<path>
 */

const MAX_REQUEST_BYTES = 1024 * 1024;
const ALLOWED_METHODS = new Set(["GET", "HEAD", "POST"]);
const ALLOWED_HOSTS = new Set([
  "accounts.firefox.com",
  "api.accounts.firefox.com",
  "vpn.mozilla.org",
  "firefox.settings.services.mozilla.com",
  "product-details.mozilla.org",
]);

const HOP_BY_HOP = new Set([
  "connection", "content-length", "host", "keep-alive",
  "proxy-authenticate", "proxy-authorization", "proxy-connection", "te", "trailer",
  "transfer-encoding", "upgrade",
  "forwarded", "x-forwarded-for", "x-forwarded-host",
  "x-forwarded-proto", "x-forwarded-port", "x-forwarded-server",
  "x-real-ip", "x-client-ip", "x-cluster-client-ip", "x-originating-ip",
  "x-remote-ip", "x-remote-addr", "true-client-ip",
  "cf-connecting-ip", "cf-ipcountry", "cf-ray", "cf-visitor",
  "x-relay-secret", "x-relay-target",
]);

function textResponse(message, status, extra = {}) {
  return new Response(message, {
    status,
    headers: {
      "Cache-Control": "no-store",
      "Content-Type": "text/plain; charset=utf-8",
      "X-Content-Type-Options": "nosniff",
      ...extra,
    },
  });
}

function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) {
    return false;
  }
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function readBoundedBody(request) {
  const declared = Number(request.headers.get("content-length") || 0);
  if (declared > MAX_REQUEST_BYTES) throw new Error("body_too_large");
  if (!request.body) return undefined;

  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > MAX_REQUEST_BYTES) {
        await reader.cancel();
        throw new Error("body_too_large");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }

  const body = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    body.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return body;
}

function safeUpstreamHeaders(requestHeaders) {
  const headers = new Headers();
  for (const [name, value] of requestHeaders) {
    const lower = name.toLowerCase();
    if (HOP_BY_HOP.has(lower) || lower.startsWith("cf-")) continue;
    headers.append(name, value);
  }
  headers.delete("accept-encoding");
  return headers;
}

function validTarget(raw) {
  let target;
  try {
    target = new URL(raw || "");
  } catch {
    return null;
  }
  if (target.protocol !== "https:" ||
      target.username || target.password ||
      (target.port && target.port !== "443") ||
      target.hash ||
      !ALLOWED_HOSTS.has(target.hostname.toLowerCase())) {
    return null;
  }
  return target;
}

function healthResponse() {
  // Arman's relay tester validates these exact fields.
  return Response.json(
    { relay: "arman-vpn", version: 1, ready: true },
    { headers: { "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff" } },
  );
}

async function forward(request, target, env) {
  if (!ALLOWED_METHODS.has(request.method)) {
    return textResponse("Method not allowed", 405, { Allow: "GET, HEAD, POST" });
  }

  let body;
  try {
    body = request.method === "GET" || request.method === "HEAD"
      ? undefined
      : await readBoundedBody(request);
  } catch (error) {
    if (error?.message === "body_too_large") {
      return textResponse("Request body exceeds 1 MiB", 413);
    }
    return textResponse("Invalid request body", 400);
  }

  try {
    const upstream = await fetch(target.toString(), {
      method: request.method,
      headers: safeUpstreamHeaders(request.headers),
      body,
      redirect: "manual",
      signal: AbortSignal.timeout(20000),
    });

    const headers = new Headers(upstream.headers);
    for (const name of [...headers.keys()]) {
      const lower = name.toLowerCase();
      if (HOP_BY_HOP.has(lower) || lower.startsWith("cf-")) headers.delete(name);
    }
    headers.set("Cache-Control", "no-store");
    headers.set("X-Arman-Relay", "1");
    headers.set("X-NotDev-Relay", "1");
    return new Response(upstream.body, {
      status: upstream.status,
      statusText: upstream.statusText,
      headers,
    });
  } catch {
    return textResponse("Mozilla upstream is unavailable", 502, {
      "X-Relay-Error": "upstream request failed",
    });
  }
}

export default {
  async fetch(request, env) {
    const incoming = new URL(request.url);
    const isHeaderMode = incoming.pathname === "/v1/relay";
    const isMozillaMode = incoming.pathname === "/" || incoming.pathname === "";

    if (incoming.pathname === "/health") {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return textResponse("Method not allowed", 405, { Allow: "GET, HEAD" });
      }
      return Response.json(
        { service: "notdev-firefox-relay", status: "ok", version: 2 },
        { headers: { "Cache-Control": "no-store" } },
      );
    }

    if (!isHeaderMode && !isMozillaMode) return textResponse("Not found", 404);

    const secret = isHeaderMode
      ? request.headers.get("x-relay-secret") || ""
      : incoming.searchParams.get("secret") || "";
    if (!env.RELAY_SECRET || !constantTimeEqual(secret, env.RELAY_SECRET)) {
      return textResponse("Unauthorized", 401, {
        "X-Relay-Error": env.RELAY_SECRET ? "wrong secret" : "no secret is set in the relay",
      });
    }

    if (isMozillaMode && incoming.searchParams.get("health") === "1") {
      if (request.method !== "GET") {
        return textResponse("health requires GET", 405, { Allow: "GET" });
      }
      return healthResponse();
    }

    const target = validTarget(
      isHeaderMode
        ? request.headers.get("x-relay-target")
        : incoming.searchParams.get("url"),
    );
    if (!target) return textResponse("Target host or URL is not allowed", 403);

    return forward(request, target, env);
  },
};
