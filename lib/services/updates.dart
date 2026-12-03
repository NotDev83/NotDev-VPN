import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';

import '../product.dart';

/// A newer release on GitHub (see [UpdateChecker]).
class AppUpdate {
  final String version;
  final String notes;
  final String pageUrl;
  final String? apkUrl;
  final String? sha256;

  const AppUpdate({
    required this.version,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.sha256,
  });
}

class UpdateDownloadProgress {
  final int receivedBytes;
  final int? totalBytes;
  final double bytesPerSecond;

  const UpdateDownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
    required this.bytesPerSecond,
  });

  double? get fraction => totalBytes == null || totalBytes! <= 0
      ? null
      : (receivedBytes / totalBytes!).clamp(0.0, 1.0);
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
  static const _desktopLatest = 'https://api.github.com/repos/$desktopRepository/releases/latest';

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

  /// Windows products share one vX.Y.Z release and select their own installer asset.
  /// Product suffixes and CI build numbers are display metadata, not version components.
  Future<AppUpdate?> checkDesktop({required String installed}) async {
    final json = await _latestRelease(_desktopLatest);
    if (json['draft'] == true || json['prerelease'] == true) return null;

    final tag = '${json['tag_name'] ?? ''}';
    final latestVersion = parseDesktopVersion(tag);
    final currentVersion = parseDesktopVersion(installed);
    if (latestVersion == null || currentVersion == null) {
      throw const UpdateException('The installed or published desktop version has an unsupported format.');
    }
    if (compareVersions(latestVersion, currentVersion) <= 0) return null;

    final installerName = desktopInstallerAssetName(latestVersion);
    final assets = (json['assets'] as List? ?? const []).whereType<Map>();
    final installerAsset = assets.where((a) => a['name'] == installerName).firstOrNull;
    final installer = installerAsset == null
        ? null
        : '${installerAsset['browser_download_url']}';
    if (installer == null || installer.isEmpty || installer == 'null') {
      throw UpdateException(
        'A newer desktop release exists, but its matching installer ($installerName) is not attached yet.',
      );
    }
    final rawDigest = '${installerAsset?['digest'] ?? ''}'.trim();
    var digest = rawDigest.startsWith('sha256:')
        ? rawDigest.substring('sha256:'.length).toLowerCase()
        : rawDigest.toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}
      version: latestVersion,
      notes: _shortReleaseNotes('${json['body'] ?? ''}'),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$desktopRepository/releases'}',
      apkUrl: installer,
      sha256: RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ? digest : null,
    );
  }

  Future<String?> _readManifestDigest(Map<String, dynamic> release, String installerName) async {
    final assets = (release['assets'] as List? ?? const []).whereType<Map>();
    final manifest = assets.where((asset) => asset['name'] == 'SHA256SUMS.txt').firstOrNull;
    final url = manifest == null ? null : '${manifest['browser_download_url']}';
    if (url == null || url.isEmpty || url == 'null') return null;
    try {
      final response = await client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      for (final line in response.body.split(RegExp(r'\\r?\\n'))) {
        final match = RegExp(r'^([0-9a-fA-F]{64})\\s+\\*?(.+)
  /// X.Y.Z, X.Y.Z F, or X.Y.Z Build N.
  static String? parseDesktopVersion(String value) {
    final match = RegExp(
      r'^v?(\d+\.\d+\.\d+)(?:\s+F)?(?:[- ]build[. ]?\d+)?$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match?.group(1);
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

/// Downloads the matching installer to the current Windows user's Downloads folder.
/// A verified SHA-256 digest is mandatory before the file is made available for installation.
class UpdateDownloader {
  final http.Client client;
  const UpdateDownloader(this.client);

  Future<File> download(
    AppUpdate update, {
    required void Function(UpdateDownloadProgress progress) onProgress,
  }) async {
    final url = update.apkUrl;
    final expectedDigest = update.sha256;
    if (url == null || url.isEmpty) {
      throw const UpdateException('The installer download URL is missing.');
    }
    if (expectedDigest == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedDigest)) {
      throw const UpdateException('GitHub did not provide a valid SHA-256 digest for this installer.');
    }
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) {
      throw const UpdateException('Could not resolve the current Windows user profile.');
    }
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    await downloads.create(recursive: true);
    final target = File('${downloads.path}${Platform.pathSeparator}${desktopInstallerAssetName(update.version)}');
    final temporary = File('${target.path}.part');
    if (await temporary.exists()) await temporary.delete();

    final request = http.Request('GET', Uri.parse(url));
    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw UpdateException('Could not start the installer download: $e');
    }
    if (response.statusCode != 200) {
      throw UpdateException('Installer download failed with HTTP ${response.statusCode}.');
    }

    final total = response.contentLength;
    final stopwatch = Stopwatch()..start();
    var received = 0;
    final digest = SHA256Digest();
    digest.reset();
    RandomAccessFile? output;
    try {
      output = await temporary.open(mode: FileMode.write);
      await for (final chunk in response.stream.timeout(const Duration(seconds: 60))) {
        await output.writeFrom(chunk);
        digest.update(chunk, 0, chunk.length);
        received += chunk.length;
        onProgress(UpdateDownloadProgress(
          receivedBytes: received,
          totalBytes: total,
          bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
        ));
      }
      await output.flush();
      await output.close();
      output = null;

      final digestBytes = Uint8List(digest.digestSize);
      digest.doFinal(digestBytes, 0);
      final actualDigest = digestBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (actualDigest != expectedDigest) {
        throw const UpdateException('Installer SHA-256 verification failed. The downloaded file was rejected.');
      }
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      onProgress(UpdateDownloadProgress(
        receivedBytes: received,
        totalBytes: total,
        bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
      ));
      return target;
    } catch (e) {
      try { await output?.close(); } catch (_) {}
      if (await temporary.exists()) await temporary.delete();
      if (e is UpdateException) rethrow;
      throw UpdateException('Installer download failed: $e');
    }
  }
}

/// Compares X.Y.Z numerically; display suffixes and build numbers are ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    final match = RegExp(r'\d+\.\d+\.\d+').firstMatch(v);
    if (match == null) return [0, 0, 0];
    return match.group(0)!.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  }
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
).hasMatch(digest)) {
      digest = await _readManifestDigest(json, installerName) ?? '';
    }
    return AppUpdate(
      version: latestVersion,
      notes: _shortReleaseNotes('${json['body'] ?? ''}'),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$desktopRepository/releases'}',
      apkUrl: installer,
      sha256: RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ? digest : null,
    );
  }

  /// Accepts the shared release tag vX.Y.Z and installed labels such as
  /// X.Y.Z, X.Y.Z F, or X.Y.Z Build N.
  static String? parseDesktopVersion(String value) {
    final match = RegExp(
      r'^v?(\d+\.\d+\.\d+)(?:\s+F)?(?:[- ]build[. ]?\d+)?$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match?.group(1);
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

/// Downloads the matching installer to the current Windows user's Downloads folder.
/// A verified SHA-256 digest is mandatory before the file is made available for installation.
class UpdateDownloader {
  final http.Client client;
  const UpdateDownloader(this.client);

  Future<File> download(
    AppUpdate update, {
    required void Function(UpdateDownloadProgress progress) onProgress,
  }) async {
    final url = update.apkUrl;
    final expectedDigest = update.sha256;
    if (url == null || url.isEmpty) {
      throw const UpdateException('The installer download URL is missing.');
    }
    if (expectedDigest == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedDigest)) {
      throw const UpdateException('GitHub did not provide a valid SHA-256 digest for this installer.');
    }
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) {
      throw const UpdateException('Could not resolve the current Windows user profile.');
    }
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    await downloads.create(recursive: true);
    final target = File('${downloads.path}${Platform.pathSeparator}${desktopInstallerAssetName(update.version)}');
    final temporary = File('${target.path}.part');
    if (await temporary.exists()) await temporary.delete();

    final request = http.Request('GET', Uri.parse(url));
    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw UpdateException('Could not start the installer download: $e');
    }
    if (response.statusCode != 200) {
      throw UpdateException('Installer download failed with HTTP ${response.statusCode}.');
    }

    final total = response.contentLength;
    final stopwatch = Stopwatch()..start();
    var received = 0;
    final digest = SHA256Digest();
    digest.reset();
    RandomAccessFile? output;
    try {
      output = await temporary.open(mode: FileMode.write);
      await for (final chunk in response.stream.timeout(const Duration(seconds: 60))) {
        await output.writeFrom(chunk);
        digest.update(chunk, 0, chunk.length);
        received += chunk.length;
        onProgress(UpdateDownloadProgress(
          receivedBytes: received,
          totalBytes: total,
          bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
        ));
      }
      await output.flush();
      await output.close();
      output = null;

      final digestBytes = Uint8List(digest.digestSize);
      digest.doFinal(digestBytes, 0);
      final actualDigest = digestBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (actualDigest != expectedDigest) {
        throw const UpdateException('Installer SHA-256 verification failed. The downloaded file was rejected.');
      }
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      onProgress(UpdateDownloadProgress(
        receivedBytes: received,
        totalBytes: total,
        bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
      ));
      return target;
    } catch (e) {
      try { await output?.close(); } catch (_) {}
      if (await temporary.exists()) await temporary.delete();
      if (e is UpdateException) rethrow;
      throw UpdateException('Installer download failed: $e');
    }
  }
}

/// Compares X.Y.Z numerically; display suffixes and build numbers are ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    final match = RegExp(r'\d+\.\d+\.\d+').firstMatch(v);
    if (match == null) return [0, 0, 0];
    return match.group(0)!.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  }
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
).firstMatch(line.trim());
        if (match != null && match.group(2)!.trim() == installerName) {
          return match.group(1)!.toLowerCase();
        }
      }
    } catch (_) {
      // The API-provided asset digest remains the preferred source.
    }
    return null;
  }

  /// Accepts the shared release tag vX.Y.Z and installed labels such as
  /// X.Y.Z, X.Y.Z F, or X.Y.Z Build N.
  static String? parseDesktopVersion(String value) {
    final match = RegExp(
      r'^v?(\d+\.\d+\.\d+)(?:\s+F)?(?:[- ]build[. ]?\d+)?$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match?.group(1);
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

/// Downloads the matching installer to the current Windows user's Downloads folder.
/// A verified SHA-256 digest is mandatory before the file is made available for installation.
class UpdateDownloader {
  final http.Client client;
  const UpdateDownloader(this.client);

  Future<File> download(
    AppUpdate update, {
    required void Function(UpdateDownloadProgress progress) onProgress,
  }) async {
    final url = update.apkUrl;
    final expectedDigest = update.sha256;
    if (url == null || url.isEmpty) {
      throw const UpdateException('The installer download URL is missing.');
    }
    if (expectedDigest == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedDigest)) {
      throw const UpdateException('GitHub did not provide a valid SHA-256 digest for this installer.');
    }
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) {
      throw const UpdateException('Could not resolve the current Windows user profile.');
    }
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    await downloads.create(recursive: true);
    final target = File('${downloads.path}${Platform.pathSeparator}${desktopInstallerAssetName(update.version)}');
    final temporary = File('${target.path}.part');
    if (await temporary.exists()) await temporary.delete();

    final request = http.Request('GET', Uri.parse(url));
    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw UpdateException('Could not start the installer download: $e');
    }
    if (response.statusCode != 200) {
      throw UpdateException('Installer download failed with HTTP ${response.statusCode}.');
    }

    final total = response.contentLength;
    final stopwatch = Stopwatch()..start();
    var received = 0;
    final digest = SHA256Digest();
    digest.reset();
    RandomAccessFile? output;
    try {
      output = await temporary.open(mode: FileMode.write);
      await for (final chunk in response.stream.timeout(const Duration(seconds: 60))) {
        await output.writeFrom(chunk);
        digest.update(chunk, 0, chunk.length);
        received += chunk.length;
        onProgress(UpdateDownloadProgress(
          receivedBytes: received,
          totalBytes: total,
          bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
        ));
      }
      await output.flush();
      await output.close();
      output = null;

      final digestBytes = Uint8List(digest.digestSize);
      digest.doFinal(digestBytes, 0);
      final actualDigest = digestBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (actualDigest != expectedDigest) {
        throw const UpdateException('Installer SHA-256 verification failed. The downloaded file was rejected.');
      }
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      onProgress(UpdateDownloadProgress(
        receivedBytes: received,
        totalBytes: total,
        bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
      ));
      return target;
    } catch (e) {
      try { await output?.close(); } catch (_) {}
      if (await temporary.exists()) await temporary.delete();
      if (e is UpdateException) rethrow;
      throw UpdateException('Installer download failed: $e');
    }
  }
}

/// Compares X.Y.Z numerically; display suffixes and build numbers are ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    final match = RegExp(r'\d+\.\d+\.\d+').firstMatch(v);
    if (match == null) return [0, 0, 0];
    return match.group(0)!.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  }
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
).hasMatch(digest)) {
      digest = await _readManifestDigest(json, installerName) ?? '';
    }
    return AppUpdate(
      version: latestVersion,
      notes: _shortReleaseNotes('${json['body'] ?? ''}'),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$desktopRepository/releases'}',
      apkUrl: installer,
      sha256: RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ? digest : null,
    );
  }

  /// Accepts the shared release tag vX.Y.Z and installed labels such as
  /// X.Y.Z, X.Y.Z F, or X.Y.Z Build N.
  static String? parseDesktopVersion(String value) {
    final match = RegExp(
      r'^v?(\d+\.\d+\.\d+)(?:\s+F)?(?:[- ]build[. ]?\d+)?$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match?.group(1);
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

/// Downloads the matching installer to the current Windows user's Downloads folder.
/// A verified SHA-256 digest is mandatory before the file is made available for installation.
class UpdateDownloader {
  final http.Client client;
  const UpdateDownloader(this.client);

  Future<File> download(
    AppUpdate update, {
    required void Function(UpdateDownloadProgress progress) onProgress,
  }) async {
    final url = update.apkUrl;
    final expectedDigest = update.sha256;
    if (url == null || url.isEmpty) {
      throw const UpdateException('The installer download URL is missing.');
    }
    if (expectedDigest == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedDigest)) {
      throw const UpdateException('GitHub did not provide a valid SHA-256 digest for this installer.');
    }
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) {
      throw const UpdateException('Could not resolve the current Windows user profile.');
    }
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    await downloads.create(recursive: true);
    final target = File('${downloads.path}${Platform.pathSeparator}${desktopInstallerAssetName(update.version)}');
    final temporary = File('${target.path}.part');
    if (await temporary.exists()) await temporary.delete();

    final request = http.Request('GET', Uri.parse(url));
    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw UpdateException('Could not start the installer download: $e');
    }
    if (response.statusCode != 200) {
      throw UpdateException('Installer download failed with HTTP ${response.statusCode}.');
    }

    final total = response.contentLength;
    final stopwatch = Stopwatch()..start();
    var received = 0;
    final digest = SHA256Digest();
    digest.reset();
    RandomAccessFile? output;
    try {
      output = await temporary.open(mode: FileMode.write);
      await for (final chunk in response.stream.timeout(const Duration(seconds: 60))) {
        await output.writeFrom(chunk);
        digest.update(chunk, 0, chunk.length);
        received += chunk.length;
        onProgress(UpdateDownloadProgress(
          receivedBytes: received,
          totalBytes: total,
          bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
        ));
      }
      await output.flush();
      await output.close();
      output = null;

      final digestBytes = Uint8List(digest.digestSize);
      digest.doFinal(digestBytes, 0);
      final actualDigest = digestBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (actualDigest != expectedDigest) {
        throw const UpdateException('Installer SHA-256 verification failed. The downloaded file was rejected.');
      }
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      onProgress(UpdateDownloadProgress(
        receivedBytes: received,
        totalBytes: total,
        bytesPerSecond: received / (stopwatch.elapsedMilliseconds.clamp(1, 1 << 30) / 1000),
      ));
      return target;
    } catch (e) {
      try { await output?.close(); } catch (_) {}
      if (await temporary.exists()) await temporary.delete();
      if (e is UpdateException) rethrow;
      throw UpdateException('Installer download failed: $e');
    }
  }
}

/// Compares X.Y.Z numerically; display suffixes and build numbers are ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    final match = RegExp(r'\d+\.\d+\.\d+').firstMatch(v);
    if (match == null) return [0, 0, 0];
    return match.group(0)!.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  }
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
