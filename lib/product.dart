/// Compile-time product selection shared by UI, storage and update handling.
///
/// Build with --dart-define=BPB_PRODUCT=standard or BPB_PRODUCT=firefox.
const String appProduct = String.fromEnvironment('BPB_PRODUCT', defaultValue: 'standard');

const bool isFirefoxProduct = appProduct == 'firefox';

const String appProductName = isFirefoxProduct ? 'NotDev VPN + Firefox' : 'NotDev VPN';

/// Keep each installed product's mutable files separate so uninstalling one product
/// cannot remove the other product's Aether or Firefox core data.
const String appDataDirectoryName = isFirefoxProduct ? 'NotDev VPN Firefox' : 'NotDev VPN';

const String appVersion = String.fromEnvironment('BPB_APP_VERSION', defaultValue: '1.3.2');
const String appBuildNumber = String.fromEnvironment('BPB_BUILD_NUMBER', defaultValue: '0');

String get appVersionLabel => appBuildNumber.isEmpty || appBuildNumber == '0'
    ? appVersion
    : '$appVersion Build $appBuildNumber';

String desktopInstallerAssetName(String version) => isFirefoxProduct
    ? 'notdev-vpn-windows-x64+firefox-v.$version.exe'
    : 'notdev-vpn-windows-x64-v.$version.exe';

String get desktopReleaseTagPrefix => isFirefoxProduct ? 'firefox-' : '';
