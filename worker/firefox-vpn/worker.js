/**
 * NotDev Firefox VPN control-plane relay.
 * Authentication and target URLs are header-only; neither appears in URL logs.
 * Required Cloudflare secret bindings: RELAY_SECRET (32+ characters) and RELAY_PATH (64 hex characters).
 * Optional Cloudflare Rate Limiting binding: RELAY_RATE_LIMITER.
 */
const MAX_REQUEST_BYTES = 1024 * 1024;
const RELAY_PATH_PATTERN = /^[a-f0-9]{64}$/;
const MAX_TARGET_LENGTH = 8192;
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
  "forwarded", "x-forwarded-for", "x-forwarded-host", "x-forwarded-proto",
  "x-forwarded-port", "x-forwarded-server", "x-real-ip", "x-client-ip",
  "x-cluster-client-ip", "x-originating-ip", "x-remote-ip", "x-remote-addr",
  "true-client-ip", "cf-connecting-ip", "cf-ipcountry", "cf-ray", "cf-visitor",
  "x-relay-secret", "x-relay-target",
]);

function textResponse(message, status, extra = {}) {
  return new Response(message, {
    status,
    headers: {
      "Cache-Control": "no-store",
      "Content-Type": "text/plain; charset=utf-8",
      "X-Content-Type-Options": "nosniff",
      "Referrer-Policy": "no-referrer",
      ...extra,
    },
  });
}

function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function validTarget(raw) {
  if (typeof raw !== "string" || raw.length === 0 || raw.length > MAX_TARGET_LENGTH) return null;
  let target;
  try { target = new URL(raw); } catch { return null; }
  if (target.protocol !== "https:" || target.username || target.password ||
      (target.port && target.port !== "443") || target.hash ||
      !ALLOWED_HOSTS.has(target.hostname.toLowerCase())) return null;
  return target;
}

async function readBoundedBody(request) {
  const declared = Number(request.headers.get("content-length") || 0);
  if (Number.isFinite(declared) && declared > MAX_REQUEST_BYTES) throw new Error("body_too_large");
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

async function rateLimit(request, env) {
  if (!env.RELAY_RATE_LIMITER || typeof env.RELAY_RATE_LIMITER.limit !== "function") return true;
  const key = request.headers.get("cf-connecting-ip") || "unknown";
  const result = await env.RELAY_RATE_LIMITER.limit({ key });
  return result.success === true;
}

function healthResponse() {
  return Response.json(
    { relay: "notdev-firefox", version: 1, ready: true },
    { headers: { "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer" } },
  );
}

async function forward(request, target) {
  if (!ALLOWED_METHODS.has(request.method)) {
    return textResponse("Method not allowed", 405, { Allow: "GET, HEAD, POST" });
  }
  let body;
  try {
    body = request.method === "GET" || request.method === "HEAD" ? undefined : await readBoundedBody(request);
  } catch (error) {
    return error?.message === "body_too_large"
      ? textResponse("Request body exceeds 1 MiB", 413)
      : textResponse("Invalid request body", 400);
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
    headers.set("X-NotDev-Relay", "1");
    headers.set("Referrer-Policy", "no-referrer");
    return new Response(upstream.body, { status: upstream.status, statusText: upstream.statusText, headers });
  } catch {
    return textResponse("Mozilla upstream is unavailable", 502, { "X-Relay-Error": "upstream request failed" });
  }
}

export default {
  async fetch(request, env) {
    const incoming = new URL(request.url);
    if (!env.RELAY_SECRET || env.RELAY_SECRET.length < 32 ||
        !env.RELAY_PATH || !RELAY_PATH_PATTERN.test(env.RELAY_PATH)) {
      return textResponse("Relay is not configured securely", 503);
    }
    const prefix = `/r/${env.RELAY_PATH}`;
    const healthPath = `${prefix}/health`;
    const relayPath = `${prefix}/v1/relay`;
    if (incoming.search || (incoming.pathname !== healthPath && incoming.pathname !== relayPath)) {
      return textResponse("Not found", 404);
    }
    if (incoming.pathname === healthPath && request.method !== "GET" && request.method !== "HEAD") {
      return textResponse("Method not allowed", 405, { Allow: "GET, HEAD" });
    }
    if (!constantTimeEqual(request.headers.get("x-relay-secret") || "", env.RELAY_SECRET)) {
      return textResponse("Unauthorized", 401);
    }
    if (incoming.pathname === healthPath) return healthResponse();

    let allowed;
    try { allowed = await rateLimit(request, env); } catch { return textResponse("Rate limiter unavailable", 503); }
    if (!allowed) return textResponse("Too many requests", 429);
    const target = validTarget(request.headers.get("x-relay-target"));
    if (!target) return textResponse("Target host or URL is not allowed", 403);
    return forward(request, target);
  },
};
