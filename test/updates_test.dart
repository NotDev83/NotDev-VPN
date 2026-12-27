import 'dart:convert';

import 'package:notdev_vpn/services/updates.dart';
import 'package:notdev_vpn/product.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response androidRelease(String tag) => http.Response(
  jsonEncode({
    'tag_name': tag,
    'body': 'Fixes',
    'html_url': 'https://github.com/NotDev83/NotDev-VPN/releases/tag/$tag',
    'assets': [
      // Both products publish in one release; each must pick its own APK.
      for (final prefix in ['notdev-vpn-android', 'notdev-vpn-f-android'])
        for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86_64'])
          {
            'name': '$prefix-$abi.apk',
            'browser_download_url': 'https://github.com/x/releases/download/$tag/$prefix-$abi.apk',
          },
      {'name': 'SHA256SUMS', 'browser_download_url': 'https://github.com/x/SHA256SUMS'},
    ],
  }),
  200,
);

void main() {
  test('Windows update checks use the new NotDev release repository', () {
    expect(UpdateChecker.desktopRepository, 'NotDev83/NotDev-VPN');
  });

  test('versions compare numerically and ignore product/build labels', () {
    expect(compareVersions('1.0.10', '1.0.9'), greaterThan(0));
    expect(compareVersions('1.2.0', '1.10.0'), lessThan(0));
    expect(compareVersions('1.3.2 F', '1.3.2 Build 749'), 0);
    expect(compareVersions('1.0.0+5', '1.0.0'), 0);
    expect(compareVersions('1.0', '1.0.0'), 0);
    expect(UpdateChecker.parseDesktopVersion('v1.3.2'), '1.3.2');
    expect(UpdateChecker.parseDesktopVersion('1.3.2 F'), '1.3.2');
    expect(UpdateChecker.parseDesktopVersion('1.3.2 Build 749'), '1.3.2');
  });

  test('Android release selects the first available ABI asset', () async {
    final client = MockClient((req) async {
      expect(req.url.toString(), 'https://api.github.com/repos/NotDev83/NotDev-VPN/releases/latest');
      return androidRelease('v1.1.0');
    });
    final update = await UpdateChecker(client).check(installed: '1.0.0', abis: ['riscv64', 'armeabi-v7a']);
    expect(update!.version, '1.1.0');
    expect(update.notes, 'Fixes');
    expect(update.apkUrl, endsWith(isFirefoxProduct ? '/notdev-vpn-f-android-armeabi-v7a.apk' : '/notdev-vpn-android-armeabi-v7a.apk'));
  });

  test('no Android update when the latest is this version or older', () async {
    expect(
      await UpdateChecker(MockClient((_) async => androidRelease('v1.0.0'))).check(installed: '1.0.0', abis: ['arm64-v8a']),
      isNull,
    );
  });

  test('both Windows products use one v1.3.2-ND12 release and choose their own asset', () async {
    const normalName = 'notdev-vpn-windows-x64-v.1.3.2-ND12.exe';
    const firefoxName = 'notdev-vpn-windows-x64-v.1.3.2-ND12F.exe';
    expect(
      desktopInstallerAssetName('1.3.2-ND12'),
      isFirefoxProduct ? firefoxName : normalName,
    );
    expect(
      desktopDeltaInstallerAssetName('1.3.2-ND12', '1.3.2-ND11'),
      isFirefoxProduct
          ? 'notdev-vpn-windows-x64-v.1.3.2-ND12F-from-v.1.3.2-ND11F.delta.zip'
          : 'notdev-vpn-windows-x64-v.1.3.2-ND12-from-v.1.3.2-ND11.delta.zip',
    );
    final normalUrl = 'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$normalName';
    final firefoxUrl = 'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$firefoxName';
    final selectedUrl = isFirefoxProduct ? firefoxUrl : normalUrl;
    final client = MockClient((req) async {
      expect(req.url.toString(), 'https://api.github.com/repos/NotDev83/NotDev-VPN/releases/latest');
      return http.Response(
        jsonEncode({
          'tag_name': 'v1.3.2-ND12',
          'draft': false,
          'prerelease': false,
          'body': '## Release Notes\n- One shared release for both desktop products',
          'html_url': 'https://github.com/NotDev83/NotDev-VPN/releases/tag/v1.3.2-ND12',
          'assets': [
            {'name': normalName, 'browser_download_url': normalUrl, 'digest': 'sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', 'size': 2048},
            {'name': firefoxName, 'browser_download_url': firefoxUrl, 'digest': 'sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', 'size': 2048},
          ],
        }),
        200,
      );
    });
    final installed = isFirefoxProduct ? '1.3.2-ND11 F' : '1.3.2-ND11';
    final update = await UpdateChecker(client).checkDesktop(installed: installed);
    expect(update!.version, '1.3.2-ND12');
    expect(update.pageUrl, 'https://github.com/NotDev83/NotDev-VPN/releases/tag/v1.3.2-ND12');
    expect(update.apkUrl, selectedUrl);
    expect(update.sha256, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    expect(update.size, 2048);
    expect(update.notes, '• One shared release for both desktop products');
  });

  test('missing full installer is reported independently from an available Delta', () async {
    final deltaName = desktopDeltaInstallerAssetName('1.3.2-ND12', '1.3.2-ND11');
    final deltaUrl = 'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$deltaName';
    const digest = 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
    final client = MockClient((_) async => http.Response(
      jsonEncode({
        'tag_name': 'v1.3.2-ND12',
        'draft': false,
        'prerelease': false,
        'assets': [
          {'name': deltaName, 'browser_download_url': deltaUrl, 'digest': 'sha256:$digest', 'size': 1024},
        ],
      }),
      200,
    ));
    final installed = isFirefoxProduct ? '1.3.2-ND11 F' : '1.3.2-ND11';
    final update = await UpdateChecker(client).checkDesktop(
      installed: installed,
      preferDelta: false,
    );
    expect(update, isNotNull);
    expect(update!.deltaAvailable, isTrue);
    expect(update.deltaSize, 1024);
    expect(update.fullAvailable, isFalse);
    expect(update.fullSize, isNull);
    expect(update.isDelta, isTrue);
    expect(update.assetName, deltaName);
    expect(update.apkUrl, deltaUrl);
  });

  test('missing Delta keeps its option unavailable while the full installer remains usable', () async {
    final fullName = desktopInstallerAssetName('1.3.2-ND12');
    final fullUrl = 'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$fullName';
    const digest = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
    final client = MockClient((_) async => http.Response(
      jsonEncode({
        'tag_name': 'v1.3.2-ND12',
        'draft': false,
        'prerelease': false,
        'assets': [
          {'name': fullName, 'browser_download_url': fullUrl, 'digest': 'sha256:$digest', 'size': 4096},
        ],
      }),
      200,
    ));
    final installed = isFirefoxProduct ? '1.3.2-ND11 F' : '1.3.2-ND11';
    final update = await UpdateChecker(client).checkDesktop(installed: installed);
    expect(update, isNotNull);
    expect(update!.deltaAvailable, isFalse);
    expect(update.deltaSize, isNull);
    expect(update.fullAvailable, isTrue);
    expect(update.fullSize, 4096);
    expect(update.assetName, fullName);
    expect(update.apkUrl, fullUrl);
    expect(update.isDelta, isFalse);
  });

  test('a newer release with no installer assets returns two unavailable options', () async {
    final client = MockClient((_) async => http.Response(
      jsonEncode({
        'tag_name': 'v1.3.2-ND12',
        'draft': false,
        'prerelease': false,
        'assets': [],
      }),
      200,
    ));
    final installed = isFirefoxProduct ? '1.3.2-ND11 F' : '1.3.2-ND11';
    final update = await UpdateChecker(client).checkDesktop(installed: installed);
    expect(update, isNotNull);
    expect(update!.deltaAvailable, isFalse);
    expect(update.deltaSize, isNull);
    expect(update.fullAvailable, isFalse);
    expect(update.fullSize, isNull);
    expect(update.apkUrl, isNull);
    expect(update.assetName, isNull);
    expect(update.isDelta, isFalse);
  });

  test('Firefox updater accepts the previous installer filename during migration', () async {
    if (!isFirefoxProduct) return;
    const legacyName = 'notdev-vpn-windows-x64-f-v.1.3.2-ND12.exe';
    const legacyUrl = 'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$legacyName';
    const digest = 'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd';
    final client = MockClient((_) async => http.Response(
      jsonEncode({
        'tag_name': 'v1.3.2-ND12',
        'draft': false,
        'prerelease': false,
        'assets': [
          {'name': legacyName, 'browser_download_url': legacyUrl, 'digest': 'sha256:$digest', 'size': 4096},
        ],
      }),
      200,
    ));
    final update = await UpdateChecker(client).checkDesktop(
      installed: '1.3.2-ND11 F',
      preferDelta: false,
    );
    expect(update, isNotNull);
    expect(update!.fullAvailable, isTrue);
    expect(update.fullSize, 4096);
    expect(update.assetName, legacyName);
    expect(update.apkUrl, legacyUrl);
  });

  test('Firefox updater accepts the legacy Delta filename during migration', () async {
    if (!isFirefoxProduct) return;
    const legacyName =
        'notdev-vpn-windows-x64-f-v.1.3.2-ND12-from-v.1.3.2-ND11.delta.zip';
    const legacyUrl =
        'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$legacyName';
    const digest = 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';
    final client = MockClient((_) async => http.Response(
      jsonEncode({
        'tag_name': 'v1.3.2-ND12',
        'draft': false,
        'prerelease': false,
        'assets': [
          {'name': legacyName, 'browser_download_url': legacyUrl, 'digest': 'sha256:$digest', 'size': 1024},
        ],
      }),
      200,
    ));
    final update = await UpdateChecker(client).checkDesktop(
      installed: '1.3.2-ND11 F',
    );
    expect(update, isNotNull);
    expect(update!.deltaAvailable, isTrue);
    expect(update.deltaSize, 1024);
    expect(update.isDelta, isTrue);
    expect(update.assetName, legacyName);
    expect(update.apkUrl, legacyUrl);
  });

  test('Windows updater prefers the matching product delta asset', () async {
    final fullName = desktopInstallerAssetName('1.3.2-ND12');
    final deltaName = desktopDeltaInstallerAssetName('1.3.2-ND12', '1.3.2-ND11');
    final fullUrl = 'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$fullName';
    final deltaUrl = 'https://github.com/NotDev83/NotDev-VPN/releases/download/v1.3.2-ND12/$deltaName';
    const digest = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    final client = MockClient((_) async => http.Response(
      jsonEncode({
        'tag_name': 'v1.3.2-ND12',
        'draft': false,
        'prerelease': false,
        'assets': [
          {'name': fullName, 'browser_download_url': fullUrl, 'digest': 'sha256:$digest', 'size': 4096},
          {'name': deltaName, 'browser_download_url': deltaUrl, 'digest': 'sha256:$digest', 'size': 1024},
        ],
      }),
      200,
    ));
    final installed = isFirefoxProduct ? '1.3.2-ND11 F' : '1.3.2-ND11';
    final update = await UpdateChecker(client).checkDesktop(installed: installed);
    expect(update, isNotNull);
    expect(update!.assetName, deltaName);
    expect(update.isDelta, isTrue);
    expect(update.apkUrl, deltaUrl);
    expect(update.sha256, digest);
    expect(update.size, 1024);
  });

  test('no Windows update when the shared numeric version is equal', () async {
    final client = MockClient((_) async => http.Response(
      jsonEncode({
        'tag_name': 'v1.3.2-ND11',
        'draft': false,
        'prerelease': false,
        'assets': [],
      }),
      200,
    ));
    final installed = isFirefoxProduct ? '1.3.2-ND11 F' : '1.3.2-ND11 Build 749';
    expect(await UpdateChecker(client).checkDesktop(installed: installed), isNull);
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
