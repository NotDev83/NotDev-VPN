import 'package:notdev_vpn/models/traffic_usage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('daily traffic totals keep VPN and direct directions separate', () {
    const first = TrafficUsageDay(vpnDown: 120, vpnUp: 40, directDown: 15, directUp: 5);
    final next = first.add(vpnDown: 30, vpnUp: 10, directDown: 7, directUp: 3);

    expect(next.download, 172);
    expect(next.upload, 58);
    expect(next.total, 230);
    expect(next.vpnDown, 150);
    expect(next.directUp, 8);
  });

  test('daily traffic serializes and ignores malformed or negative values', () {
    final restored = TrafficUsageDay.fromJson({
      'vpnDown': 900,
      'vpnUp': -20,
      'directDown': 'bad',
      'directUp': 75,
    });

    expect(restored.vpnDown, 900);
    expect(restored.vpnUp, 0);
    expect(restored.directDown, 0);
    expect(restored.directUp, 75);
    expect(TrafficUsageDay.fromJson(restored.toJson()).total, 975);
  });
}
