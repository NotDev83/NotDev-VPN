/// Compile-time product selection shared by UI, storage and update handling.
///
/// Build with --dart-define=BPB_PRODUCT=standard or BPB_PRODUCT=firefox.
const String appProduct = String.fromEnvironment('BPB_PRODUCT', defaultValue: 'standard');

const bool isFirefoxProduct = appProduct == 'firefox';

const String appProductName = isFirefoxProduct ? 'NotDev VPN + Firefox' : 'NotDev VPN';

/// Keep each installed product's mutable files separate.
const String appDataDirectoryName = isFirefoxProduct ? 'NotDev VPN Firefox' : 'NotDev VPN';

// CI passes BPB_APP_VERSION from pubspec.yaml; 0.0.0 is only a local-build sentinel.
const String appVersion = String.fromEnvironment('BPB_APP_VERSION', defaultValue: '0.0.0');
const String appBuildNumber = String.fromEnvironment('BPB_BUILD_NUMBER', defaultValue: '0');

/// Product label shown in About and update UI. Build numbers are deliberately omitted.
String get appVersionLabel => isFirefoxProduct ? '$appVersion F' : appVersion;

String productVersionLabel(String version) {
  final base = RegExp(r'\d+\.\d+\.\d+').firstMatch(version)?.group(0) ?? version;
  return isFirefoxProduct ? '$base F' : base;
}

/// Both products use one release tag; only the installer asset differs.
String desktopInstallerAssetName(String version) => isFirefoxProduct
    ? 'notdev-vpn-windows-x64+F-v.$version.exe'
    : 'notdev-vpn-windows-x64-v.$version.exe';
