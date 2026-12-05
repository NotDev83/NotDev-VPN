import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:bpb/services/updates.dart';

void main() {
  group('NotDev desktop development versions', () {
    test('parses normal-product ND revisions', () {
      expect(UpdateChecker.parseDesktopVersion('1.3.2-ND1'), '1.3.2-ND1');
      expect(UpdateChecker.parseDesktopVersion('v1.3.2-ND12'), '1.3.2-ND12');
    });

    test('parses Firefox ND revisions and ignores only its product marker', () {
      expect(UpdateChecker.parseDesktopVersion('1.3.2-ND1 F'), '1.3.2-ND1');
      expect(UpdateChecker.parseDesktopVersion('v1.3.5-ND2 F'), '1.3.5-ND2');
    });

    test('continues to accept official and legacy build labels', () {
      expect(UpdateChecker.parseDesktopVersion('v1.3.5'), '1.3.5');
      expect(UpdateChecker.parseDesktopVersion('1.3.2 Build 27'), '1.3.2');
      expect(UpdateChecker.parseDesktopVersion('1.3.2-D1'), isNull);
    });

    test('prioritizes upstream version numbers over ND counters', () {
      expect(compareVersions('1.3.2-ND1', '1.3.2'), greaterThan(0));
      expect(compareVersions('1.3.2-ND2 F', '1.3.2-ND1'), greaterThan(0));
      expect(compareVersions('1.3.5', '1.3.2-ND1 F'), greaterThan(0));
      expect(compareVersions('1.3.5-ND2', '1.3.3-ND7'), greaterThan(0));
      expect(compareVersions('1.3.5-ND1', '1.3.5-ND2 F'), lessThan(0));
      expect(compareVersions('1.3.2-ND1 F', '1.3.2-ND1'), 0);
    });
  });

  group('UpdateDownloader parallel transfers', () {
    final userProfile = Platform.environment['USERPROFILE'];
    const payload = <int>[97, 98, 99, 100, 101, 102, 103, 104];
    const sha256 = '9c56cc51b374c3ba189210d5b6d4bf57790d351c96c47c02190ecf1e430635ab';

    test('downloads eight verified byte ranges concurrently', () async {
      final profile = userProfile;
      if (profile == null || profile.isEmpty) return;
      var rangeRequests = 0;
      final client = MockClient((request) async {
        if (request.method == 'HEAD') {
          return http.Response('', 200, headers: {'content-length': '8'});
        }
        final match = RegExp(r'^bytes=([0-9]+)-([0-9]+)$')
            .firstMatch(request.headers['range'] ?? '');
        expect(match, isNotNull);
        rangeRequests++;
        final start = int.parse(match!.group(1)!);
        final end = int.parse(match.group(2)!);
        return http.Response.bytes(
          payload.sublist(start, end + 1),
          206,
          headers: {'content-range': 'bytes $start-$end/8'},
        );
      });
      final name = 'notdev-update-parallel-test.exe';
      final target = File('$profile\\Downloads\\$name');
      if (await target.exists()) await target.delete();
      try {
        final file = await UpdateDownloader(client).download(
          const AppUpdate(
            version: '1.3.2-ND12',
            notes: '',
            pageUrl: '',
            apkUrl: 'https://updates.example.test/file.exe',
            sha256: sha256,
            size: 8,
            assetName: name,
          ),
          onProgress: (_) {},
        );
        expect(await file.readAsBytes(), payload);
        expect(rangeRequests, 8);
      } finally {
        if (await target.exists()) await target.delete();
        client.close();
      }
    }, skip: userProfile == null || userProfile.isEmpty);

    test('falls back to a single stream when ranges are ignored', () async {
      final profile = userProfile;
      if (profile == null || profile.isEmpty) return;
      var regularGets = 0;
      final client = MockClient((request) async {
        if (request.method == 'HEAD') {
          return http.Response('', 200, headers: {'content-length': '8'});
        }
        if (request.headers.containsKey('range')) {
          return http.Response.bytes(payload, 200);
        }
        regularGets++;
        return http.Response.bytes(payload, 200);
      });
      final name = 'notdev-update-fallback-test.exe';
      final target = File('$profile\\Downloads\\$name');
      if (await target.exists()) await target.delete();
      try {
        final file = await UpdateDownloader(client).download(
          const AppUpdate(
            version: '1.3.2-ND12',
            notes: '',
            pageUrl: '',
            apkUrl: 'https://updates.example.test/file.exe',
            sha256: sha256,
            size: 8,
            assetName: name,
          ),
          onProgress: (_) {},
        );
        expect(await file.readAsBytes(), payload);
        expect(regularGets, 1);
      } finally {
        if (await target.exists()) await target.delete();
        client.close();
      }
    }, skip: userProfile == null || userProfile.isEmpty);
  });

}
)
            .firstMatch(request.headers['range'] ?? '');
        expect(match, isNotNull);
        rangeRequests++;
        final start = int.parse(match!.group(1)!);
        final end = int.parse(match.group(2)!);
        return http.Response.bytes(
          payload.sublist(start, end + 1),
          206,
          headers: {'content-range': 'bytes $start-$end/8'},
        );
      });
      final name = 'notdev-update-parallel-test.exe';
      final target = File('$profile\\Downloads\\$name');
      if (await target.exists()) await target.delete();
      try {
        final file = await UpdateDownloader(client).download(
          const AppUpdate(
            version: '1.3.2-ND12',
            notes: '',
            pageUrl: '',
            apkUrl: 'https://updates.example.test/file.exe',
            sha256: sha256,
            size: 8,
            assetName: name,
          ),
          onProgress: (_) {},
        );
        expect(await file.readAsBytes(), payload);
        expect(rangeRequests, 8);
      } finally {
        if (await target.exists()) await target.delete();
        client.close();
      }
    }, skip: userProfile == null || userProfile.isEmpty);

    test('falls back to a single stream when ranges are ignored', () async {
      final profile = userProfile;
      if (profile == null || profile.isEmpty) return;
      var regularGets = 0;
      final client = MockClient((request) async {
        if (request.method == 'HEAD') {
          return http.Response('', 200, headers: {'content-length': '8'});
        }
        if (request.headers.containsKey('range')) {
          return http.Response.bytes(payload, 200);
        }
        regularGets++;
        return http.Response.bytes(payload, 200);
      });
      final name = 'notdev-update-fallback-test.exe';
      final target = File('$profile\\Downloads\\$name');
      if (await target.exists()) await target.delete();
      try {
        final file = await UpdateDownloader(client).download(
          const AppUpdate(
            version: '1.3.2-ND12',
            notes: '',
            pageUrl: '',
            apkUrl: 'https://updates.example.test/file.exe',
            sha256: sha256,
            size: 8,
            assetName: name,
          ),
          onProgress: (_) {},
        );
        expect(await file.readAsBytes(), payload);
        expect(regularGets, 1);
      } finally {
        if (await target.exists()) await target.delete();
        client.close();
      }
    }, skip: userProfile == null || userProfile.isEmpty);
  });

}
