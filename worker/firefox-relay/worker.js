/**
 * NotDev Firefox VPN control-plane relay (Cloudflare Workers).
 *
 * This relay is ONLY for Mozilla control-plane/API requests. It is not a
 * general-purpose web proxy and must never carry tunneled user traffic.
 *
 * Required Worker secret binding: RELAY_SECRET (generate >= 32 random bytes).
 *
 * Protocol:
 *   GET  /health
 *   GET|HEAD|POST /v1/relay
 *     X-Relay-Secret: <RELAY_SECRET>
 *     X-Relay-Target: https://<approved-mozilla-host>/<path>?...
 *
 * The target URL is carried in a header, never in the request URL/query.
 * For POST, the original request body is forwarded unchanged.
 */

const MAX_REQUEST_BYTES = 1024 * 1024; // 1 MiB
const ALLOWED_METHODS = new Set(["GET", "HEAD", "POST"]);
const ALLOWED_HOSTS = new Set([
  "accounts.firefox.com",
  "api.accounts.firefox.com",
  "vpn.mozilla.org",
  "firefox.settings.services.mozilla.com",
]);

const HOP_BY_HOP = new Set([
  "connection", "content-length", "host", "keep-alive",
  "proxy-authenticate", "proxy-authorization", "te", "trailer",
  "transfer-encoding", "upgrade",
  "forwarded", "x-forwarded-for", "x-forwarded-host",
  "x-forwarded-proto", "x-real-ip", "true-client-ip",
  "cf-connecting-ip", "cf-ipcountry", "cf-ray", "cf-visitor",
  "x-relay-secret", "x-relay-target",
]);

function response(message, status, extra = {}) {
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
      target.port && target.port !== "443" ||
      target.hash ||
      !ALLOWED_HOSTS.has(target.hostname.toLowerCase())) {
    return null;
  }
  return target;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/health") {
      if (request.method !== "GET" && request.method !== "HEAD") {
        return response("Method not allowed", 405, { Allow: "GET, HEAD" });
      }
      return Response.json(
        { service: "notdev-firefox-relay", status: "ok", version: 1 },
        { headers: { "Cache-Control": "no-store" } },
      );
    }

    if (url.pathname !== "/v1/relay") return response("Not found", 404);
    if (!env.RELAY_SECRET || !constantTimeEqual(
      request.headers.get("x-relay-secret") || "",
      env.RELAY_SECRET,
    )) {
      return response("Unauthorized", 401);
    }

    if (!ALLOWED_METHODS.has(request.method)) {
      return response("Method not allowed", 405, { Allow: "GET, HEAD, POST" });
    }

    const target = validTarget(request.headers.get("x-relay-target"));
    if (!target) return response("Target host or URL is not allowed", 403);

    let body;
    try {
      body = request.method === "GET" || request.method === "HEAD"
        ? undefined
        : await readBoundedBody(request);
    } catch (error) {
      if (error?.message === "body_too_large") {
        return response("Request body exceeds 1 MiB", 413);
      }
      return response("Invalid request body", 400);
    }

    const headers = safeUpstreamHeaders(request.headers);
    headers.delete("accept-encoding");

    try {
      const upstream = await fetch(target.toString(), {
        method: request.method,
        headers,
        body,
        redirect: "manual",
        signal: AbortSignal.timeout(15000),
      });

      const outHeaders = new Headers(upstream.headers);
      for (const name of [...outHeaders.keys()]) {
        if (HOP_BY_HOP.has(name.toLowerCase()) || name.toLowerCase().startsWith("cf-")) {
          outHeaders.delete(name);
        }
      }
      outHeaders.set("Cache-Control", "no-store");
      outHeaders.set("X-NotDev-Relay", "1");
      return new Response(upstream.body, {
        status: upstream.status,
        statusText: upstream.statusText,
        headers: outHeaders,
      });
    } catch {
      return response("Mozilla upstream is unavailable", 502);
    }
  },
};
