# NotDev Firefox VPN — Cloudflare control-plane relay

This dedicated Worker is separate from `worker/aether/worker.js`. Never
replace or combine the two.

## Security model

- Authentication is accepted **only** in `X-Relay-Secret`.
- The Mozilla destination is accepted **only** in `X-Relay-Target`.
- Neither the secret nor target URL is placed in the Worker request URL.
- Legacy query-string authentication (`?secret=...`) is intentionally rejected.
- HTTPS only; exact Mozilla hostname allowlist; no URL credentials or non-443 ports.
- Only GET, HEAD, and POST; request bodies are limited to 1 MiB.
- Hop-by-hop, Cloudflare, client-IP, and relay-control headers are stripped before forwarding.
- Redirects are not followed by the Worker; upstream timeout is 20 seconds.
- Responses use `Cache-Control: no-store`.
- Optional Cloudflare Rate Limiting binding: `RELAY_RATE_LIMITER`.

## Deploy

1. Create a dedicated Cloudflare Worker for Firefox VPN and deploy `worker.js`.
2. Add a secret binding named `RELAY_SECRET` with at least 32 random characters
   (prefer 32 random bytes encoded as hex/base64). Never commit it.
3. Recommended: configure a Cloudflare Rate Limiting binding named
   `RELAY_RATE_LIMITER` with a conservative per-client-IP limit.
4. In NotDev Firefox VPN settings, enter the Worker root URL and the same secret
   in the separate Secret field.
5. Use **Test Worker**; the app authenticates `/health` using the secret header.

## Scope

This Worker relays only Firefox Accounts, Guardian, Remote Settings, and Mozilla
metadata control-plane requests. It is not a generic proxy and never carries
normal VPN browsing traffic. VPN traffic remains on Firefox Core's local SOCKS
listener and NotDev's Xray routing.

## Allowed Mozilla hosts

- `accounts.firefox.com`
- `api.accounts.firefox.com`
- `vpn.mozilla.org`
- `firefox.settings.services.mozilla.com`
- `product-details.mozilla.org`

Add a host only after verifying that the pinned core requires it.
