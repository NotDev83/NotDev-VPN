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
          AppUpdate(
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

    test('resumes a previously downloaded partial range', () async {
      final profile = userProfile;
      if (profile == null || profile.isEmpty) return;
      const resumePayload = <int>[
        97, 98, 99, 100, 101, 102, 103, 104,
        105, 106, 107, 108, 109, 110, 111, 112,
      ];
      const resumeSha256 = 'f39dac6cbaba535e2c207cd0cd8f154974223c848f727f98b3564cea569b41cf';
      final name = 'notdev-update-resume-test.exe';
      final target = File('$profile\\Downloads\\$name');
      final firstChunk = File('${target.path}.part.chunk0');
      final metadata = File('${target.path}.part.resume.json');
      await firstChunk.parent.create(recursive: true);
      await firstChunk.writeAsBytes([resumePayload[0]]);
      await metadata.writeAsString(
        '{"url":"https://updates.example.test/resume.exe","sha256":"$resumeSha256","total":16}',
      );
      final requestedRanges = <String>[];
      final client = MockClient((request) async {
        if (request.method == 'HEAD') {
          return http.Response('', 200, headers: {'content-length': '16'});
        }
        final range = request.headers['range']!;
        requestedRanges.add(range);
        final match = RegExp(r'^bytes=([0-9]+)-([0-9]+)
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
          AppUpdate(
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
).firstMatch(range)!;
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!);
        return http.Response.bytes(
          resumePayload.sublist(start, end + 1),
          206,
          headers: {'content-range': 'bytes $start-$end/16'},
        );
      });
      try {
        final file = await UpdateDownloader(client).download(
          AppUpdate(
            version: '1.3.2-ND13',
            notes: '',
            pageUrl: '',
            apkUrl: 'https://updates.example.test/resume.exe',
            sha256: resumeSha256,
            size: 16,
            assetName: name,
          ),
          onProgress: (_) {},
        );
        expect(await file.readAsBytes(), resumePayload);
        expect(requestedRanges, contains('bytes=1-1'));
        expect(requestedRanges, isNot(contains('bytes=0-1')));
      } finally {
        client.close();
        for (final suffix in [
          '',
          '.part',
          '.part.resume.json',
          ...List.generate(8, (index) => '.part.chunk$index'),
        ]) {
          final file = File('${target.path}$suffix');
          if (await file.exists()) await file.delete();
        }
      }
    }, skip: userProfile == null || userProfile.isEmpty);

    test('switches to direct networking when the VPN proxy disconnects', () async {
      final profile = userProfile;
      if (profile == null || profile.isEmpty) return;
      const payload = <int>[97, 98, 99, 100, 101, 102, 103, 104];
      const sha256 = '9c56cc51b374c3ba189210d5b6d4bf57790d351c96c47c02190ecf1e430635ab';
      final name = 'notdev-update-direct-fallback-test.exe';
      final target = File('$profile\\Downloads\\$name');
      final proxyClient = MockClient((_) async {
        throw const SocketException('VPN proxy disconnected');
      });
      final directClient = MockClient((request) async {
        final range = request.headers['range']!;
        final match = RegExp(r'^bytes=([0-9]+)-([0-9]+)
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
          AppUpdate(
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
).firstMatch(range)!;
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!);
        return http.Response.bytes(
          payload.sublist(start, end + 1),
          206,
          headers: {'content-range': 'bytes $start-$end/8'},
        );
      });
      final downloader = UpdateDownloader.withFallbackClients(proxyClient, directClient);
      try {
        final file = await downloader.download(
          AppUpdate(
            version: '1.3.2-ND13',
            notes: '',
            pageUrl: '',
            apkUrl: 'https://updates.example.test/direct-fallback.exe',
            sha256: sha256,
            size: 8,
            assetName: name,
          ),
          onProgress: (_) {},
        );
        expect(await file.readAsBytes(), payload);
      } finally {
        proxyClient.close();
        downloader.close();
        for (final suffix in [
          '',
          '.part',
          '.part.resume.json',
          ...List.generate(8, (index) => '.part.chunk$index'),
        ]) {
          final file = File('${target.path}$suffix');
          if (await file.exists()) await file.delete();
        }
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
          AppUpdate(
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
