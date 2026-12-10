import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/services/v2ray_subscription.dart';

void main() {
  test('parses plain V2Ray links and subscription usage metadata', () {
    const body = 'vless://11111111-1111-4111-8111-111111111111@example.com:443?type=ws&security=tls#Primary';
    final payload = V2raySubscriptionPayload.parse(
      body,
      subscriptionUserInfo: 'upload=100; download=200; total=1000; expire=1893456000',
    );

    expect(payload.configs, hasLength(1));
    expect(payload.configs.single.name, 'Primary');
    expect(payload.configs.single.link, body);
    expect(payload.upload, 100);
    expect(payload.download, 200);
    expect(payload.total, 1000);
    expect(payload.used, 300);
    expect(payload.expireAt, DateTime.fromMillisecondsSinceEpoch(1893456000000));
  });

  test('decodes Base64 subscriptions and ignores duplicate links', () {
    const link = 'vless://11111111-1111-4111-8111-111111111111@example.com:443#Primary';
    final encoded = base64.encode(utf8.encode('$link\n$link'));
    final payload = V2raySubscriptionPayload.parse(encoded);
    expect(payload.configs, hasLength(1));
  });

  test('rejects unsupported subscription content', () {
    expect(
      () => V2raySubscriptionPayload.parse('not a subscription'),
      throwsFormatException,
    );
  });

  test('formats usage with decimal units', () {
    expect(formatSubscriptionBytes(3_100_000), '3.1 MB');
    expect(formatSubscriptionBytes(1_000_000_000_000), '1.0 TB');
  });
}
