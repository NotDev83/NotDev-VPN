## NotDev VPN 2.4.1-ND15

One release for every platform: **Windows**, **Android**, **Android TV** and **Linux**, each in the Normal edition (without Firefox VPN) and the F edition (with Firefox VPN).

- **Windows x64:** Setup and Portable packages, plus Delta update packages from ND14.
- **Android:** Universal, ARMv8, ARMv7 and x64 APKs.
- **Android TV:** Universal APK with remote-control support.
- **Linux x86_64 and ARM64:** AppImage, DEB, RPM and Core packages.
- macOS is not included in this release.

<details>
<summary>What's changed</summary>

## Changelog

### New platforms
- **Android app:** full NotDev VPN on Android — Worker, Aether (MASQUE/WireGuard/GOOL), Firefox VPN (F edition), Chain proxy, SSH, Tor and Psiphon, per-app proxy, scanners, statistics and in-app update. Normal and F editions, like Windows.
- **Android TV:** the same APK detects a TV at runtime and works with the remote control — D-pad focus with a clear ring, OK to select, the connect button focused at start, dialogs kept clear of the TV keyboard, and the remote Back button goes one step back everywhere (menu/panel, dialog, settings subpage, wizard step, page).
- **Linux packages:** AppImage, DEB, RPM and Core for x86_64 and ARM64, Normal and F. Proxy and System Proxy modes; TUN mode is not available on Linux yet and reports a clear error.

### Cores
- Xray core updated to upstream v26.12.25 (Decoy222), merged into Patt-Xray-core.
- Firefox VPN core updated to 2.0.24.
- Aether core 2.5.5.

### Improvements
- A single **Global Remote DNS** (default `https://8.8.8.8/dns-query`) now serves every section on Windows and Android; the old per-section entries were removed and saved values migrate.
- Aether MASQUE defaults: SNI `nodejs.org`, Transport H3, Opener STUN, Endpoint `162.159.199.1:8443`.
- Custom typed values stay saved in their option lists when another value is selected.
- SSH profiles: the profile selector appears from the second profile, names are editable and saved on Save, and profiles can be deleted.
- Theme: a switch to hide the settings background image, and the Glass theme.
- The setup wizard warns in red: “You might need a VPN to register WARP”.
- New app icons with proper launcher padding.

### Fixes
- Firefox Remote DNS error (`setDashboardPort`) on Android.
- Connections panel not closing on outside touch; Firefox missing from Statistics; Aether scan force-closing at completion; manually entered MASQUE endpoint being ignored.

### Notes
- Android APKs are debug-signed and may not install over a previous build; export your settings before installing.
- Linux and Android TV packages have not yet been verified on real devices.

</details>
