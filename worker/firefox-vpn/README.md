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
- Optional Cloudflare Rate Limiting binding: `RELAY_RATE_LIMITER`. It is **not active**
  unless that binding is explicitly configured in Cloudflare.

## Deploy with Wrangler

Run these commands from the repository root in PowerShell:

```powershell
npx wrangler login

# Generate 32 cryptographically random bytes (64 hex characters).
# Compatible with Windows PowerShell 5.1 and PowerShell 7.
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$bytes = New-Object byte[] 32
$rng.GetBytes($bytes)
$env:RELAY_SECRET = ([BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
$rng.Dispose()

# Wrangler prompts for the secret. Paste the generated value at the prompt.
npx wrangler secret put RELAY_SECRET --config worker/firefox-vpn/wrangler.toml

# Deploy only the dedicated Firefox relay Worker.
npx wrangler deploy --config worker/firefox-vpn/wrangler.toml

# Clear the local shell variable after deployment.
Remove-Item Env:RELAY_SECRET
```

The Worker name and entry point are defined in `wrangler.toml`. Do not add the
secret to `wrangler.toml`, source code, GitHub, or command-line arguments.
Keep the generated value in a password manager until it has been entered into
the NotDev app's separate Secret field.

After deployment:

1. Copy the assigned `https://<worker-name>.<account-subdomain>.workers.dev`
   root URL from Wrangler's deployment output.
2. In NotDev Firefox VPN settings, enter that root URL and the same secret in
   the separate Secret field.
3. Use **Test Worker**; the app authenticates `/health` using the secret header.
4. Do not enable production use until Mozilla account login, country-list
   retrieval, connect/disconnect, DNS, and IP checks pass.

## Rate limiting

The Worker supports an optional Cloudflare Rate Limiting binding named
`RELAY_RATE_LIMITER`. Configure the binding in the Cloudflare dashboard (or
Wrangler configuration) with a per-client-IP policy before claiming rate
limiting is active. If it is not configured, requests are not rate-limited by
this Worker.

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
