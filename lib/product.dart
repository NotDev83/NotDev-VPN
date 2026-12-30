import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Compile-time product selection shared by UI, storage and update handling.
///
/// Build with --dart-define=NOTDEV_PRODUCT=normal or NOTDEV_PRODUCT=firefox.
const String appProduct = String.fromEnvironment('NOTDEV_PRODUCT', defaultValue: 'normal');

const bool isFirefoxProduct = appProduct == 'firefox';

/// Firefox VPN is exclusive to the Firefox (F) product on every platform;
/// the Normal product neither shows it nor bundles its core.
bool firefoxAvailableOn(TargetPlatform platform) => isFirefoxProduct;

const String appProductName = 'NotDev VPN';

/// Keep each installed product's mutable files separate.
const String appDataDirectoryName = isFirefoxProduct ? 'NotDev VPN F' : 'NotDev VPN';

// CI passes the product-specific upstream + NotDev development label; 0.0.0 is a local-build sentinel.
const String appVersion = String.fromEnvironment('NOTDEV_APP_VERSION', defaultValue: '0.0.0');
const String appBuildNumber = String.fromEnvironment('NOTDEV_BUILD_NUMBER', defaultValue: '0');

/// Version used for update comparison. The F marker is not part of version ordering.
String get appVersionLabel => appVersion.replaceFirst(RegExp(r'\s+F$'), '');

/// Preserve an explicit product marker supplied by CI, without adding one to arbitrary labels.
String productVersionLabel(String version) {
  final match = RegExp(
    r'^v?(\d+\.\d+\.\d+(?:-ND\d+)?(?:\s+F)?)',
    caseSensitive: false,
  ).firstMatch(version.trim());
  return match?.group(1) ?? version;
}

/// Both products use one release tag; Firefox assets carry an F suffix on the version.
String desktopInstallerAssetName(String version) => isFirefoxProduct
    ? 'notdev-vpn-windows-x64-v.${version}F.exe'
    : 'notdev-vpn-windows-x64-v.$version.exe';

/// Windows, Linux and macOS run the same Go desktop core host (NotDev-Core)
/// as a child process; Android uses its MethodChannel/VpnService instead.
/// On macOS the cores live beside the app executable inside
/// Contents/MacOS, so the same resolvedExecutable-relative lookup works.
bool get isDesktopCore =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

bool get isLinuxDesktop =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

bool get isMacOSDesktop =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

/// Linux and macOS share most Unix desktop behaviour (read-only install
/// location); TUN is Linux-only here, macOS has Proxy/System Proxy only.
bool get isUnixDesktop => isLinuxDesktop || isMacOSDesktop;

bool get isWindowsDesktop =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// Linux release asset for this product/architecture (AppImage is the
/// in-app update format; DEB/RPM/Core carry the same payload).
/// [arch] is 'x86_64' or 'arm64'.
String linuxUpdateAssetName(String arch) => isFirefoxProduct
    ? 'notdev-vpn-f-linux-$arch.AppImage'
    : 'notdev-vpn-linux-$arch.AppImage';

/// macOS release asset for this product (one Universal DMG, arm64 + x64).
String macosUpdateAssetName() => isFirefoxProduct
    ? 'notdev-vpn-f-macos-universal.dmg'
    : 'notdev-vpn-macos-universal.dmg';
