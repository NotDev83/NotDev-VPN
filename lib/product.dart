import 'package:flutter/foundation.dart' show TargetPlatform;

/// Compile-time product selection shared by UI, storage and update handling.
///
/// Build with --dart-define=NOTDEV_PRODUCT=normal or NOTDEV_PRODUCT=firefox.
const String appProduct = String.fromEnvironment('NOTDEV_PRODUCT', defaultValue: 'normal');

const bool isFirefoxProduct = appProduct == 'firefox';

/// Firefox VPN is included in every Android build; on Windows it remains
/// exclusive to the Firefox (F) product.
bool firefoxAvailableOn(TargetPlatform platform) =>
    isFirefoxProduct || platform == TargetPlatform.android;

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
