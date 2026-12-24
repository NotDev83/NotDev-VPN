import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'local_proxy.dart';

/// A public/exit IP with its country code and ISP when the provider supplies them.
typedef IpInfo = ({String ip, String? country, String? isp});

/// The two exit IPs the BPB panel shows: one for sites behind Cloudflare
/// (reached through the worker's proxy IP) and one for all other sites.
class MyIps {
  final IpInfo? cloudflare;
  final IpInfo? other;
  /// The device's direct ISP-facing address, fetched outside the VPN tunnel.
  final IpInfo? local;
  const MyIps({this.cloudflare, this.other, this.local});
}

/// Builds the selected provider URL. Presets and custom templates use {ip} when
/// looking up a known address; when omitted, the provider is asked for this exit IP.
Uri buildConnectionInfoUri(String template, {String? ip}) {
  var raw = template;
  if (ip != null) {
    raw = raw.replaceAll('{ip}', Uri.encodeComponent(ip));
  } else if (template.contains('api.internetdata.io/{ip}')) {
    raw = template.replaceAll('{ip}', 'myip');
  } else {
    raw = raw.replaceAll('/{ip}', '').replaceAll('{ip}', '');
  }
  var uri = Uri.parse(raw);
  if (ip == null) {
    final parameters = Map<String, String>.from(uri.queryParameters)
      ..removeWhere((key, value) => value.isEmpty);
    if (parameters.isEmpty) {
      // Dart's Uri.replace(query: '') retains an explicit empty '?' marker.
      // Remove the raw query component while preserving a possible fragment.
      final value = uri.toString();
      final queryStart = value.indexOf('?');
      if (queryStart >= 0) {
        final fragmentStart = value.indexOf('#', queryStart);
        uri = Uri.parse(
          value.substring(0, queryStart) +
              (fragmentStart < 0 ? '' : value.substring(fragmentStart)),
        );
      }
    } else {
      uri = uri.replace(queryParameters: parameters);
    }
  }
  return uri;
}

IpInfo? parseConnectionInfo(String body, {String? expectedIp}) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final data = Map<String, dynamic>.from(decoded);
    final location = data['location'] is Map
        ? Map<String, dynamic>.from(data['location'] as Map)
        : const <String, dynamic>{};
    final connection = data['connection'] is Map
        ? Map<String, dynamic>.from(data['connection'] as Map)
        : const <String, dynamic>{};
    String? countryCode(Object? value) {
      if (value is! String) return null;
      final code = value.trim().toUpperCase();
      return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
    }

    final country =
        countryCode(data['countryCode']) ??
        countryCode(data['country_code']) ??
        countryCode(location['country']) ??
        countryCode(location['country_code']) ??
        countryCode(data['country']);
    final reportedIp =
        data['query']?.toString() ??
        data['ip']?.toString() ??
        data['address']?.toString();
    if (expectedIp != null &&
        reportedIp != null &&
        reportedIp.trim() != expectedIp) {
      return null;
    }
    final rawIp = expectedIp ?? reportedIp;
    if (rawIp == null || InternetAddress.tryParse(rawIp.trim()) == null) {
      return null;
    }
    String? isp;
    for (final value in [
      data['isp'],
      data['org'],
      data['organization'],
      data['as'],
      connection['isp'],
      connection['org'],
      connection['organization'],
      connection['domain'],
    ]) {
      if (value is String && value.trim().isNotEmpty) {
        isp = value.trim();
        break;
      }
    }
    return (ip: rawIp.trim(), country: country, isp: isp);
  } catch (_) {
    return null;
  }
}

/// Parses the direct GeoJS ISP response used by BPB for the physical network.
IpInfo? parseMyIspInfo(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final data = Map<String, dynamic>.from(decoded);
    final ip = data['ip']?.toString().trim();
    if (ip == null || InternetAddress.tryParse(ip) == null) return null;
    final rawCountry = data['country_code']?.toString().trim().toUpperCase();
    final country = rawCountry != null && RegExp(r'^[A-Z]{2}
  Future<String?> get(Uri uri) async {
    try {
      final response = await client
          .get(uri)
          .timeout(const Duration(seconds: 20));
      return response.statusCode == 200 ? response.body : null;
    } catch (_) {
      return null;
    }
  }

  Future<IpInfo?> lookup({String? ip}) async {
    if (ip != null && !infoUrl.contains('{ip}')) return null;
    try {
      final body = await get(buildConnectionInfoUri(infoUrl, ip: ip));
      return body == null ? null : parseConnectionInfo(body, expectedIp: ip);
    } catch (_) {
      return null;
    }
  }

  Future<IpInfo?> cloudflareTarget() async {
    // Discover the worker IP separately, then use the selected provider for its location.
    final host = Uri.tryParse(infoUrl)?.host.toLowerCase();
    final discoveryUrl = switch (host) {
      'api-ipv6.ip.sb' => 'https://api-ipv6.ip.sb/ip',
      'api-ipv4.ip.sb' => 'https://api-ipv4.ip.sb/ip',
      _ => 'https://ipv4.icanhazip.com',
    };
    final body = await get(Uri.parse(discoveryUrl));
    final ip = body?.trim();
    if (ip == null || InternetAddress.tryParse(ip) == null) return null;
    return lookup(ip: ip);
  }

  try {
    final results = await Future.wait([cloudflareTarget(), lookup(), localFuture]);
    return MyIps(
      cloudflare: results[0],
      other: results[1],
      local: results[2],
    );
  } finally {
    client.close();
  }
}

/// "DE" → 🇩🇪 (regional indicator symbols).
String countryFlag(String code) => String.fromCharCodes(
  code.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 0x41),
);

/// HTTP client that goes through the tunnel when [proxyPort] is set.
http.Client proxiedClient(
  int? proxyPort, {
  Duration connectTimeout = const Duration(seconds: 15),
}) {
  final inner = HttpClient()..connectionTimeout = connectTimeout;
  if (proxyPort != null) LocalProxy.apply(inner, port: proxyPort);
  return IOClient(inner);
}

/// Parses the two-letter country code returned by ip-api.com.
String? parseIpApiCountry(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final code = (data['countryCode'] as String?)?.trim().toUpperCase();
    return code != null && RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
  } catch (_) {
    return null;
  }
}

/// Parses ipapi.co's plain-text country endpoint (e.g. "US").
String? parseIpApiCoCountry(String body) {
  final code = body.trim().toUpperCase();
  return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
  required String infoUrl,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty || !infoUrl.contains('{ip}')) return const {};
  final client = proxiedClient(proxyPort);
  try {
    final results = await Future.wait(
      uniqueIps.map((ip) async {
        try {
          final response = await client
              .get(buildConnectionInfoUri(infoUrl, ip: ip))
              .timeout(const Duration(seconds: 20));
          if (response.statusCode != 200) return null;
          final info = parseConnectionInfo(response.body, expectedIp: ip);
          final country = info?.country;
          return country == null ? null : MapEntry(ip, country);
        } catch (_) {
          return null;
        }
      }),
    );
    return {
      for (final result in results)
        if (result != null) result.key: result.value,
    };
  } finally {
    client.close();
  }
}

/// This phone's IPv4 address on a local network (Wi-Fi, hotspot, USB tethering), for
/// devices using its proxy over LAN. Null when it's on none (e.g. mobile data only).
Future<String?> lanIPv4() async {
  // Lower is preferred; mobile data (rmnet/ccmni) and the VPN's own TUN aren't LANs.
  int? rank(String name) => switch (name) {
    _ when name.startsWith('wlan') => 0, // Wi-Fi
    _ when name.startsWith('swlan') || name.startsWith('ap') => 1, // hotspot
    _
        when name.startsWith('rndis') ||
            name.startsWith('usb') ||
            name.startsWith('eth') =>
      2, // tethering
    _ => null,
  };
  try {
    final found = <(int, String)>[
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      ))
        if (rank(i.name) case final r?)
          for (final a in i.addresses)
            if (!a.isLoopback && !a.isLinkLocal) (r, a.address),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return found.firstOrNull?.$2;
  } catch (_) {
    return null;
  }
}
).hasMatch(rawCountry)
        ? rawCountry
        : null;
    final rawIsp = data['organization_name'] ?? data['organization'] ?? data['isp'];
    final isp = rawIsp is String && rawIsp.trim().isNotEmpty
        ? rawIsp.trim()
        : null;
    return (ip: ip, country: country, isp: isp);
  } catch (_) {
    return null;
  }
}

/// Fetches the local ISP identity directly, independently of the configured exit-IP provider.
Future<IpInfo?> fetchMyIspIp() async {
  try {
    final uri = Uri.https('ipv4.geojs.io', '/v1/ip/geo.json', {
      'nocache': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    final response = await http.get(uri).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;
    return parseMyIspInfo(response.body);
  } catch (_) {
    return null;
  }
}

/// Looks up the direct ISP identity in parallel with the tunnel exit IPs.
/// Disconnected mode intentionally does not depend on the configurable exit-info URL.
Future<MyIps> fetchMyIps({
  required int? proxyPort,
  required String infoUrl,
  Future<IpInfo?> Function()? localIspLookup,
}) async {
  Future<IpInfo?> loadLocal() async {
    try {
      return await (localIspLookup ?? fetchMyIspIp)();
    } catch (_) {
      return null;
    }
  }
  final localFuture = loadLocal();
  if (proxyPort == null) return MyIps(local: await localFuture);
  final client = proxiedClient(proxyPort);
  Future<String?> get(Uri uri) async {
    try {
      final response = await client
          .get(uri)
          .timeout(const Duration(seconds: 20));
      return response.statusCode == 200 ? response.body : null;
    } catch (_) {
      return null;
    }
  }

  Future<IpInfo?> lookup({String? ip}) async {
    if (ip != null && !infoUrl.contains('{ip}')) return null;
    try {
      final body = await get(buildConnectionInfoUri(infoUrl, ip: ip));
      return body == null ? null : parseConnectionInfo(body, expectedIp: ip);
    } catch (_) {
      return null;
    }
  }

  Future<IpInfo?> cloudflareTarget() async {
    // Discover the worker IP separately, then use the selected provider for its location.
    final host = Uri.tryParse(infoUrl)?.host.toLowerCase();
    final discoveryUrl = switch (host) {
      'api-ipv6.ip.sb' => 'https://api-ipv6.ip.sb/ip',
      'api-ipv4.ip.sb' => 'https://api-ipv4.ip.sb/ip',
      _ => 'https://ipv4.icanhazip.com',
    };
    final body = await get(Uri.parse(discoveryUrl));
    final ip = body?.trim();
    if (ip == null || InternetAddress.tryParse(ip) == null) return null;
    return lookup(ip: ip);
  }

  try {
    if (proxyPort == null) {
      return MyIps(other: await lookup());
    }
    final results = await Future.wait([cloudflareTarget(), lookup()]);
    return MyIps(cloudflare: results[0], other: results[1]);
  } finally {
    client.close();
  }
}

/// "DE" → 🇩🇪 (regional indicator symbols).
String countryFlag(String code) => String.fromCharCodes(
  code.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 0x41),
);

/// HTTP client that goes through the tunnel when [proxyPort] is set.
http.Client proxiedClient(
  int? proxyPort, {
  Duration connectTimeout = const Duration(seconds: 15),
}) {
  final inner = HttpClient()..connectionTimeout = connectTimeout;
  if (proxyPort != null) LocalProxy.apply(inner, port: proxyPort);
  return IOClient(inner);
}

/// Parses the two-letter country code returned by ip-api.com.
String? parseIpApiCountry(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final code = (data['countryCode'] as String?)?.trim().toUpperCase();
    return code != null && RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
  } catch (_) {
    return null;
  }
}

/// Parses ipapi.co's plain-text country endpoint (e.g. "US").
String? parseIpApiCoCountry(String body) {
  final code = body.trim().toUpperCase();
  return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
  required String infoUrl,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty || !infoUrl.contains('{ip}')) return const {};
  final client = proxiedClient(proxyPort);
  try {
    final results = await Future.wait(
      uniqueIps.map((ip) async {
        try {
          final response = await client
              .get(buildConnectionInfoUri(infoUrl, ip: ip))
              .timeout(const Duration(seconds: 20));
          if (response.statusCode != 200) return null;
          final info = parseConnectionInfo(response.body, expectedIp: ip);
          final country = info?.country;
          return country == null ? null : MapEntry(ip, country);
        } catch (_) {
          return null;
        }
      }),
    );
    return {
      for (final result in results)
        if (result != null) result.key: result.value,
    };
  } finally {
    client.close();
  }
}

/// This phone's IPv4 address on a local network (Wi-Fi, hotspot, USB tethering), for
/// devices using its proxy over LAN. Null when it's on none (e.g. mobile data only).
Future<String?> lanIPv4() async {
  // Lower is preferred; mobile data (rmnet/ccmni) and the VPN's own TUN aren't LANs.
  int? rank(String name) => switch (name) {
    _ when name.startsWith('wlan') => 0, // Wi-Fi
    _ when name.startsWith('swlan') || name.startsWith('ap') => 1, // hotspot
    _
        when name.startsWith('rndis') ||
            name.startsWith('usb') ||
            name.startsWith('eth') =>
      2, // tethering
    _ => null,
  };
  try {
    final found = <(int, String)>[
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      ))
        if (rank(i.name) case final r?)
          for (final a in i.addresses)
            if (!a.isLoopback && !a.isLinkLocal) (r, a.address),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return found.firstOrNull?.$2;
  } catch (_) {
    return null;
  }
}
