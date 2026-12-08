# NotDev Firefox VPN — Cloudflare control-plane relay

This dedicated Worker is separate from `worker/aether/worker.js`. Never replace or combine the two.

## In-app setup

The Windows app creates a Cloudflare API token template link with the permissions needed to enumerate one account and manage Workers Scripts. The user creates the token in Cloudflare and pastes it into NotDev.

NotDev then:
1. Verifies the token and requires exactly one accessible Cloudflare account.
2. Generates a unique Worker script name, a 64-bit random path secret, and a separate 256-bit relay authentication secret.
3. Uploads this Worker and creates encrypted Cloudflare Secret bindings `RELAY_PATH` and `RELAY_SECRET`.
4. Enables the Worker on the account's `workers.dev` subdomain.
5. Saves the final URL and relay secret into Firefox Core settings, protected at rest by Windows DPAPI.
6. Clears the API token from the UI after the deployment attempt. The token is never saved in NotDev configuration.

If the account does not yet have a `workers.dev` subdomain, setup creates a random `vpn-...` account subdomain. This is an account-level Cloudflare setting.

The final URL has this form:

```
https://<worker-name>.<account-subdomain>.workers.dev/r/<random-path>
```

## Security model

- Both `RELAY_PATH` and `RELAY_SECRET` are Cloudflare Secret bindings; neither is embedded in Worker source.
- The random path is checked before any handler runs. A request to the Worker root or any other path receives 404.
- Authentication is accepted only in `X-Relay-Secret`.
- The Mozilla destination is accepted only in `X-Relay-Target`.
- Neither the secret nor target URL is placed in the Worker request URL.
- HTTPS only; exact Mozilla hostname allowlist; no URL credentials or non-443 ports.
- Only GET, HEAD, and POST; request bodies are limited to 1 MiB.
- Hop-by-hop, Cloudflare, client-IP, and relay-control headers are stripped before forwarding.
- Redirects are not followed by the Worker; upstream timeout is 20 seconds.
- Responses use `Cache-Control: no-store`.
- Optional Cloudflare Rate Limiting binding: `RELAY_RATE_LIMITER`. It is not active unless explicitly configured.

## Manual development deployment

For local development only, configure both encrypted secrets with Wrangler before deploying. Never place either secret in `wrangler.toml`, source code, GitHub, or command-line arguments.

## Scope

The Worker relays Firefox/Mozilla control-plane requests only. It is not a generic proxy and never carries normal VPN browsing traffic. VPN traffic remains on Firefox Core's local SOCKS listener and NotDev's Xray routing.

### Automatic workers.dev provisioning

During in-app setup, NotDev checks the selected account for an existing workers.dev subdomain. If none exists (Cloudflare returns 404), NotDev automatically creates a unique `vpn-<random>` subdomain through `PUT /accounts/{account_id}/workers/subdomain`, then enables the deployed Worker on that subdomain. The API token needs the `Workers Scripts Write` permission for both creating the account subdomain and deploying/enabling the Worker. This is automatic; the user is not asked to configure the subdomain manually.
