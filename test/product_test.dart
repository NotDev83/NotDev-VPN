import 'package:flutter_test/flutter_test.dart';
import 'package:bpb/product.dart';

void main() {
  test('compile-time product identity selects version labels and installer assets', () {
    if (isFirefoxProduct) {
      expect(appProductName, 'NotDev VPN');
      expect(appDataDirectoryName, 'NotDev VPN Firefox');
      expect(appVersionLabel, appVersion.replaceFirst(RegExp(r'\s+F
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND1'), '1.3.2-ND1');
      expect(productVersionLabel('1.3.2-ND1 F'), '1.3.2-ND1 F');
      expect(
        desktopInstallerAssetName('1.3.2'),
        'notdev-vpn-windows-x64-edition2-v.1.3.2.exe',
      );
    } else {
      expect(appProductName, 'NotDev VPN');
      expect(appDataDirectoryName, 'NotDev VPN');
      expect(appVersionLabel, appVersion);
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND1'), '1.3.2-ND1');
      expect(
        desktopInstallerAssetName('1.3.2'),
        'notdev-vpn-windows-x64-v.1.3.2.exe',
      );
    }
  });
}
), ''));
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND1'), '1.3.2-ND1');
      expect(productVersionLabel('1.3.2-ND1 F'), '1.3.2-ND1 F');
      expect(
        desktopInstallerAssetName('1.3.2'),
        'notdev-vpn-windows-x64+F-v.1.3.2.exe',
      );
    } else {
      expect(appProductName, 'NotDev VPN');
      expect(appDataDirectoryName, 'NotDev VPN');
      expect(appVersionLabel, appVersion);
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND1'), '1.3.2-ND1');
      expect(
        desktopInstallerAssetName('1.3.2'),
        'notdev-vpn-windows-x64-v.1.3.2.exe',
      );
    }
  });
}
