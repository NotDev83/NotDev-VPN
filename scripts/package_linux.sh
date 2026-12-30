#!/usr/bin/env bash
# Packages one assembled Linux bundle (Flutter bundle + cores beside the
# executable) into AppImage, DEB, RPM and a cores-only tar.gz.
#
# Usage: package_linux.sh <bundle-dir> <normal|firefox> <x86_64|arm64> <version> <out-dir>
# Requires: appimagetool and nfpm on PATH (the workflow installs both).
set -euo pipefail

BUNDLE=$1
PRODUCT=$2
ARCH=$3
VERSION=$4
OUT=$5

case "$PRODUCT" in
  normal)  PREFIX=notdev-vpn;   APPDIR_NAME=notdev-vpn;   DISPLAY="NotDev VPN";   WMCLASS=com.notdev.vpn ;;
  firefox) PREFIX=notdev-vpn-f; APPDIR_NAME=notdev-vpn-f; DISPLAY="NotDev VPN F"; WMCLASS=com.notdev.vpn.f ;;
  *) echo "unknown product $PRODUCT" >&2; exit 1 ;;
esac
case "$ARCH" in
  x86_64) DEB_ARCH=amd64; RPM_ARCH=x86_64 ;;
  arm64)  DEB_ARCH=arm64; RPM_ARCH=aarch64 ;;
  *) echo "unknown arch $ARCH" >&2; exit 1 ;;
esac

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
BUNDLE=$(cd "$BUNDLE" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

test -x "$BUNDLE/NotDev-VPN"
test -x "$BUNDLE/NotDev-Core"
test -f "$BUNDLE/notdev-vpn.png"
ICON_NAME=$APPDIR_NAME
# Install the icon at every standard hicolor size; a lone 512px icon is
# downscaled badly (or missed) by some menus, e.g. Cinnamon's app list.
install_icons() { # dest-root
  local root=$1 size
  for size in 16 24 32 48 64 128 256 512; do
    mkdir -p "$root/usr/share/icons/hicolor/${size}x${size}/apps"
    python3 - "$BUNDLE/notdev-vpn.png" \
      "$root/usr/share/icons/hicolor/${size}x${size}/apps/$ICON_NAME.png" "$size" <<'PYEOF' || \
      cp "$BUNDLE/notdev-vpn.png" "$root/usr/share/icons/hicolor/${size}x${size}/apps/$ICON_NAME.png"
import sys
from PIL import Image
src, dst, size = sys.argv[1], sys.argv[2], int(sys.argv[3])
Image.open(src).convert("RGBA").resize((size, size), Image.LANCZOS).save(dst)
PYEOF
  done
}
if [ "$PRODUCT" = firefox ]; then
  test -x "$BUNDLE/Firefox-VPN-Core"
else
  test ! -e "$BUNDLE/Firefox-VPN-Core"
fi

# ---------- AppImage ----------
APPDIR="$WORK/AppDir"
mkdir -p "$APPDIR"
cp -a "$BUNDLE/." "$APPDIR/"
cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE=$(dirname "$(readlink -f "$0")")
exec "$HERE/NotDev-VPN" "$@"
EOF
chmod +x "$APPDIR/AppRun"
sed -e "s|@EXEC@|NotDev-VPN|" -e "s|@ICON@|$ICON_NAME|" \
  -e "s|^Name=.*|Name=$DISPLAY|" -e "s|^StartupWMClass=.*|StartupWMClass=$WMCLASS|" \
  packaging/linux/notdev-vpn.desktop > "$APPDIR/$WMCLASS.desktop"
cp "$BUNDLE/notdev-vpn.png" "$APPDIR/$ICON_NAME.png"
cp "$BUNDLE/notdev-vpn.png" "$APPDIR/.DirIcon"
install_icons "$APPDIR"
chmod -R a+rX "$APPDIR"
ARCH="$RPM_ARCH" APPIMAGE_EXTRACT_AND_RUN=1 appimagetool --no-appstream \
  "$APPDIR" "$OUT/$PREFIX-linux-$ARCH.AppImage"

# ---------- DEB + RPM (nfpm) ----------
# Payload lives in /opt/<app> (Flutter bundle + cores must stay together);
# a /usr/bin symlink, desktop entry and icon make it a normal installed app.
STAGE="$WORK/stage"
mkdir -p "$STAGE/opt/$APPDIR_NAME" "$STAGE/usr/share/applications"
cp -a "$BUNDLE/." "$STAGE/opt/$APPDIR_NAME/"
chmod -R a+rX "$STAGE/opt/$APPDIR_NAME"
sed -e "s|@EXEC@|/opt/$APPDIR_NAME/NotDev-VPN|" -e "s|@ICON@|$ICON_NAME|" \
  -e "s|^Name=.*|Name=$DISPLAY|" -e "s|^StartupWMClass=.*|StartupWMClass=$WMCLASS|" \
  packaging/linux/notdev-vpn.desktop > "$STAGE/usr/share/applications/$WMCLASS.desktop"
install_icons "$STAGE"
# Post-install: CAP_NET_ADMIN on the core so TUN works without a password
# prompt, plus icon/desktop cache refresh so the menu icon shows at once.
cat > "$WORK/postinstall.sh" <<POSTEOF
#!/bin/sh
setcap cap_net_admin,cap_net_raw+ep /opt/$APPDIR_NAME/NotDev-Core 2>/dev/null || true
gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor 2>/dev/null || true
update-desktop-database -q /usr/share/applications 2>/dev/null || true
exit 0
POSTEOF
chmod +x "$WORK/postinstall.sh"

# nfpm version must be a plain semver-ish version; 2.4.1-ND16 -> 2.4.1.16
PKG_VERSION=$(echo "$VERSION" | sed -E 's/-ND([0-9]+)$/.\1/')
cat > "$WORK/nfpm.yaml" <<EOF
name: $APPDIR_NAME
arch: $DEB_ARCH
platform: linux
version: $PKG_VERSION
section: net
priority: optional
maintainer: NotDev
description: $DISPLAY client (Proxy, System Proxy and TUN modes)
homepage: https://github.com/NotDev83/NotDev-VPN
license: GPL-3.0
depends:
  - libgtk-3-0
  - libsecret-1-0
  - libglib2.0-0
  - libcap2-bin
  - policykit-1
scripts:
  postinstall: $WORK/postinstall.sh
overrides:
  rpm:
    depends:
      - gtk3
      - libsecret
      - glib2
      - libcap
      - polkit
contents:
  - src: $STAGE/opt/$APPDIR_NAME
    dst: /opt/$APPDIR_NAME
    type: tree
  - src: $STAGE/usr/share/applications/$WMCLASS.desktop
    dst: /usr/share/applications/$WMCLASS.desktop
  - src: $STAGE/usr/share/icons
    dst: /usr/share/icons
    type: tree
  - src: /opt/$APPDIR_NAME/NotDev-VPN
    dst: /usr/bin/$APPDIR_NAME
    type: symlink
EOF
# RPM wants its own arch spelling in the file; nfpm maps amd64->x86_64 and
# arm64->aarch64 itself, so one config serves both packagers.
nfpm package --config "$WORK/nfpm.yaml" --packager deb \
  --target "$OUT/$PREFIX-linux-$DEB_ARCH.deb"
nfpm package --config "$WORK/nfpm.yaml" --packager rpm \
  --target "$OUT/$PREFIX-linux-$ARCH.rpm"

# ---------- Core tar.gz (cores only, no Flutter app) ----------
CORE_DIR="$WORK/$PREFIX-core-linux-$ARCH"
mkdir -p "$CORE_DIR"
for item in NotDev-Core NotDev-Scanner NotDev-Psiphon psiphon_config.json \
            aether tor assets; do
  cp -a "$BUNDLE/$item" "$CORE_DIR/"
done
for item in LICENSE LICENSE-Sing-box.txt NOTICE-Sing-box.txt \
            LICENSE-Firefox-VPN-Core.txt FIREFOX-VPN-CORE-SOURCE.txt; do
  [ -e "$BUNDLE/$item" ] && cp -a "$BUNDLE/$item" "$CORE_DIR/"
done
if [ "$PRODUCT" = firefox ]; then
  cp -a "$BUNDLE/Firefox-VPN-Core" "$CORE_DIR/"
fi
tar -czf "$OUT/$PREFIX-core-linux-$ARCH.tar.gz" -C "$WORK" "$PREFIX-core-linux-$ARCH"

ls -lh "$OUT"
