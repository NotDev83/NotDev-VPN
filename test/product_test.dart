import 'package:flutter_test/flutter_test.dart';
import 'package:bpb/product.dart';

void main() {
  test('compile-time product identity selects version labels and installer assets', () {
    if (isFirefoxProduct) {
      expect(appProductName, 'NotDev VPN');
      expect(appDataDirectoryName, 'NotDev VPN Firefox');
      expect(appVersionLabel, appVersion.replaceFirst(RegExp(r'\s+F, ''));
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND2'), '1.3.2-ND2');
      expect(productVersionLabel('1.3.2-ND2 F'), '1.3.2-ND2 F');
      expect(
        desktopInstallerAssetName('1.3.2-ND2'),
        'notdev-vpn-windows-x64-edition2-v.1.3.2-ND2.exe',
      );
    } else {
      expect(appProductName, 'NotDev VPN');
      expect(appDataDirectoryName, 'NotDev VPN');
      expect(appVersionLabel, appVersion);
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND2'), '1.3.2-ND2');
      expect(
        desktopInstallerAssetName('1.3.2-ND2'),
        'notdev-vpn-windows-x64-v.1.3.2-ND2.exe',
      );
    }
  });
}
), ''));
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND2'), '1.3.2-ND2');
      expect(productVersionLabel('1.3.2-ND2 F'), '1.3.2-ND2 F');
      expect(
        desktopInstallerAssetName('1.3.2-ND2'),
        'notdev-vpn-windows-x64-edition2-v.1.3.2-ND2.exe',
      );
    } else {
      expect(appProductName, 'NotDev VPN');
      expect(appDataDirectoryName, 'NotDev VPN');
      expect(appVersionLabel, appVersion);
      expect(productVersionLabel('1.3.2 Build 749'), '1.3.2');
      expect(productVersionLabel('1.3.2-ND2'), '1.3.2-ND2');
      expect(
        desktopInstallerAssetName('1.3.2-ND2'),
        'notdev-vpn-windows-x64-v.1.3.2-ND2.exe',
      );
    }
  });
}
