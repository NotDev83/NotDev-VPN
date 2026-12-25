## NotDev VPN 2.4.1-ND12

- Windows x64
- Normal and F (With Firefox VPN) Editions are included.

<details>
<summary>What's changed</summary>

## Changelog

### Fixes
- Fixed the home status card so the **local ISP** stays visible while connected, instead of being replaced by the VPN exit provider's name.
- Fixed long IP addresses (such as IPv6) overflowing the Public IP card: the address is now shortened with "..." while the country flag stays visible beside it.
- Fixed the connection mode selector (Proxy / System Proxy / TUN) overflowing on narrow window layouts and restored its original styling, where only the selected segment is filled.
- Fixed a layout overflow in the Ping card that could break the status card when the warning icon failed to load.
- Fixed several app icon paths that only worked on case-insensitive filesystems, including the connecting/connected power button artwork and the update dialog icon.

### Improvements
- Documentation and image-only changes no longer trigger full Windows builds in CI, so releases build faster.
- Minor documentation typo fix.

</details>
