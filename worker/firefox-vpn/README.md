# NotDev Firefox VPN — Cloudflare control-plane relay

This Worker is separate from `worker/aether/worker.js`, which is the existing NotDev
Aether Worker. Do not replace or merge the two: they serve different
protocols and deployment settings.

## Scope

The Firefox relay forwards only Mozilla control-plane requests (account/API
and server-list traffic). It is **not** a browsing proxy and must not be used
as the VPN data path.

## Deploy

1. Create a dedicated Cloudflare Worker for Firefox VPN.
2. Deploy `worker.js` from this directory.
3. In Worker **Settings → Variables and Secrets**, add the secret
   `RELAY_SECRET`. Generate at least 32 cryptographically random bytes; do
   not put the value in source control or in the Worker URL.
4. Use the Worker URL in NotDev's Firefox VPN → Relay settings.
5. Test `GET <worker-url>/health`; it should return JSON with
   `"status":"ok"`.

## Relay request contract

Send the request to `POST <worker-url>/v1/relay` (or GET/HEAD when appropriate)
with:

- `X-Relay-Secret: <secret>`
- `X-Relay-Target: https://<approved Mozilla host>/<path and query>`
- The original request method and body.

The target URL is not put in the Worker URL/query string. The Worker accepts
only HTTPS and the exact host allowlist in the source. It forwards only GET,
HEAD, and POST, caps request bodies at 1 MiB, strips hop-by-hop and client-IP
headers, does not follow redirects, and applies a 15-second upstream timeout.
A 3xx response is returned to the client; the client must validate and relay
any subsequent redirect itself.

## Important integration notes

- The desktop client must keep the relay secret in Windows-protected secure
  storage and send it as `X-Relay-Secret`; never append it to a URL.
- Do not log the secret or full target URLs (target query strings may contain
  account/session data).
- Add a Mozilla host to `ALLOWED_HOSTS` only after confirming that the
  Firefox VPN control-plane actually needs it.
- This is a dedicated Worker deployment. Do not reuse the existing Aether
  Worker secret or overwrite the existing `worker/worker.js`.
