import 'package:flutter_test/flutter_test.dart';
import 'package:bpb/product.dart';

void main() {
  test('compile-time product identity selects isolated release metadata', () {
    if (isFirefoxProduct) {
      expect(appProductName, 'NotDev VPN + Firefox');
      expect(appDataDirectoryName, 'NotDev VPN Firefox');
      expect(desktopReleaseTagPrefix, 'firefox-');
      expect(
        desktopInstallerAssetName('1.3.2'),
        'notdev-vpn-windows-x64+firefox-v.1.3.2.exe',
      );
    } else {
      expect(appProductName, 'NotDev VPN');
      expect(appDataDirectoryName, 'NotDev VPN');
      expect(desktopReleaseTagPrefix, '');
      expect(
        desktopInstallerAssetName('1.3.2'),
        'notdev-vpn-windows-x64-v.1.3.2.exe',
      );
    }
  });
}
