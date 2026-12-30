## NotDev VPN 2.4.1-ND16

<details>
<summary>What's changed</summary>

## Changelog

### Linux
- **TUN mode now works on Linux.** DEB/RPM installs grant the core `CAP_NET_ADMIN` (setcap), so TUN connects without a password; the AppImage asks for the administrator password once per TUN session through the system prompt (pkexec). Cancelling it fails the connect with a clear message.
- Fixed the V2Ray config ping test always showing **Failed** on Linux: the physical-network probe was Windows-only and now selects the physical interface from the Linux routing table.
- No more unexplained keyring password prompt on first launch: the secret store is only read once something was actually saved.
- System tray icon on Linux (Cinnamon/X11): minimize and close-to-tray hide to the tray, click to reopen, right-click for Open/Quit.
- App icon installed at all standard sizes with a refreshed icon cache, so it shows correctly in the app list/menu.
- More spacing above the Add button in the empty V2Ray subscriptions card.

### Fixes
- **Serverless now opens sites:** it defaults to Packet mode like BPB (fragment for TLS, first-packet fragment for HTTP, UDP noise for QUIC) instead of DNS-only mode, and DNS mode without a deployed worker falls back to public DoH instead of connecting with no DNS server at all. Connection verification now also runs for Serverless DNS.
- Connections panel on Windows/Linux closes on a click anywhere outside it, like Android.
- Lower GPU use while connected on desktop: the blurred home background is a cached layer and idle traffic ticks no longer rebuild the home page.
- Larger download/upload speed unit (KB/s, MB/s) on Windows/Linux; Android unchanged.

### All platforms
- **Dark theme is now the default** on every OS for new installs; a theme you already chose is kept.
- **Appearance → UI Scale:** scale the whole interface from 100% to 175% in 25% steps, applied live and saved. Default 150% on Linux (where the OS scale is usually 100%), 100% elsewhere.

### Notes
- Android APKs are debug-signed and may not install over a previous build; export your settings before installing.

</details>
