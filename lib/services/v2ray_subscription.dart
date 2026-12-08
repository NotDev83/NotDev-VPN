import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/settings.dart';
import 'chain_proxy.dart';
import 'proxy_uri.dart';

/// Parsed subscription content and the usage information Cloudflare/V2Ray panels expose.
class V2raySubscriptionPayload {
  final List<ChainProxy> configs;
  final int upload;
  final int download;
  final int total;
  final DateTime? expireAt;

  const V2raySubscriptionPayload({
    required this.configs,
    this.upload = 0,
    this.download = 0,
    this.total = 0,
    this.expireAt,
  });

  int get used => upload + download;

  factory V2raySubscriptionPayload.parse(
    String body, {
    String? subscriptionUserInfo,
  }) {
    final decoded = _decodeSubscriptionBody(body);
    final links = <String>{};
    for (final line in decoded.split(RegExp(r'[\r\n]+'))) {
      final value = line.trim();
      final schemeEnd = value.indexOf('://');
      if (schemeEnd <= 0) continue;
      final scheme = value.substring(0, schemeEnd).toLowerCase();
      if (!const {
        'vless', 'vmess', 'trojan', 'ss', 'socks', 'socks5', 'http',
      }.contains(scheme)) {
        continue;
      }
      links.add(value);
    }

    final configs = <ChainProxy>[];
    for (final link in links) {
      final info = ChainInfo.of(link);
      if (info == null || info.isWireGuard) continue;
      final name = info.uri.remark.isNotEmpty ? info.uri.remark : info.address;
      configs.add(ChainProxy(id: newChainId(), name: name, link: link));
    }
    if (configs.isEmpty) {
      throw const FormatException('The subscription contains no supported proxy configs.');
    }

    final usage = _parseUsage(subscriptionUserInfo);
    return V2raySubscriptionPayload(
      configs: configs,
      upload: usage.upload,
      download: usage.download,
      total: usage.total,
      expireAt: usage.expire > 0
          ? DateTime.fromMillisecondsSinceEpoch(usage.expire * 1000)
          : null,
    );
  }
}

String _decodeSubscriptionBody(String body) {
  final trimmed = body.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('The subscription response is empty.');
  }
  if (RegExp(r'(?:vless|vmess|trojan|ss|socks5?|http)://', caseSensitive: false)
      .hasMatch(trimmed)) {
    return trimmed;
  }
  try {
    final decoded = decodeBase64Loose(trimmed);
    if (RegExp(r'(?:vless|vmess|trojan|ss|socks5?|http)://', caseSensitive: false)
        .hasMatch(decoded)) {
      return decoded;
    }
  } on FormatException {
    // Report the same clear unsupported-content error below.
  }
  throw const FormatException('The subscription is not plain text or valid Base64 V2Ray links.');
}

({int upload, int download, int total, int expire}) _parseUsage(String? value) {
  var upload = 0, download = 0, total = 0, expire = 0;
  if (value == null) return (upload: 0, download: 0, total: 0, expire: 0);
  for (final part in value.split(';')) {
    final pair = part.trim().split('=');
    if (pair.length != 2) continue;
    final number = int.tryParse(pair[1].trim());
    if (number == null || number < 0) continue;
    switch (pair[0].trim().toLowerCase()) {
      case 'upload':
        upload = number;
      case 'download':
        download = number;
      case 'total':
        total = number;
      case 'expire':
        expire = number;
    }
  }
  return (upload: upload, download: download, total: total, expire: expire);
}

/// Fetches a subscription over HTTP(S), retaining the last successful data on caller failure.
Future<V2raySubscriptionPayload> fetchV2raySubscription(
  String address, {
  String? proxy,
}) async {
  final uri = Uri.tryParse(address.trim());
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const FormatException('Enter a valid HTTP or HTTPS subscription URL.');
  }
  final io = HttpClient();
  if (proxy != null && proxy.isNotEmpty) {
    io.findProxy = (_) => proxy;
  }
  final client = IOClient(io);
  try {
    final response = await client
        .get(uri, headers: const {'Accept': 'text/plain', 'User-Agent': 'NotDev-VPN'})
        .timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Subscription server returned HTTP ${response.statusCode}.', uri: uri);
    }
    return V2raySubscriptionPayload.parse(
      response.body,
      subscriptionUserInfo: response.headers['subscription-userinfo'],
    );
  } finally {
    client.close();
  }
}

/// Formats subscription bytes using decimal units, matching the subscription panel display.
String formatSubscriptionBytes(int bytes) {
  if (bytes < 0) return '—';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final digits = unit == 0 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}
