import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';

import '../product.dart';

class AppUpdate {
  final String version;
  final String notes;
  final String pageUrl;
  final String? apkUrl;
  final String? sha256;
  final int? size;
  final int? deltaSize;
  final int? fullSize;
  final String? assetName;
  final bool deltaAvailable;

  bool get isDelta => assetName?.endsWith('.delta.zip') ?? false;

  const AppUpdate({
    required this.version,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.sha256,
    this.size,
    this.deltaSize,
    this.fullSize,
    this.assetName,
    this.deltaAvailable = false,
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
      : (receivedBytes / totalBytes!).clamp(0.0, 1.0).toDouble();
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
  static const desktopRepository = 'NotDev83/NotDev-VPN';
  static const _desktopLatest = 'https://api.github.com/repos/$desktopRepository/releases/latest';

  final http.Client client;
  const UpdateChecker(this.client);

  Future<Map<String, dynamic>> _latestRelease(String url) async {
    final http.Response response;
    try {
      response = await client.get(
        Uri.parse(url),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 20));
    } catch (error) {
      throw UpdateException("Can't reach GitHub: $error");
    }
    if (response.statusCode == 404) {
      throw const UpdateException(
        'GitHub returned 404. The repository may be private or have no published release; update status is unknown.',
      );
    }
    if (response.statusCode != 200) {
      throw UpdateException('GitHub answered HTTP ${response.statusCode}');
    }
    try {
      return jsonDecode(response.body) as Map<String, dynamic>;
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
          .where((asset) => '${asset['name']}'.endsWith('-$abi.apk'))
          .map((asset) => '${asset['browser_download_url']}')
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
  Future<AppUpdate?> checkDesktop({required String installed, bool preferDelta = true}) async {
    final json = await _latestRelease(_desktopLatest);
    if (json['draft'] == true || json['prerelease'] == true) return null;

    final latestVersion = parseDesktopVersion('${json['tag_name'] ?? ''}');
    final currentVersion = parseDesktopVersion(installed);
    if (latestVersion == null || currentVersion == null) {
      throw const UpdateException('The installed or published desktop version has an unsupported format.');
    }
    if (compareVersions(latestVersion, currentVersion) <= 0) return null;

    final installerName = desktopInstallerAssetName(latestVersion);
    final deltaName = desktopDeltaInstallerAssetName(latestVersion, currentVersion);
    final assets = (json['assets'] as List? ?? const []).whereType<Map>();
    // Delta is offered only when the release contains a package for this exact installed base.
    // The user explicitly chooses between this package and the full installer.
    final deltaAsset = assets.where((asset) => asset['name'] == deltaName).firstOrNull;
    final fullAsset = assets.where((asset) => asset['name'] == installerName).firstOrNull;
    final useDelta = preferDelta && deltaAsset != null;
    final installerAsset = useDelta ? deltaAsset : fullAsset;
    final selectedAssetName = useDelta ? deltaName : installerName;
    final installerUrl = installerAsset == null
        ? null
        : '${installerAsset['browser_download_url']}';
    if (installerUrl == null || installerUrl.isEmpty || installerUrl == 'null') {
      throw UpdateException(
        'A newer desktop release exists, but its matching installer ($installerName) is not attached yet.',
      );
    }

    final rawDigest = '${installerAsset?['digest'] ?? ''}'.trim();
    var digest = rawDigest.startsWith('sha256:')
        ? rawDigest.substring('sha256:'.length).toLowerCase()
        : rawDigest.toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      digest = await _readManifestDigest(json, selectedAssetName) ?? '';
    }

    return AppUpdate(
      version: latestVersion,
      notes: _shortReleaseNotes('${json['body'] ?? ''}'),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$desktopRepository/releases'}',
      apkUrl: installerUrl,
      sha256: RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ? digest : null,
      size: (installerAsset?['size'] as num?)?.toInt(),
      deltaSize: (deltaAsset?['size'] as num?)?.toInt(),
      fullSize: (fullAsset?['size'] as num?)?.toInt(),
      assetName: selectedAssetName,
      deltaAvailable: deltaAsset != null,
    );
  }

  Future<String?> _readManifestDigest(
    Map<String, dynamic> release,
    String installerName,
  ) async {
    final assets = (release['assets'] as List? ?? const []).whereType<Map>();
    final manifest = assets.where((asset) => asset['name'] == 'SHA256SUMS.txt').firstOrNull;
    final url = manifest == null ? null : '${manifest['browser_download_url']}';
    if (url == null || url.isEmpty || url == 'null') return null;
    try {
      final response = await client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      for (final line in response.body.split(RegExp(r'\r?\n'))) {
        final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line.trim());
        if (match != null && match.group(2)!.trim() == installerName) {
          return match.group(1)!.toLowerCase();
        }
      }
    } catch (_) {
      // The API-provided asset digest remains the preferred source.
    }
    return null;
  }

  /// Accepts official versions and NotDev development labels:
  /// X.Y.Z, X.Y.Z-ND1, X.Y.Z-ND1 F, and legacy X.Y.Z Build N.
  /// The F suffix identifies the Firefox product; ND is the development revision.
  static String? parseDesktopVersion(String value) {
    final match = RegExp(
      r'^v?(\d+\.\d+\.\d+)(?:-ND(\d+))?(?:\s+F)?(?:[- ]build[. ]?\d+)?$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    if (match == null) return null;
    final base = match.group(1)!;
    final revision = match.group(2);
    return revision == null ? base : '$base-ND$revision';
  }

  // Keep the update dialog concise while supporting the Release workflow's HTML wrapper.
  static String _shortReleaseNotes(String body) {
    // Release workflow wraps the changelog in <details>/<summary>; normalize
    // that heading to Markdown so both current and legacy Releases are parsed.
    final normalizedBody = body
        .replaceAll(
          RegExp(r'<summary[^>]*>\s*What.?s changed\s*</summary>', caseSensitive: false),
          "## What's changed",
        )
        .replaceAll(RegExp(r'</?details[^>]*>', caseSensitive: false), '');
    final lines = normalizedBody.split(RegExp(r'\r?\n'));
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
class UpdateDownloadControl {
  bool isPaused = false;
  bool isCancelled = false;
  final Set<StreamSubscription<List<int>>> _subscriptions = {};
  final Set<void Function()> _cancelHandlers = {};
  final void Function()? onCancel;

  UpdateDownloadControl({this.onCancel});

  void pause() {
    if (isPaused || isCancelled) return;
    isPaused = true;
    for (final subscription in _subscriptions) {
      subscription.pause();
    }
  }

  void resume() {
    if (!isPaused || isCancelled) return;
    isPaused = false;
    for (final subscription in _subscriptions) {
      subscription.resume();
    }
  }

  void attach(StreamSubscription<List<int>> subscription) {
    _subscriptions.add(subscription);
    if (isPaused) subscription.pause();
  }

  void detach(StreamSubscription<List<int>> subscription) {
    _subscriptions.remove(subscription);
  }

  void addCancelHandler(void Function() handler) {
    _cancelHandlers.add(handler);
    if (isCancelled) handler();
  }

  void removeCancelHandler(void Function() handler) {
    _cancelHandlers.remove(handler);
  }

  void ensureActive() {
    if (isCancelled) {
      throw const UpdateException('Update download was cancelled.');
    }
  }

  Future<void> cancel() async {
    if (isCancelled) return;
    isCancelled = true;
    for (final handler in _cancelHandlers.toList()) {
      handler();
    }
    _cancelHandlers.clear();
    onCancel?.call();
    await Future.wait(_subscriptions.map((subscription) => subscription.cancel()));
    _subscriptions.clear();
  }
}

class UpdateDownloader {
  final http.Client client;
  final http.Client? _directFallbackClient;
  bool _usingDirectFallback = false;

  UpdateDownloader(this.client) : _directFallbackClient = null;

  UpdateDownloader.withDirectFallback(this.client)
      : _directFallbackClient = http.Client();

  UpdateDownloader.withFallbackClients(this.client, this._directFallbackClient);

  http.Client get _activeClient =>
      _usingDirectFallback ? _directFallbackClient ?? client : client;

  void close() => _directFallbackClient?.close();

  /// Returns the exact release asset already in Downloads when its SHA-256 is valid.
  /// A same-named file from another release or an incomplete/corrupt download is never reused.
  Future<File?> findVerifiedDownload(AppUpdate update) async {
    final expectedDigest = update.sha256;
    if (expectedDigest == null ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedDigest)) {
      return null;
    }
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return null;
    final downloads = Directory('$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}NotDev VPN');
    final target = File(
      '${downloads.path}${Platform.pathSeparator}'
      '${update.assetName ?? desktopInstallerAssetName(update.version)}',
    );
    if (!await target.exists()) return null;
    if (update.size != null && await target.length() != update.size) return null;

    final digest = SHA256Digest()..reset();
    await for (final chunk in target.openRead()) {
      final bytes = Uint8List.fromList(chunk);
      digest.update(bytes, 0, bytes.length);
    }
    final digestBytes = Uint8List(digest.digestSize);
    digest.doFinal(digestBytes, 0);
    final actualDigest = digestBytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return actualDigest == expectedDigest ? target : null;
  }

  Future<File> download(
    AppUpdate update, {
    required void Function(UpdateDownloadProgress progress) onProgress,
    UpdateDownloadControl? control,
  }) async {
    final downloadControl = control ?? UpdateDownloadControl();
    downloadControl.ensureActive();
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

    final downloads = Directory('$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}NotDev VPN');
    await downloads.create(recursive: true);
    final target = File(downloads.path + Platform.pathSeparator +
        (update.assetName ?? desktopInstallerAssetName(update.version)));
    final temporary = File('${target.path}.part');
    final resumeMetadata = File('${temporary.path}.resume.json');

    final uri = Uri.parse(url);
    final stopwatch = Stopwatch()..start();
    var received = 0;
    var lastRateBytes = 0;
    var lastRateAt = Duration.zero;
    var smoothedRate = 0.0;
    final digest = SHA256Digest()..reset();
    final partFiles = <File>[];

    void reportProgress(int bytes, int? total) {
      final elapsed = stopwatch.elapsed;
      // Use a recent sampling window, not the lifetime average (which
      // steadily understates speed as a long download progresses).
      if (bytes < lastRateBytes) {
        lastRateBytes = 0;
        lastRateAt = elapsed;
        smoothedRate = 0;
      }
      final sampleElapsed = elapsed - lastRateAt;
      if (sampleElapsed >= const Duration(milliseconds: 500)) {
        final seconds = sampleElapsed.inMicroseconds / Duration.microsecondsPerSecond;
        final sampleBytes = bytes - lastRateBytes;
        final sampleRate = seconds > 0 ? sampleBytes / seconds : 0.0;
        smoothedRate = smoothedRate == 0
            ? sampleRate
            : smoothedRate * 0.65 + sampleRate * 0.35;
        lastRateBytes = bytes;
        lastRateAt = elapsed;
      }
      onProgress(UpdateDownloadProgress(
        receivedBytes: bytes,
        totalBytes: total,
        bytesPerSecond: smoothedRate,
      ));
    }

    try {
      final total = await _contentLength(uri) ?? update.size;
      final resumeIdentity = jsonEncode({
        'url': uri.toString(),
        'sha256': expectedDigest,
        'total': total,
      });
      var resumeMatches = false;
      if (await resumeMetadata.exists()) {
        try {
          final saved = jsonDecode(await resumeMetadata.readAsString());
          resumeMatches = saved is Map &&
              saved['url'] == uri.toString() &&
              saved['sha256'] == expectedDigest &&
              saved['total'] == total;
        } catch (_) {
          resumeMatches = false;
        }
      }
      if (!resumeMatches) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('${temporary.path}.chunk$index');
          if (await part.exists()) await part.delete();
        }
      }
      await resumeMetadata.writeAsString(resumeIdentity, flush: true);
      var downloadedInParts = false;

      if (total != null && total >= _parallelConnections) {
        try {
          partFiles.addAll(await _downloadRanges(
            uri,
            total,
            temporary.path,
            control: downloadControl,
            onBytes: (count) {
              received += count;
              reportProgress(received, total);
            },
          ));
          downloadedInParts = true;
        } on _RangeNotSupported {
          for (final part in partFiles) {
            if (await part.exists()) await part.delete();
          }
          partFiles.clear();
          received = 0;
          digest.reset();
          reportProgress(0, total);
        }
      }

      final output = await temporary.open(mode: FileMode.write);
      try {
        if (downloadedInParts) {
          for (final part in partFiles) {
            downloadControl.ensureActive();
            await for (final chunk in part.openRead()) {
              downloadControl.ensureActive();
              await output.writeFrom(chunk);
              final bytes = Uint8List.fromList(chunk);
              digest.update(bytes, 0, bytes.length);
            }
          }
        } else {
          final response = await _activeClient.send(http.Request('GET', uri))
              .timeout(const Duration(seconds: 30));
          if (response.statusCode != 200) {
            throw UpdateException('Installer download failed with HTTP ${response.statusCode}.');
          }
          await _writeResponseStream(
            response.stream,
            output,
            downloadControl,
            onChunk: (chunk) {
              final bytes = Uint8List.fromList(chunk);
              digest.update(bytes, 0, bytes.length);
              received += chunk.length;
              reportProgress(received, total);
            },
          );
        }
        await output.flush();
      } finally {
        await output.close();
      }

      downloadControl.ensureActive();
      for (final part in partFiles) {
        if (await part.exists()) await part.delete();
      }
      if (await resumeMetadata.exists()) await resumeMetadata.delete();

      downloadControl.ensureActive();
      final digestBytes = Uint8List(digest.digestSize);
      digest.doFinal(digestBytes, 0);
      final actualDigest = digestBytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      if (actualDigest != expectedDigest) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('${temporary.path}.chunk$index');
          if (await part.exists()) await part.delete();
        }
        if (await resumeMetadata.exists()) await resumeMetadata.delete();
        throw const UpdateException('Installer SHA-256 verification failed. The downloaded file was rejected.');
      }
      downloadControl.ensureActive();
      if (await target.exists()) await target.delete();
      downloadControl.ensureActive();
      await temporary.rename(target.path);
      reportProgress(received, total);
      return target;
    } catch (error) {
      if (downloadControl.isCancelled) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('${temporary.path}.chunk$index');
          try {
            if (await part.exists()) await part.delete();
          } catch (_) {}
        }
        try {
          if (await resumeMetadata.exists()) await resumeMetadata.delete();
        } catch (_) {}
      }
      if (await temporary.exists()) await temporary.delete();
      if (error is UpdateException) rethrow;
      throw UpdateException('Installer download failed: $error');
    }
  }

  Future<void> _writeResponseStream(
    Stream<List<int>> stream,
    RandomAccessFile output,
    UpdateDownloadControl control, {
    required void Function(List<int> chunk) onChunk,
  }) async {
    final completed = Completer<void>();
    var pendingWrites = Future<void>.value();
    late final StreamSubscription<List<int>> subscription;
    void handleCancel() {
      if (!completed.isCompleted) {
        completed.completeError(const UpdateException('Update download was cancelled.'));
      }
    }

    control.addCancelHandler(handleCancel);
    subscription = stream.timeout(const Duration(seconds: 20)).listen(
      (chunk) {
        pendingWrites = pendingWrites.then((_) async {
          control.ensureActive();
          await output.writeFrom(chunk);
          onChunk(chunk);
        });
      },
      onError: (Object error, StackTrace stack) {
        if (!completed.isCompleted) completed.completeError(error, stack);
      },
      onDone: () {
        if (!completed.isCompleted) completed.complete();
      },
      cancelOnError: false,
    );
    control.attach(subscription);
    try {
      await completed.future;
      await pendingWrites;
      control.ensureActive();
    } finally {
      control.removeCancelHandler(handleCancel);
      try {
        await subscription.cancel();
      } finally {
        control.detach(subscription);
        // Stream errors and cancellation can complete before queued disk writes do.
        // Drain the write queue before the caller closes the file.
        try {
          await pendingWrites;
        } catch (_) {}
      }
    }
  }

  /// Uses HEAD to discover the size; actual 206 responses confirm range support.
  Future<int?> _contentLength(Uri uri) async {
    try {
      final response = await _activeClient.head(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      return int.tryParse(response.headers['content-length'] ?? '');
    } catch (_) {
      return null;
    }
  }

  Future<List<File>> _downloadRanges(
    Uri uri,
    int total,
    String temporaryPath, {
    required UpdateDownloadControl control,
    required void Function(int count) onBytes,
  }) async {
    final ranges = List.generate(_parallelConnections, (index) {
      final start = (total * index) ~/ _parallelConnections;
      final end = (total * (index + 1)) ~/ _parallelConnections - 1;
      return (start: start, end: end);
    });
    try {
      await Future.wait(ranges.asMap().entries.map((entry) async {
        final index = entry.key;
        final range = entry.value;
        final part = File('$temporaryPath.chunk$index');
        var existing = await part.exists() ? await part.length() : 0;
        final expectedLength = range.end - range.start + 1;
        if (existing > expectedLength) {
          await part.delete();
          existing = 0;
        }
        onBytes(existing);
        control.ensureActive();
        if (existing < expectedLength) {
          await _downloadRange(uri, range.start, range.end, total, part, control, onBytes);
        }
      }));
      return List.generate(_parallelConnections,
          (index) => File('$temporaryPath.chunk$index'));
    } catch (error) {
      if (error is _RangeNotSupported || control.isCancelled) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('$temporaryPath.chunk$index');
          if (await part.exists()) await part.delete();
        }
      }
      rethrow;
    }
  }

  Future<void> _downloadRange(
    Uri uri,
    int start,
    int end,
    int total,
    File destination,
    UpdateDownloadControl control,
    void Function(int count) onBytes,
  ) async {
    var attempt = 0;
    while (true) {
      control.ensureActive();
      var existing = await destination.exists() ? await destination.length() : 0;
      final expectedLength = end - start + 1;
      if (existing > expectedLength) {
        await destination.delete();
        existing = 0;
      }
      if (existing == expectedLength) return;

      final requestStart = start + existing;
      final request = http.Request('GET', uri)
        ..headers['Range'] = 'bytes=$requestStart-$end'
        ..headers['Accept-Encoding'] = 'identity';
      try {
        final response = await _activeClient.send(request).timeout(const Duration(seconds: 30));
        if (response.statusCode != 206) {
          final subscription = response.stream.listen((_) {});
          await subscription.cancel();
          throw const _RangeNotSupported();
        }
        final contentRange = response.headers['content-range'] ?? '';
        final trimmedRange = contentRange.trim();
        final match = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+)').firstMatch(trimmedRange);
        if (match == null ||
            match.group(0) != trimmedRange ||
            int.parse(match.group(1)!) != requestStart ||
            int.parse(match.group(2)!) != end ||
            int.parse(match.group(3)!) != total) {
          final subscription = response.stream.listen((_) {});
          await subscription.cancel();
          throw const _RangeNotSupported();
        }

        var written = 0;
        final output = await destination.open(mode: FileMode.append);
        try {
          await _writeResponseStream(
            response.stream,
            output,
            control,
            onChunk: (chunk) {
              written += chunk.length;
              onBytes(chunk.length);
            },
          );
          if (written != end - requestStart + 1) {
            throw const SocketException('The server closed a partial update range.');
          }
          await output.flush();
        } finally {
          await output.close();
        }
        return;
      } on _RangeNotSupported {
        rethrow;
      } on UpdateException {
        rethrow;
      } on SocketException {
        if (_directFallbackClient != null && !_usingDirectFallback) {
          _usingDirectFallback = true;
          attempt = 0;
          continue;
        }
        attempt++;
        if (attempt >= 6) rethrow;
        await Future<void>.delayed(Duration(seconds: attempt));
      } on http.ClientException {
        if (_directFallbackClient != null && !_usingDirectFallback) {
          _usingDirectFallback = true;
          attempt = 0;
          continue;
        }
        attempt++;
        if (attempt >= 6) rethrow;
        await Future<void>.delayed(Duration(seconds: attempt));
      } catch (_) {
        attempt++;
        if (attempt >= 6) {
          if (_directFallbackClient != null && !_usingDirectFallback) {
            _usingDirectFallback = true;
            attempt = 0;
            continue;
          }
          rethrow;
        }
        await Future<void>.delayed(Duration(seconds: attempt));
      }
    }
  }
}

class _RangeNotSupported implements Exception {
  const _RangeNotSupported();
}

/// Names a product-specific file-level delta installer for one exact base version.
String desktopDeltaInstallerAssetName(String version, String fromVersion) =>
    desktopInstallerAssetName(version).replaceFirst(
      '.exe',
      '-from-v.$fromVersion.delta.zip',
    );

/// Compares the numeric upstream version first, then the NotDev revision.
/// An official X.Y.Z build is older than X.Y.Z-ND1; ND counters are compared numerically.
/// Legacy "Build N" labels remain equivalent to X.Y.Z.
int compareVersions(String a, String b) {
  final leftVersion = UpdateChecker.parseDesktopVersion(a);
  final rightVersion = UpdateChecker.parseDesktopVersion(b);
  final versionPattern =
      RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-ND(\d+))?$');
  final left = versionPattern.firstMatch(leftVersion ?? '');
  final right = versionPattern.firstMatch(rightVersion ?? '');
  if (left == null || right == null) return 0;

  for (var index = 1; index <= 3; index++) {
    final comparison = int.parse(left.group(index)!)
        .compareTo(int.parse(right.group(index)!));
    if (comparison != 0) return comparison;
  }
  final leftRevision = int.tryParse(left.group(4) ?? '') ?? 0;
  final rightRevision = int.tryParse(right.group(4) ?? '') ?? 0;
  return leftRevision.compareTo(rightRevision);
}
).hasMatch(expectedDigest)) {
      return null;
    }
    final home = Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return null;
    final downloads = Directory(
      '$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}NotDev VPN',
    );
    final target = File(
      '${downloads.path}${Platform.pathSeparator}'
      '${update.assetName ?? desktopInstallerAssetName(update.version)}',
    );
    if (!await target.exists()) return null;
    if (update.size != null && await target.length() != update.size) return null;

    final digest = SHA256Digest()..reset();
    await for (final chunk in target.openRead()) {
      final bytes = Uint8List.fromList(chunk);
      digest.update(bytes, 0, bytes.length);
    }
    final digestBytes = Uint8List(digest.digestSize);
    digest.doFinal(digestBytes, 0);
    final actualDigest = digestBytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return actualDigest == expectedDigest ? target : null;
  }

  static const _parallelConnections = 8;

  Future<File> download(
    AppUpdate update, {
    required void Function(UpdateDownloadProgress progress) onProgress,
    UpdateDownloadControl? control,
  }) async {
    final downloadControl = control ?? UpdateDownloadControl();
    downloadControl.ensureActive();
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

    final downloads = Directory('$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}NotDev VPN');
    await downloads.create(recursive: true);
    final target = File(downloads.path + Platform.pathSeparator +
        (update.assetName ?? desktopInstallerAssetName(update.version)));
    final temporary = File('${target.path}.part');
    final resumeMetadata = File('${temporary.path}.resume.json');

    final uri = Uri.parse(url);
    final stopwatch = Stopwatch()..start();
    var received = 0;
    var lastRateBytes = 0;
    var lastRateAt = Duration.zero;
    var smoothedRate = 0.0;
    final digest = SHA256Digest()..reset();
    final partFiles = <File>[];

    void reportProgress(int bytes, int? total) {
      final elapsed = stopwatch.elapsed;
      // Use a recent sampling window, not the lifetime average (which
      // steadily understates speed as a long download progresses).
      if (bytes < lastRateBytes) {
        lastRateBytes = 0;
        lastRateAt = elapsed;
        smoothedRate = 0;
      }
      final sampleElapsed = elapsed - lastRateAt;
      if (sampleElapsed >= const Duration(milliseconds: 500)) {
        final seconds = sampleElapsed.inMicroseconds / Duration.microsecondsPerSecond;
        final sampleBytes = bytes - lastRateBytes;
        final sampleRate = seconds > 0 ? sampleBytes / seconds : 0.0;
        smoothedRate = smoothedRate == 0
            ? sampleRate
            : smoothedRate * 0.65 + sampleRate * 0.35;
        lastRateBytes = bytes;
        lastRateAt = elapsed;
      }
      onProgress(UpdateDownloadProgress(
        receivedBytes: bytes,
        totalBytes: total,
        bytesPerSecond: smoothedRate,
      ));
    }

    try {
      final total = await _contentLength(uri) ?? update.size;
      final resumeIdentity = jsonEncode({
        'url': uri.toString(),
        'sha256': expectedDigest,
        'total': total,
      });
      var resumeMatches = false;
      if (await resumeMetadata.exists()) {
        try {
          final saved = jsonDecode(await resumeMetadata.readAsString());
          resumeMatches = saved is Map &&
              saved['url'] == uri.toString() &&
              saved['sha256'] == expectedDigest &&
              saved['total'] == total;
        } catch (_) {
          resumeMatches = false;
        }
      }
      if (!resumeMatches) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('${temporary.path}.chunk$index');
          if (await part.exists()) await part.delete();
        }
      }
      await resumeMetadata.writeAsString(resumeIdentity, flush: true);
      var downloadedInParts = false;

      if (total != null && total >= _parallelConnections) {
        try {
          partFiles.addAll(await _downloadRanges(
            uri,
            total,
            temporary.path,
            control: downloadControl,
            onBytes: (count) {
              received += count;
              reportProgress(received, total);
            },
          ));
          downloadedInParts = true;
        } on _RangeNotSupported {
          for (final part in partFiles) {
            if (await part.exists()) await part.delete();
          }
          partFiles.clear();
          received = 0;
          digest.reset();
          reportProgress(0, total);
        }
      }

      final output = await temporary.open(mode: FileMode.write);
      try {
        if (downloadedInParts) {
          for (final part in partFiles) {
            downloadControl.ensureActive();
            await for (final chunk in part.openRead()) {
              downloadControl.ensureActive();
              await output.writeFrom(chunk);
              final bytes = Uint8List.fromList(chunk);
              digest.update(bytes, 0, bytes.length);
            }
          }
        } else {
          final response = await _activeClient.send(http.Request('GET', uri))
              .timeout(const Duration(seconds: 30));
          if (response.statusCode != 200) {
            throw UpdateException('Installer download failed with HTTP ${response.statusCode}.');
          }
          await _writeResponseStream(
            response.stream,
            output,
            downloadControl,
            onChunk: (chunk) {
              final bytes = Uint8List.fromList(chunk);
              digest.update(bytes, 0, bytes.length);
              received += chunk.length;
              reportProgress(received, total);
            },
          );
        }
        await output.flush();
      } finally {
        await output.close();
      }

      downloadControl.ensureActive();
      for (final part in partFiles) {
        if (await part.exists()) await part.delete();
      }
      if (await resumeMetadata.exists()) await resumeMetadata.delete();

      downloadControl.ensureActive();
      final digestBytes = Uint8List(digest.digestSize);
      digest.doFinal(digestBytes, 0);
      final actualDigest = digestBytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      if (actualDigest != expectedDigest) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('${temporary.path}.chunk$index');
          if (await part.exists()) await part.delete();
        }
        if (await resumeMetadata.exists()) await resumeMetadata.delete();
        throw const UpdateException('Installer SHA-256 verification failed. The downloaded file was rejected.');
      }
      downloadControl.ensureActive();
      if (await target.exists()) await target.delete();
      downloadControl.ensureActive();
      await temporary.rename(target.path);
      reportProgress(received, total);
      return target;
    } catch (error) {
      if (downloadControl.isCancelled) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('${temporary.path}.chunk$index');
          try {
            if (await part.exists()) await part.delete();
          } catch (_) {}
        }
        try {
          if (await resumeMetadata.exists()) await resumeMetadata.delete();
        } catch (_) {}
      }
      if (await temporary.exists()) await temporary.delete();
      if (error is UpdateException) rethrow;
      throw UpdateException('Installer download failed: $error');
    }
  }

  Future<void> _writeResponseStream(
    Stream<List<int>> stream,
    RandomAccessFile output,
    UpdateDownloadControl control, {
    required void Function(List<int> chunk) onChunk,
  }) async {
    final completed = Completer<void>();
    var pendingWrites = Future<void>.value();
    late final StreamSubscription<List<int>> subscription;
    void handleCancel() {
      if (!completed.isCompleted) {
        completed.completeError(const UpdateException('Update download was cancelled.'));
      }
    }

    control.addCancelHandler(handleCancel);
    subscription = stream.timeout(const Duration(seconds: 20)).listen(
      (chunk) {
        pendingWrites = pendingWrites.then((_) async {
          control.ensureActive();
          await output.writeFrom(chunk);
          onChunk(chunk);
        });
      },
      onError: (Object error, StackTrace stack) {
        if (!completed.isCompleted) completed.completeError(error, stack);
      },
      onDone: () {
        if (!completed.isCompleted) completed.complete();
      },
      cancelOnError: false,
    );
    control.attach(subscription);
    try {
      await completed.future;
      await pendingWrites;
      control.ensureActive();
    } finally {
      control.removeCancelHandler(handleCancel);
      try {
        await subscription.cancel();
      } finally {
        control.detach(subscription);
        // Stream errors and cancellation can complete before queued disk writes do.
        // Drain the write queue before the caller closes the file.
        try {
          await pendingWrites;
        } catch (_) {}
      }
    }
  }

  /// Uses HEAD to discover the size; actual 206 responses confirm range support.
  Future<int?> _contentLength(Uri uri) async {
    try {
      final response = await _activeClient.head(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      return int.tryParse(response.headers['content-length'] ?? '');
    } catch (_) {
      return null;
    }
  }

  Future<List<File>> _downloadRanges(
    Uri uri,
    int total,
    String temporaryPath, {
    required UpdateDownloadControl control,
    required void Function(int count) onBytes,
  }) async {
    final ranges = List.generate(_parallelConnections, (index) {
      final start = (total * index) ~/ _parallelConnections;
      final end = (total * (index + 1)) ~/ _parallelConnections - 1;
      return (start: start, end: end);
    });
    try {
      await Future.wait(ranges.asMap().entries.map((entry) async {
        final index = entry.key;
        final range = entry.value;
        final part = File('$temporaryPath.chunk$index');
        var existing = await part.exists() ? await part.length() : 0;
        final expectedLength = range.end - range.start + 1;
        if (existing > expectedLength) {
          await part.delete();
          existing = 0;
        }
        onBytes(existing);
        control.ensureActive();
        if (existing < expectedLength) {
          await _downloadRange(uri, range.start, range.end, total, part, control, onBytes);
        }
      }));
      return List.generate(_parallelConnections,
          (index) => File('$temporaryPath.chunk$index'));
    } catch (error) {
      if (error is _RangeNotSupported || control.isCancelled) {
        for (var index = 0; index < _parallelConnections; index++) {
          final part = File('$temporaryPath.chunk$index');
          if (await part.exists()) await part.delete();
        }
      }
      rethrow;
    }
  }

  Future<void> _downloadRange(
    Uri uri,
    int start,
    int end,
    int total,
    File destination,
    UpdateDownloadControl control,
    void Function(int count) onBytes,
  ) async {
    var attempt = 0;
    while (true) {
      control.ensureActive();
      var existing = await destination.exists() ? await destination.length() : 0;
      final expectedLength = end - start + 1;
      if (existing > expectedLength) {
        await destination.delete();
        existing = 0;
      }
      if (existing == expectedLength) return;

      final requestStart = start + existing;
      final request = http.Request('GET', uri)
        ..headers['Range'] = 'bytes=$requestStart-$end'
        ..headers['Accept-Encoding'] = 'identity';
      try {
        final response = await _activeClient.send(request).timeout(const Duration(seconds: 30));
        if (response.statusCode != 206) {
          final subscription = response.stream.listen((_) {});
          await subscription.cancel();
          throw const _RangeNotSupported();
        }
        final contentRange = response.headers['content-range'] ?? '';
        final trimmedRange = contentRange.trim();
        final match = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+)').firstMatch(trimmedRange);
        if (match == null ||
            match.group(0) != trimmedRange ||
            int.parse(match.group(1)!) != requestStart ||
            int.parse(match.group(2)!) != end ||
            int.parse(match.group(3)!) != total) {
          final subscription = response.stream.listen((_) {});
          await subscription.cancel();
          throw const _RangeNotSupported();
        }

        var written = 0;
        final output = await destination.open(mode: FileMode.append);
        try {
          await _writeResponseStream(
            response.stream,
            output,
            control,
            onChunk: (chunk) {
              written += chunk.length;
              onBytes(chunk.length);
            },
          );
          if (written != end - requestStart + 1) {
            throw const SocketException('The server closed a partial update range.');
          }
          await output.flush();
        } finally {
          await output.close();
        }
        return;
      } on _RangeNotSupported {
        rethrow;
      } on UpdateException {
        rethrow;
      } on SocketException {
        if (_directFallbackClient != null && !_usingDirectFallback) {
          _usingDirectFallback = true;
          attempt = 0;
          continue;
        }
        attempt++;
        if (attempt >= 6) rethrow;
        await Future<void>.delayed(Duration(seconds: attempt));
      } on http.ClientException {
        if (_directFallbackClient != null && !_usingDirectFallback) {
          _usingDirectFallback = true;
          attempt = 0;
          continue;
        }
        attempt++;
        if (attempt >= 6) rethrow;
        await Future<void>.delayed(Duration(seconds: attempt));
      } catch (_) {
        attempt++;
        if (attempt >= 6) {
          if (_directFallbackClient != null && !_usingDirectFallback) {
            _usingDirectFallback = true;
            attempt = 0;
            continue;
          }
          rethrow;
        }
        await Future<void>.delayed(Duration(seconds: attempt));
      }
    }
  }
}

class _RangeNotSupported implements Exception {
  const _RangeNotSupported();
}

/// Names a product-specific file-level delta installer for one exact base version.
String desktopDeltaInstallerAssetName(String version, String fromVersion) =>
    desktopInstallerAssetName(version).replaceFirst(
      '.exe',
      '-from-v.$fromVersion.delta.zip',
    );

/// Compares the numeric upstream version first, then the NotDev revision.
/// An official X.Y.Z build is older than X.Y.Z-ND1; ND counters are compared numerically.
/// Legacy "Build N" labels remain equivalent to X.Y.Z.
int compareVersions(String a, String b) {
  final leftVersion = UpdateChecker.parseDesktopVersion(a);
  final rightVersion = UpdateChecker.parseDesktopVersion(b);
  final versionPattern =
      RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:-ND(\d+))?$');
  final left = versionPattern.firstMatch(leftVersion ?? '');
  final right = versionPattern.firstMatch(rightVersion ?? '');
  if (left == null || right == null) return 0;

  for (var index = 1; index <= 3; index++) {
    final comparison = int.parse(left.group(index)!)
        .compareTo(int.parse(right.group(index)!));
    if (comparison != 0) return comparison;
  }
  final leftRevision = int.tryParse(left.group(4) ?? '') ?? 0;
  final rightRevision = int.tryParse(right.group(4) ?? '') ?? 0;
  return leftRevision.compareTo(rightRevision);
}
