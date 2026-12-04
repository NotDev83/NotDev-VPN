/// Compile-time product selection shared by UI, storage and update handling.
///
/// Build with --dart-define=BPB_PRODUCT=standard or BPB_PRODUCT=firefox.
const String appProduct = String.fromEnvironment('BPB_PRODUCT', defaultValue: 'standard');

const bool isFirefoxProduct = appProduct == 'firefox';

const String appProductName = 'NotDev VPN';

/// Keep each installed product's mutable files separate.
const String appDataDirectoryName = isFirefoxProduct ? 'NotDev VPN Firefox' : 'NotDev VPN';

// CI passes the product-specific upstream + NotDev development label; 0.0.0 is a local-build sentinel.
const String appVersion = String.fromEnvironment('BPB_APP_VERSION', defaultValue: '0.0.0');
const String appBuildNumber = String.fromEnvironment('BPB_BUILD_NUMBER', defaultValue: '0');

/// Version label used by update comparison; the Firefox F marker is intentionally omitted.
String get appVersionLabel => appVersion.replaceFirst(RegExp(r'\s+F

String productVersionLabel(String version) {
  final match = RegExp(
    r'^v?(\d+\.\d+\.\d+(?:-ND\d+)?(?:\s+F)?)',
    caseSensitive: false,
  ).firstMatch(version.trim());
  return match?.group(1) ?? version;
}

/// Both products use one release tag; only the installer asset differs.
String desktopInstallerAssetName(String version) => isFirefoxProduct
    ? 'notdev-vpn-windows-x64-edition2-v.$version.exe'
    : 'notdev-vpn-windows-x64-v.$version.exe';
), '');

String productVersionLabel(String version) {
  final match = RegExp(
    r'^v?(\d+\.\d+\.\d+(?:-ND\d+)?(?:\s+F)?)',
    caseSensitive: false,
  ).firstMatch(version.trim());
  return match?.group(1) ?? version;
}

/// Both products use one release tag; only the installer asset differs.
String desktopInstallerAssetName(String version) => isFirefoxProduct
    ? 'notdev-vpn-windows-x64+F-v.$version.exe'
    : 'notdev-vpn-windows-x64-v.$version.exe';
