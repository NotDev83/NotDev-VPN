import 'dart:convert';

import 'package:bpb/services/updates.dart';
import 'package:bpb/product.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response release(String tag) => http.Response(
  jsonEncode({
    'tag_name': tag,
    'body': 'Fixes',
    'html_url': 'https://github.com/bia-pain-bache/BPB-VPN/releases/tag/$tag',
    'assets': [
      for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86_64'])
        {
          'name': 'bpb-${tag.substring(1)}-$abi.apk',
          'browser_download_url': 'https://github.com/x/releases/download/$tag/bpb-${tag.substring(1)}-$abi.apk',
        },
      {'name': 'SHA256SUMS', 'browser_download_url': 'https://github.com/x/SHA256SUMS'},
    ],
  }),
  200,
);

void main() {
  test('versions compare numerically; build numbers and pre-release tags are ignored', () {
    expect(compareVersions('1.0.10', '1.0.9'), greaterThan(0));
    expect(compareVersions('1.2.0', '1.10.0'), lessThan(0));
    expect(compareVersions('1.0.0+5', '1.0.0'), 0);
    expect(compareVersions('1.0', '1.0.0'), 0);
  });

  test('a newer release: its notes, and the APK for the first ABI it has', () async {
    final client = MockClient((req) async {
      expect(req.url.toString(), 'https://api.github.com/repos/bia-pain-bache/BPB-VPN/releases/latest');
      return release('v1.1.0');
    });
    final update = await UpdateChecker(client).check(installed: '1.0.0', abis: ['riscv64', 'armeabi-v7a']);
    expect(update!.version, '1.1.0');
    expect(update.notes, 'Fixes');
    expect(update.apkUrl, endsWith('/bpb-1.1.0-armeabi-v7a.apk'));
  });

  test('no update when the latest is this version (or older)', () async {
    expect(
      await UpdateChecker(MockClient((_) async => release('v1.0.0'))).check(installed: '1.0.0', abis: ['arm64-v8a']),
      isNull,
    );
  });


  test('Windows selects only this product release and its matching installer', () async {
    final tag = isFirefoxProduct ? 'firefox-v1.3.2-build.749' : 'v1.3.2-build.749';
    final otherProductTag = isFirefoxProduct ? 'v9.9.9-build.999' : 'firefox-v9.9.9-build.999';
    final installerName = isFirefoxProduct
        ? 'notdev-vpn-windows-x64+firefox-v.1.3.2.exe'
        : 'notdev-vpn-windows-x64-v.1.3.2.exe';
    final installerUrl = 'https://github.com/NottDevv/NotDev-VPN/releases/download/$tag/$installerName';
    final client = MockClient((req) async {
      expect(
        req.url.toString(),
        'https://api.github.com/repos/NottDevv/NotDev-VPN/releases?per_page=100',
      );
      return http.Response(
        jsonEncode([
          {
            'tag_name': otherProductTag,
            'draft': false,
            'prerelease': false,
            'body': 'Wrong product release',
            'html_url': 'https://github.com/NottDevv/NotDev-VPN/releases/tag/$otherProductTag',
            'assets': [
              {'name': installerName, 'browser_download_url': 'https://example.invalid/wrong-product.exe'},
            ],
          },
          {
            'tag_name': tag,
            'draft': false,
            'prerelease': false,
            'body': "## Release Notes\n- Product-specific update check is working",
            'html_url': 'https://github.com/NottDevv/NotDev-VPN/releases/tag/$tag',
            'assets': [
              {'name': installerName, 'browser_download_url': installerUrl},
              {'name': 'notdev-vpn-windows-x64-portable.zip', 'browser_download_url': 'https://example.invalid/portable.zip'},
            ],
          },
        ]),
        200,
      );
    });
    final update = await UpdateChecker(client).checkDesktop(installed: '1.3.2 Build 748');
    expect(update!.version, '1.3.2 Build 749');
    expect(update.pageUrl, 'https://github.com/NottDevv/NotDev-VPN/releases/tag/$tag');
    expect(update.apkUrl, installerUrl);
    expect(update.notes, '• Product-specific update check is working');
  });

  test('a 404 is not reported as up to date', () async {
    expect(
      UpdateChecker(MockClient((_) async => http.Response('{}', 404)))
          .check(installed: '1.0.0', abis: []),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('update status is unknown'),
        ),
      ),
    );
  });
}
