## NotDev VPN 2.4.1-ND17

Windows, Android, Android TV and Linux in one release, each in Normal (without Firefox VPN) and F (with Firefox VPN) editions.

<details>
<summary>What's changed</summary>

## Changelog

### Fixes
- **Delta update no longer fails on `assets\geo-country.txt`:** the geo region marker is runtime state rewritten by the app, so it is excluded from delta verification; a missing or `unknown` marker is repaired to the default region (Iran) instead of failing the update. The app now always records a valid region in the marker file.
- The ⚡ icon is no longer shown next to **Timeout** when the ping test fails (all platforms).
- V2Ray subscription tabs wrap onto the next row when they exceed the page width.
- After a successful subscription update, previous ping values are cleared instead of showing stale results.
- The active V2Ray config card no longer shows a checkmark; its green highlight is stronger.

### Android
- APKs are now **release-signed with a fixed key** (no longer debug-signed). The first fixed-key install needs one uninstall of the old debug build — export your settings first — after which updates install over each other and keep settings.

### Notes
- Linux and Android TV packages have not yet been verified on real devices.

</details>

