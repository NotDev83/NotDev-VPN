import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'local_proxy.dart';

/// An exit IP and its two-letter country code (if known).
typedef IpInfo = ({String ip, String? country});

/// The two exit IPs the BPB panel shows: one for sites behind Cloudflare
/// (reached through the worker's proxy IP) and one for all other sites.
class MyIps {
  final IpInfo? cloudflare;
  final IpInfo? other;
  const MyIps({this.cloudflare, this.other});
}

/// Looks up both IPs through [proxyPort] (the tunnel's local proxy); the app's own
/// traffic is excluded from the VPN, so a direct request would show the real IP.
Future<MyIps> fetchMyIps({required int proxyPort}) async {
  final client = proxiedClient(proxyPort);
  final nocache = DateTime.now().millisecondsSinceEpoch;

  Future<String?> get(String url) async {
    try {
      final res = await client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      return res.statusCode == 200 ? res.body : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> ipApiCoCountry(String address) async {
    try {
      final response = await client
          .get(Uri.https('ipapi.co', '/$address/country/'))
          .timeout(const Duration(seconds: 12));
      return response.statusCode == 200
          ? parseIpApiCoCountry(response.body)
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<IpInfo?> ipApi({String? ip}) async {
    final path = ip == null ? '/json/' : '/json/$ip';
    final body = await get(
      Uri.http('ip-api.com', path, {
        'fields': 'query,countryCode',
        'nocache': '$nocache',
      }).toString(),
    );
    if (body != null) {
      try {
        final data = jsonDecode(body) as Map<String, dynamic>;
        final query = data['query'] as String?;
        if (query != null && InternetAddress.tryParse(query) != null) {
          final country = (data['countryCode'] as String?)?.trim().toUpperCase();
          if (country != null && RegExp(r'^[A-Z]{2}

  Future<IpInfo?> cloudflareTargets() async {
    // icanhazip is reached through the Cloudflare worker's proxy IP.
    final body = await get('https://ipv4.icanhazip.com');
    final ip = body?.trim();
    if (ip == null || InternetAddress.tryParse(ip) == null) return null;
    return ipApi(ip: ip);
  }

  try {
    final results = await Future.wait([cloudflareTargets(), ipApi()]);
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
http.Client proxiedClient(int? proxyPort, {Duration connectTimeout = const Duration(seconds: 15)}) {
  final inner = HttpClient()..connectionTimeout = connectTimeout;
  if (proxyPort != null) LocalProxy.apply(inner, port: proxyPort);
  return IOClient(inner);
}

/// Parses the two-letter country code returned by ip-api.com.
String? parseIpApiCountry(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final code = (data['countryCode'] as String?)?.trim().toUpperCase();
    return code != null && RegExp(r'^[A-Z]{2}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty) return const {};
  final client = proxiedClient(proxyPort);
  final nocache = DateTime.now().millisecondsSinceEpoch;
  try {
    final results = await Future.wait(uniqueIps.map((ip) async {
      try {
        final uri = Uri.http('ip-api.com', '/json/$ip', {
          'fields': 'countryCode',
          'nocache': '$nocache',
        });
        final response = await client.get(uri).timeout(const Duration(seconds: 20));
        final country = response.statusCode == 200
            ? parseIpApiCountry(response.body)
            : null;
        if (country != null) return MapEntry(ip, country);

        // ip-api.com is HTTP-only on its free endpoint and may be closed by some exits.
        // Retry over HTTPS so Tor / restrictive exit nodes can still resolve the flag.
        final fallback = await client
            .get(Uri.https('ipapi.co', '/$ip/country/'))
            .timeout(const Duration(seconds: 12));
        final fallbackCountry = fallback.statusCode == 200
            ? parseIpApiCoCountry(fallback.body)
            : null;
        return fallbackCountry == null ? null : MapEntry(ip, fallbackCountry);
      } catch (_) {
        return null;
      }
    }));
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
).hasMatch(country)) {
            return (ip: query, country: country);
          }
          return (ip: query, country: await ipApiCoCountry(query));
        }
      } catch (_) {
        // ip-api may be blocked while the proxy itself is healthy.
      }
    }
    if (ip != null) {
      return (ip: ip, country: await ipApiCoCountry(ip));
    }
    final fallbacks = await Future.wait([
      get('https://api.ipify.org'),
      get('https://ifconfig.me/ip'),
      get('https://ipv4.icanhazip.com'),
    ]);
    for (final body in fallbacks) {
      final address = body?.trim();
      if (address != null && InternetAddress.tryParse(address) != null) {
        return (ip: address, country: await ipApiCoCountry(address));
      }
    }
    return null;
  }

  Future<IpInfo?> cloudflareTargets() async {
    // icanhazip is reached through the Cloudflare worker's proxy IP.
    final body = await get('https://ipv4.icanhazip.com');
    final ip = body?.trim();
    if (ip == null || InternetAddress.tryParse(ip) == null) return null;
    return ipApi(ip: ip);
  }

  try {
    final results = await Future.wait([cloudflareTargets(), ipApi()]);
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
http.Client proxiedClient(int? proxyPort, {Duration connectTimeout = const Duration(seconds: 15)}) {
  final inner = HttpClient()..connectionTimeout = connectTimeout;
  if (proxyPort != null) LocalProxy.apply(inner, port: proxyPort);
  return IOClient(inner);
}

/// Parses the two-letter country code returned by ip-api.com.
String? parseIpApiCountry(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final code = (data['countryCode'] as String?)?.trim().toUpperCase();
    return code != null && code.length == 2 && RegExp(r'^[A-Z]{2}').hasMatch(code)
        ? code
        : null;
  } catch (_) {
    return null;
  }
}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty) return const {};
  final client = proxiedClient(proxyPort);
  final nocache = DateTime.now().millisecondsSinceEpoch;
  try {
    final results = await Future.wait(uniqueIps.map((ip) async {
      try {
        final uri = Uri.http('ip-api.com', '/json/$ip', {
          'fields': 'countryCode',
          'nocache': '$nocache',
        });
        final response = await client.get(uri).timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) return null;
        final country = parseIpApiCountry(response.body);
        return country == null ? null : MapEntry(ip, country);
      } catch (_) {
        return null;
      }
    }));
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
).hasMatch(code) ? code : null;
  } catch (_) {
    return null;
  }
}

/// Parses ipapi.co's plain-text country endpoint (e.g. "US").
String? parseIpApiCoCountry(String body) {
  final code = body.trim().toUpperCase();
  return RegExp(r'^[A-Z]{2}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty) return const {};
  final client = proxiedClient(proxyPort);
  final nocache = DateTime.now().millisecondsSinceEpoch;
  try {
    final results = await Future.wait(uniqueIps.map((ip) async {
      try {
        final uri = Uri.http('ip-api.com', '/json/$ip', {
          'fields': 'countryCode',
          'nocache': '$nocache',
        });
        final response = await client.get(uri).timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) return null;
        final country = parseIpApiCountry(response.body);
        return country == null ? null : MapEntry(ip, country);
      } catch (_) {
        return null;
      }
    }));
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
).hasMatch(country)) {
            return (ip: query, country: country);
          }
          return (ip: query, country: await ipApiCoCountry(query));
        }
      } catch (_) {
        // ip-api may be blocked while the proxy itself is healthy.
      }
    }
    if (ip != null) {
      return (ip: ip, country: await ipApiCoCountry(ip));
    }
    final fallbacks = await Future.wait([
      get('https://api.ipify.org'),
      get('https://ifconfig.me/ip'),
      get('https://ipv4.icanhazip.com'),
    ]);
    for (final body in fallbacks) {
      final address = body?.trim();
      if (address != null && InternetAddress.tryParse(address) != null) {
        return (ip: address, country: await ipApiCoCountry(address));
      }
    }
    return null;
  }

  Future<IpInfo?> cloudflareTargets() async {
    // icanhazip is reached through the Cloudflare worker's proxy IP.
    final body = await get('https://ipv4.icanhazip.com');
    final ip = body?.trim();
    if (ip == null || InternetAddress.tryParse(ip) == null) return null;
    return ipApi(ip: ip);
  }

  try {
    final results = await Future.wait([cloudflareTargets(), ipApi()]);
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
http.Client proxiedClient(int? proxyPort, {Duration connectTimeout = const Duration(seconds: 15)}) {
  final inner = HttpClient()..connectionTimeout = connectTimeout;
  if (proxyPort != null) LocalProxy.apply(inner, port: proxyPort);
  return IOClient(inner);
}

/// Parses the two-letter country code returned by ip-api.com.
String? parseIpApiCountry(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final code = (data['countryCode'] as String?)?.trim().toUpperCase();
    return code != null && code.length == 2 && RegExp(r'^[A-Z]{2}').hasMatch(code)
        ? code
        : null;
  } catch (_) {
    return null;
  }
}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty) return const {};
  final client = proxiedClient(proxyPort);
  final nocache = DateTime.now().millisecondsSinceEpoch;
  try {
    final results = await Future.wait(uniqueIps.map((ip) async {
      try {
        final uri = Uri.http('ip-api.com', '/json/$ip', {
          'fields': 'countryCode',
          'nocache': '$nocache',
        });
        final response = await client.get(uri).timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) return null;
        final country = parseIpApiCountry(response.body);
        return country == null ? null : MapEntry(ip, country);
      } catch (_) {
        return null;
      }
    }));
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
).hasMatch(code) ? code : null;
}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty) return const {};
  final client = proxiedClient(proxyPort);
  final nocache = DateTime.now().millisecondsSinceEpoch;
  try {
    final results = await Future.wait(uniqueIps.map((ip) async {
      try {
        final uri = Uri.http('ip-api.com', '/json/$ip', {
          'fields': 'countryCode',
          'nocache': '$nocache',
        });
        final response = await client.get(uri).timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) return null;
        final country = parseIpApiCountry(response.body);
        return country == null ? null : MapEntry(ip, country);
      } catch (_) {
        return null;
      }
    }));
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
).hasMatch(country)) {
            return (ip: query, country: country);
          }
          return (ip: query, country: await ipApiCoCountry(query));
        }
      } catch (_) {
        // ip-api may be blocked while the proxy itself is healthy.
      }
    }
    if (ip != null) {
      return (ip: ip, country: await ipApiCoCountry(ip));
    }
    final fallbacks = await Future.wait([
      get('https://api.ipify.org'),
      get('https://ifconfig.me/ip'),
      get('https://ipv4.icanhazip.com'),
    ]);
    for (final body in fallbacks) {
      final address = body?.trim();
      if (address != null && InternetAddress.tryParse(address) != null) {
        return (ip: address, country: await ipApiCoCountry(address));
      }
    }
    return null;
  }

  Future<IpInfo?> cloudflareTargets() async {
    // icanhazip is reached through the Cloudflare worker's proxy IP.
    final body = await get('https://ipv4.icanhazip.com');
    final ip = body?.trim();
    if (ip == null || InternetAddress.tryParse(ip) == null) return null;
    return ipApi(ip: ip);
  }

  try {
    final results = await Future.wait([cloudflareTargets(), ipApi()]);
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
http.Client proxiedClient(int? proxyPort, {Duration connectTimeout = const Duration(seconds: 15)}) {
  final inner = HttpClient()..connectionTimeout = connectTimeout;
  if (proxyPort != null) LocalProxy.apply(inner, port: proxyPort);
  return IOClient(inner);
}

/// Parses the two-letter country code returned by ip-api.com.
String? parseIpApiCountry(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final code = (data['countryCode'] as String?)?.trim().toUpperCase();
    return code != null && code.length == 2 && RegExp(r'^[A-Z]{2}').hasMatch(code)
        ? code
        : null;
  } catch (_) {
    return null;
  }
}

/// Looks up only country codes for already-known exit IPs, preserving the original IP results.
Future<Map<String, String>> fetchIpCountries(
  Iterable<String> ips, {
  required int proxyPort,
}) async {
  final uniqueIps = ips.toSet();
  if (uniqueIps.isEmpty) return const {};
  final client = proxiedClient(proxyPort);
  final nocache = DateTime.now().millisecondsSinceEpoch;
  try {
    final results = await Future.wait(uniqueIps.map((ip) async {
      try {
        final uri = Uri.http('ip-api.com', '/json/$ip', {
          'fields': 'countryCode',
          'nocache': '$nocache',
        });
        final response = await client.get(uri).timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) return null;
        final country = parseIpApiCountry(response.body);
        return country == null ? null : MapEntry(ip, country);
      } catch (_) {
        return null;
      }
    }));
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
