import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:notdev_vpn/services/updates.dart';

void main() {
  final userProfile = Platform.environment['USERPROFILE'];

  group('Update download resilience', () {
    test('resumes an interrupted byte range from its saved chunk', () async {
      final profile = userProfile;
      if (profile == null || profile.isEmpty) return;
      const payload = <int>[
        97, 98, 99, 100, 101, 102, 103, 104,
        105, 106, 107, 108, 109, 110, 111, 112,
      ];
      const digest = 'f39dac6cbaba535e2c207cd0cd8f154974223c848f727f98b3564cea569b41cf';
      const url = 'https://updates.example.test/resume.exe';
      const name = 'notdev-update-resume-test.exe';
      final target = File('$profile\\Downloads\\NotDev VPN\\$name');
      final partialChunk = File('${target.path}.part.chunk0');
      final metadata = File('${target.path}.part.resume.json');
      await partialChunk.parent.create(recursive: true);
      await partialChunk.writeAsBytes([payload.first]);
      await metadata.writeAsString(
        '{"url":"$url","sha256":"$digest","total":16}',
      );
      final requestedRanges = <String>[];
      final client = MockClient((request) async {
        if (request.method == 'HEAD') {
          return http.Response('', 200, headers: {'content-length': '16'});
        }
        final range = request.headers['range']!;
        requestedRanges.add(range);
        final match = RegExp(r'^bytes=([0-9]+)-([0-9]+)').firstMatch(range)!;
        expect(match.group(0), range);
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!);
        return http.Response.bytes(
          payload.sublist(start, end + 1),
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
            apkUrl: url,
            sha256: digest,
            size: 16,
            assetName: name,
          ),
          onProgress: (_) {},
        );
        expect(await file.readAsBytes(), payload);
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
      const digest = '9c56cc51b374c3ba189210d5b6d4bf57790d351c96c47c02190ecf1e430635ab';
      const name = 'notdev-update-direct-fallback-test.exe';
      final target = File('$profile\\Downloads\\NotDev VPN\\$name');
      final proxyClient = MockClient((_) async {
        throw http.ClientException('VPN proxy disconnected');
      });
      final directClient = MockClient((request) async {
        final range = request.headers['range']!;
        final match = RegExp(r'^bytes=([0-9]+)-([0-9]+)').firstMatch(range)!;
        expect(match.group(0), range);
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
            sha256: digest,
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
  });
}
