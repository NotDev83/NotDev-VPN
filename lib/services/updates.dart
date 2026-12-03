import 'dart:convert';

import 'package:http/http.dart' as http;

import '../product.dart';

/// A newer release on GitHub (see [UpdateChecker]).
class AppUpdate {
  final String version;
  final String notes;
  final String pageUrl;
  final String? apkUrl;

  const AppUpdate({required this.version, required this.notes, required this.pageUrl, this.apkUrl});
}

class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);

  @override
  String toString() => message;
}

class UpdateChecker {
  static const repository = 'bia-pain-bache/BPB-VPN';
  static const _latest = 'https://api.github.com/repos/$repository/releases/latest';
  static const desktopRepository = 'NottDevv/NotDev-VPN';
  static const _desktopReleases = 'https://api.github.com/repos/$desktopRepository/releases?per_page=100';

  final http.Client client;
  const UpdateChecker(this.client);

  Future<Map<String, dynamic>> _latestRelease(String url) async {
    final http.Response res;
    try {
      res = await client.get(
        Uri.parse(url),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw UpdateException("Can't reach GitHub: $e");
    }
    if (res.statusCode == 404) {
      throw const UpdateException(
        'GitHub returned 404. The repository may be private or have no published release; update status is unknown.',
      );
    }
    if (res.statusCode != 200) {
      throw UpdateException('GitHub answered HTTP ${res.statusCode}');
    }
    try {
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw const UpdateException('Unexpected answer from GitHub');
    }
  }

  Future<List<Map<String, dynamic>>> _desktopReleaseList() async {
    final http.Response res;
    try {
      res = await client.get(
        Uri.parse(_desktopReleases),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw UpdateException("Can't reach GitHub: $e");
    }
    if (res.statusCode == 404) {
      throw const UpdateException(
        'GitHub returned 404. The repository may be private or have no published releases; update status is unknown.',
      );
    }
    if (res.statusCode != 200) {
      throw UpdateException('GitHub answered HTTP ${res.statusCode}');
    }
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is! List) throw const FormatException('Expected a release list');
      return decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    } catch (_) {
      throw const UpdateException('Unexpected answer from GitHub releases list');
    }
  }

  Future<AppUpdate?> check({required String installed, required List<String> abis}) async {
    final json = await _latestRelease(_latest);
    final version = '${json['tag_name'] ?? ''}'.replaceFirst(RegExp('^v'), '');
    if (compareVersions(version, installed) <= 0) return null;
    final assets = (json['assets'] as List? ?? const []).whereType<Map>();
    String? apkUrl;
    for (final abi in abis) {
      apkUrl = assets
          .where((a) => '${a['name']}'.endsWith('-$abi.apk'))
          .map((a) => '${a['browser_download_url']}')
          .firstOrNull;
      if (apkUrl != null) break;
    }
    return AppUpdate(
      version: version,
      notes: '${json['body'] ?? ''}'.trim(),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$repository/releases'}',
      apkUrl: apkUrl,
    );
  }

  /// Windows: selects the latest release for this product, compares semantic version and build,
  /// then downloads only the matching product's installer.
  Future<AppUpdate?> checkDesktop({required String installed}) async {
    final releases = await _desktopReleaseList();
    final prefix = desktopReleaseTagPrefix;
    Map<String, dynamic>? selectedRelease;
    ({String version, int build})? selectedVersion;

    for (final release in releases) {
      if (release['draft'] == true || release['prerelease'] == true) continue;
      final tag = '${release['tag_name'] ?? ''}';
      if (isFirefoxProduct) {
        if (!tag.startsWith('firefox-v')) continue;
      } else {
        if (!tag.startsWith('v') || tag.startsWith('firefox-v')) continue;
      }
      final parseTag = isFirefoxProduct ? tag.substring('firefox-'.length) : tag;
      final parsed = parseDesktopVersion(parseTag);
      if (parsed == null) continue;
      final current = selectedVersion;
      if (current == null ||
          compareVersions(parsed.version, current.version) > 0 ||
          (compareVersions(parsed.version, current.version) == 0 && parsed.build > current.build)) {
        selectedRelease = release;
        selectedVersion = parsed;
      }
    }

    final json = selectedRelease;
    final latest = selectedVersion;
    if (json == null || latest == null) {
      throw UpdateException('No published ${isFirefoxProduct ? 'Firefox' : 'standard'} desktop release was found.');
    }

    final current = parseDesktopVersion(installed);
    if (current == null) {
      throw const UpdateException('The installed desktop version has an unsupported format.');
    }
    final comparison = compareVersions(latest.version, current.version);
    final isNewer = comparison > 0 || (comparison == 0 && latest.build > current.build);
    if (!isNewer) return null;

    final installerName = desktopInstallerAssetName(latest.version);
    final assets = (json['assets'] as List? ?? const []).whereType<Map>();
    final installer = assets
        .where((a) => a['name'] == installerName)
        .map((a) => '${a['browser_download_url']}')
        .firstOrNull;
    if (installer == null || installer.isEmpty || installer == 'null') {
      throw UpdateException(
        'A newer desktop release exists, but its matching installer ($installerName) is not attached yet.',
      );
    }
    return AppUpdate(
      version: '${latest.version} Build ${latest.build}',
      notes: _shortReleaseNotes('${json['body'] ?? ''}'),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$desktopRepository/releases'}',
      apkUrl: installer,
    );
  }

  /// Accepts tags such as v1.2.2-build.353 and installed strings such as 1.2.2 Build 353.
  static ({String version, int build})? parseDesktopVersion(String value) {
    final match = RegExp(
      r'^v?(\d+\.\d+\.\d+)(?:[- ]build[. ]?(\d+))?$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    if (match == null) return null;
    return (version: match.group(1)!, build: int.tryParse(match.group(2) ?? '') ?? 0);
  }

  static String _shortReleaseNotes(String body) {
    final lines = body.split(RegExp(r'\r?\n'));
    var inNotes = false;
    final bullets = <String>[];
    for (final raw in lines) {
      final line = raw.trim();
      if (RegExp(r'^#{1,6}\s*(what.?s changed|release notes)\s*$', caseSensitive: false).hasMatch(line)) {
        inNotes = true;
        continue;
      }
      if (inNotes && RegExp(r'^#{1,6}\s+').hasMatch(line)) break;
      if (!inNotes || !RegExp(r'^[-*]\s+').hasMatch(line)) continue;
      var item = line.replaceFirst(RegExp(r'^[-*]\s+'), '');
      item = item.replaceAll(RegExp(r'[\x60*_]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (item.isEmpty) continue;
      if (item.length > 112) item = '${item.substring(0, 109).trimRight()}…';
      bullets.add(item);
      if (bullets.length == 3) break;
    }
    return bullets.map((item) => '• $item').join('\n');
  }
}

/// Compares "X.Y.Z" versions numerically (missing or non-numeric parts count as 0); anything
/// after a "+" or "-" (build number, pre-release) is ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split(RegExp(r'[+-]')).first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
