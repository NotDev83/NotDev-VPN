# NotDev Firefox VPN — Cloudflare control-plane relay

This Worker is dedicated to Mozilla Firefox VPN control-plane traffic. It is
separate from `worker/aether/worker.js`, which is the existing NotDev Aether
Worker. Do not replace or merge the two.

## Scope and compatibility

The Worker supports two request formats:

1. **Mozilla/Arman API relay** — compatible with the upstream Firefox VPN
   core's `network.api_relay` setting:
   - Health: `GET <worker-url>/?secret=<secret>&health=1`
   - Relay: `GET|HEAD|POST <worker-url>/?secret=<secret>&url=<encoded-https-target>`
   - The relay response includes `X-Arman-Relay: 1` and the health endpoint
     returns the response shape expected by the upstream relay tester.

2. **NotDev header relay** — `GET|HEAD|POST <worker-url>/v1/relay` with
   `X-Relay-Secret` and `X-Relay-Target` headers.

Neither format carries normal browsing or VPN user traffic.

## Deploy

1. Create a dedicated Cloudflare Worker for Firefox VPN.
2. Deploy `worker.js` from this directory.
3. In Worker **Settings → Variables and Secrets**, add the secret binding
   `RELAY_SECRET`. Generate at least 32 random bytes. Do not put the secret
   in source control.
4. For the upstream Mozilla/Arman API-relay format, set the relay address in
   the core to `https://<worker-host>/?secret=<same-secret>`. The core adds
   `url` and `health` query parameters when it sends requests.
5. Check `GET <worker-url>/health` for the NotDev health endpoint, or open
   `GET <worker-url>/?secret=<secret>&health=1` to test the upstream-compatible
   health response.

## Security controls

- HTTPS targets only; exact hostname allowlist in the source.
- Only GET, HEAD, and POST are forwarded.
- Request bodies are limited to 1 MiB.
- Hop-by-hop, Cloudflare, and client-IP headers are removed.
- Redirects are returned to the client, not followed by the Worker.
- Upstream requests have a 20-second timeout.
- Relay-specific credentials and target headers are never forwarded upstream.
- Responses are marked `Cache-Control: no-store`.

The upstream-compatible API relay format places the relay secret in the relay
URL's query string because that is the contract supported by the upstream core.
Treat the complete relay URL as sensitive: keep it in the app's private settings,
never log it, and do not share diagnostic output containing it.

## Allowed Mozilla hosts

The initial allowlist is deliberately limited to the endpoints identified for
Firefox Accounts, Guardian, Remote Settings, and Firefox version metadata:
`accounts.firefox.com`, `api.accounts.firefox.com`, `vpn.mozilla.org`,
`firefox.settings.services.mozilla.com`, and
`product-details.mozilla.org`.

Add a host only after verifying that the Firefox VPN control plane needs it.


## NotDev Windows storage

The NotDev Windows build protects the Firefox core's configuration file and Mozilla account credential store with Windows DPAPI (Current User scope). Existing plaintext config and credential files are migrated on first read. This also protects the saved Worker URL/secret at rest. The upstream API-relay contract still carries the shared secret in the Worker URL query string, so keep that full URL private and avoid copying it into logs or screenshots.
