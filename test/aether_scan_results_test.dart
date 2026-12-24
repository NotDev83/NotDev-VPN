import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/services/aether_scan_results.dart';
import 'package:notdev_vpn/services/vpn_channel.dart';

void main() {
  group('Aether scan result merging', () {
    test('keeps verified endpoints sorted by measured RTT', () {
      var results = <AetherScanResult>[];
      results = mergeAetherScanResults(
        results,
        const AetherScanResult(endpoint: 'slow:443', pingMs: 80),
      );
      results = mergeAetherScanResults(
        results,
        const AetherScanResult(endpoint: 'fast:443', pingMs: 20),
      );

      expect(
        results.map((result) => result.endpoint),
        ['fast:443', 'slow:443'],
      );
    });

    test('limits live results and drops slower candidates beyond the limit', () {
      var results = <AetherScanResult>[];
      results = mergeAetherScanResults(
        results,
        const AetherScanResult(endpoint: 'slow:443', pingMs: 80),
        limit: 2,
      );
      results = mergeAetherScanResults(
        results,
        const AetherScanResult(endpoint: 'middle:443', pingMs: 40),
        limit: 2,
      );
      results = mergeAetherScanResults(
        results,
        const AetherScanResult(endpoint: 'fast:443', pingMs: 10),
        limit: 2,
      );

      expect(
        results.map((result) => result.endpoint),
        ['fast:443', 'middle:443'],
      );
    });

    test('updates a live endpoint when its verified RTT improves', () {
      var results = [
        const AetherScanResult(endpoint: 'slow:443', pingMs: 80),
        const AetherScanResult(endpoint: 'fast:443', pingMs: 30),
      ];

      results = mergeAetherScanResults(
        results,
        const AetherScanResult(endpoint: 'slow:443', pingMs: 15),
      );

      expect(results, hasLength(2));
      expect(results.first.endpoint, 'slow:443');
      expect(results.first.pingMs, 15);
      expect(results.last.endpoint, 'fast:443');
    });
  });
}
