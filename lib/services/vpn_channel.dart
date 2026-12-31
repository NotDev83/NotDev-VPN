import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:convert';
import 'dart:io';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pointycastle/export.dart';

import 'windows_browser_dialer.dart';
import '../product.dart';

import 'mitm_ca.dart';

enum VpnStatus { disconnected, connecting, connected, disconnecting }

class VpnStateEvent {
  final VpnStatus status;
  final String? error;
  final DateTime? connectedAt;

  /// What the Psiphon / Tor exit is doing ("Tor 45% · Loading relay descriptors",
  /// "Psiphon reconnecting…"); null otherwise.
  final String? detail;
  const VpnStateEvent(this.status, this.error, this.connectedAt, this.detail);
}

class AetherScanResult {
  final String endpoint;
  final double pingMs;
  final String? innerEndpoint;
  final String? masqueSni;

  const AetherScanResult({
    required this.endpoint,
    required this.pingMs,
    this.innerEndpoint,
    this.masqueSni,
  });

  factory AetherScanResult.fromJson(Map<String, dynamic> json) =>
      AetherScanResult(
        endpoint: json['endpoint'] as String,
        pingMs: (json['pingMs'] as num).toDouble(),
        innerEndpoint: json['innerEndpoint'] as String?,
        masqueSni: json['masqueSni'] as String?,
      );
}

class InstalledApp {
  final String packageName;
  final String label;
  final bool isSystem;
  final Uint8List? icon;
  const InstalledApp(this.packageName, this.label, this.isSystem, this.icon);
}

/// Bridge to the native VPN host and connection-state event channel.
class VpnChannel {
  static const _methods = MethodChannel('notdev/core');
  static const _events = EventChannel('notdev/state');
  static Future<bool>? _supportsAppendHttpProxy;

  // Windows runs NotDev's Go/Xray host as a child process. NOTDEV: marks protocol replies,
  // leaving ordinary Xray log lines separate from the command channel.
  static Process? _windowsProcess;
  // Linux TUN: the core runs elevated (pkexec) only for the TUN session,
  // unless the installed core already carries CAP_NET_ADMIN (setcap).
  static bool _coreElevated = false;
  static bool _linuxTunSession = false;
  static bool _windowsShuttingDown = false;
  static Completer<Map<String, dynamic>>? _windowsPending;
  static Future<void> _windowsCommandTail = Future<void>.value();
  static final _windowsStates = StreamController<VpnStateEvent>.broadcast();
  static DateTime? _windowsConnectedAt;
  static VpnStatus _windowsStatus = VpnStatus.disconnected;
  static final List<String> _windowsLogLines = [];
  static final StreamController<AetherScanResult> _windowsAetherScanResults =
      StreamController<AetherScanResult>.broadcast(sync: true);
  static String? _windowsAetherLogPath;
  static String? _windowsAetherScanLogPath;
  static const int _windowsMaxLogLines = 2000;

  static void configureAetherLogPath(String directory) {
    if (!kIsWeb && isDesktopCore) {
      _windowsAetherLogPath = '$directory${Platform.pathSeparator}aether.log';
      _windowsAetherScanLogPath =
          '$directory${Platform.pathSeparator}aether-scan.log';
    }
  }

  /// Where desktop cores write data/logs. Windows: beside the executable
  /// (portable/per-user install, as before). Linux: the install location is
  /// read-only, so ~/.cache/NotDev VPN; macOS: ~/Library/Caches/NotDev VPN
  /// (both match the Go host's os.UserCacheDir).
  static String _desktopDataDir() {
    if (Platform.isWindows) {
      return File(Platform.resolvedExecutable).parent.path;
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      return '$home${Platform.pathSeparator}Library${Platform.pathSeparator}'
          'Caches${Platform.pathSeparator}NotDev VPN';
    }
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    final cache = Platform.environment['XDG_CACHE_HOME'];
    final base = (cache != null && cache.isNotEmpty)
        ? cache
        : '$home${Platform.pathSeparator}.cache';
    return '$base${Platform.pathSeparator}NotDev VPN';
  }

  /// App-side diagnostics are added to the desktop core log stream.
  static void appendLog(String line) {
    if (!kIsWeb && isDesktopCore) {
      _appendWindowsLog(line);
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _methods.invokeMethod('appendLog', {'message': line}).catchError((_) {});
    }
  }

  static void _appendWindowsLog(String line) {
    if (line.isEmpty) return;
    _windowsLogLines.add(line);
    if (_windowsLogLines.length > _windowsMaxLogLines) {
      _windowsLogLines.removeRange(
        0,
        _windowsLogLines.length - _windowsMaxLogLines,
      );
    }
  }

  static void _emitWindowsState(
    VpnStatus status, [
    String? error,
    String? detail,
  ]) {
    _windowsStatus = status;
    _windowsStates.add(
      VpnStateEvent(
        status,
        error,
        status == VpnStatus.connected
            ? (_windowsConnectedAt ??= DateTime.now())
            : null,
        detail,
      ),
    );
    if (status == VpnStatus.connecting || status == VpnStatus.disconnected) {
      _windowsConnectedAt = null;
    }
  }

  static Future<void> _ensureWindowsProcess() async {
    if (_windowsProcess != null) return;
    final executable = File(Platform.resolvedExecutable).parent.uri
        .resolve(Platform.isWindows ? 'NotDev-Core.exe' : 'NotDev-Core')
        .toFilePath();
    if (!await File(executable).exists()) {
      throw StateError('NotDev core executable was not found: $executable');
    }
    final Process process;
    try {
      process = _coreElevated && Platform.isLinux
          ? await Process.start('pkexec', [executable])
          : await Process.start(executable, const []);
    } on ProcessException catch (error) {
      throw StateError(
        _coreElevated
            ? 'Linux TUN needs administrator permission, but pkexec could '
                  'not be started: ${error.message}'
            : 'NotDev core could not be started: ${error.message}',
      );
    }
    _windowsProcess = process;
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          // Ignore output from a replaced core process: it must not complete
          // the new process's pending command or emit state for it.
          if (!identical(_windowsProcess, process)) return;
          if (!line.startsWith('NOTDEV:')) {
            _appendWindowsLog(line);
            return;
          }
          try {
            final value = jsonDecode(line.substring('NOTDEV:'.length));
            if (value is Map && value['event'] == 'aetherScanResult') {
              final results = value['aetherResults'] as List? ?? const [];
              for (final item in results.whereType<Map>()) {
                _windowsAetherScanResults.add(
                  AetherScanResult.fromJson(Map<String, dynamic>.from(item)),
                );
              }
              return;
            }
            if (value is Map && value['event'] == 'state') {
              _emitWindowsState(
                _windowsStatus,
                null,
                value['detail'] as String?,
              );
              return;
            }
            final pending = _windowsPending;
            if (value is Map && pending != null && !pending.isCompleted) {
              pending.complete(Map<String, dynamic>.from(value));
            }
          } catch (error) {
            _appendWindowsLog('NotDev protocol decode error: $error');
          }
        });
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          _appendWindowsLog('[stderr] $line');
        });
    unawaited(
      process.exitCode.then((code) {
        if (!identical(_windowsProcess, process)) return;
        _windowsProcess = null;
        final wasElevated = _coreElevated;
        _coreElevated = false;
        final pending = _windowsPending;
        if (pending != null && !pending.isCompleted) {
          pending.completeError(
            StateError(
              wasElevated && (code == 126 || code == 127)
                  ? 'Linux TUN needs administrator permission; the password '
                        'prompt was cancelled or denied.'
                  : 'NotDev core exited (code $code).',
            ),
          );
        }
        _windowsPending = null;
        _emitWindowsState(
          VpnStatus.disconnected,
          'NotDev core exited (code $code).',
        );
      }),
    );
  }

  static String get _coreExecutable =>
      File(Platform.resolvedExecutable).parent.uri
          .resolve(Platform.isWindows ? 'NotDev-Core.exe' : 'NotDev-Core')
          .toFilePath();

  /// True when the Linux core can create the TUN device without a password:
  /// running as root, or the DEB/RPM install set CAP_NET_ADMIN on it.
  static Future<bool> _linuxCoreHasTunCapability() async {
    try {
      final id = await Process.run('id', ['-u']);
      if ('${id.stdout}'.trim() == '0') return true;
      final getcap = await Process.run('getcap', [_coreExecutable]);
      return '${getcap.stdout}'.contains('cap_net_admin');
    } catch (_) {
      return false;
    }
  }

  /// Restarts the desktop core elevated (pkexec) or back to normal, so a
  /// Linux TUN session gets root while System Proxy keeps using the
  /// user's own gsettings/keyring session.
  static Future<void> _restartCore({required bool elevated}) async {
    final process = _windowsProcess;
    if (process == null) {
      _coreElevated = elevated;
      return;
    }
    if (_coreElevated == elevated) return;
    try {
      process.stdin.writeln(jsonEncode({'command': 'shutdown'}));
      await process.stdin.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await process.exitCode.timeout(const Duration(seconds: 4));
    } catch (_) {
      process.kill(ProcessSignal.sigkill);
      try {
        await process.exitCode.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    if (identical(_windowsProcess, process)) _windowsProcess = null;
    _coreElevated = elevated;
  }

  static Future<Map<String, dynamic>> _sendWindowsCommand(
    Map<String, dynamic> request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (_windowsShuttingDown) throw StateError('NotDev is shutting down.');
    // Serialize all requests on the single-line Go protocol. Polling must queue
    // behind long startup commands rather than fail as a competing command.
    final previous = _windowsCommandTail;
    final release = Completer<void>();
    _windowsCommandTail = release.future;
    await previous;
    try {
      if (_windowsShuttingDown) throw StateError('NotDev is shutting down.');
      await _ensureWindowsProcess();
      final process = _windowsProcess!;
      final completer = Completer<Map<String, dynamic>>();
      _windowsPending = completer;
      try {
        process.stdin.writeln(jsonEncode(request));
        await process.stdin.flush();
        try {
          return await completer.future.timeout(timeout);
        } on TimeoutException {
          // Do not let a late response be consumed as the next command's response.
          if (Platform.isWindows) {
            await Process.run('taskkill.exe', [
              '/T',
              '/F',
              '/PID',
              process.pid.toString(),
            ]);
          }
          process.kill(
            Platform.isWindows ? ProcessSignal.sigterm : ProcessSignal.sigkill,
          );
          try {
            await process.exitCode.timeout(const Duration(seconds: 3));
          } catch (_) {}
          if (identical(_windowsProcess, process)) _windowsProcess = null;
          throw StateError(
            'NotDev core command timed out; the core process was terminated.',
          );
        }
      } finally {
        if (identical(_windowsPending, completer)) _windowsPending = null;
      }
    } finally {
      release.complete();
    }
  }

  /// Reads the SSH host key before first use; no user authentication is attempted.
  static Future<String> fetchSshHostKey(Map<String, dynamic> config) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final fingerprint = await _methods.invokeMethod<String>('sshHostKey', {
        'sshConfig': jsonEncode(config),
      });
      if (fingerprint == null ||
          !RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(fingerprint)) {
        throw StateError(
          'The SSH server returned an invalid host key fingerprint.',
        );
      }
      return fingerprint;
    }
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      throw UnsupportedError(
        'SSH host key discovery is available on desktop only.',
      );
    }
    final result = await _sendWindowsCommand({
      'command': 'sshHostKey',
      'sshConfig': jsonEncode(config),
    }, timeout: const Duration(seconds: 20));
    if (result['ok'] != true) {
      throw StateError(
        result['error'] as String? ?? 'Could not read the SSH server host key.',
      );
    }
    final fingerprint = result['fingerprint'] as String?;
    if (fingerprint == null ||
        !RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(fingerprint)) {
      throw StateError(
        'The SSH server returned an invalid host key fingerprint.',
      );
    }
    return fingerprint;
  }

  /// Tests one Tor bridge in a temporary isolated Tor instance on Windows.
  static Future<void> testTorBridge(String bridge) async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      throw UnsupportedError(
        'Tor bridge testing is available on desktop only.',
      );
    }
    final result = await _sendWindowsCommand({
      'command': 'testTorBridge',
      'torBridgeLine': bridge,
    }, timeout: const Duration(minutes: 4));
    if (result['ok'] != true) {
      throw StateError(result['error'] as String? ?? 'Tor bridge test failed.');
    }
  }

  static Future<bool> aetherIdentityExists(String name) async {
    if (!Platform.isAndroid) return false;
    return await _methods.invokeMethod<bool>('aetherIdentity', {
          'name': name,
          'renew': false,
        }) ??
        false;
  }

  static Future<void> provisionAetherIdentities(
    String configDir, {
    String? upstream,
  }) async {
    if (Platform.isAndroid) {
      await _methods.invokeMethod('aetherIdentity', {
        'name': 'masque',
        'provision': true,
      });
      await _methods.invokeMethod('aetherIdentity', {
        'name': 'wg',
        'provision': true,
      });
      return;
    }
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return;
    final result = await _sendWindowsCommand({
      'command': 'provisionAether',
      'aetherConfigDir': configDir,
      'aetherUpstream': upstream,
    }, timeout: const Duration(minutes: 5));
    if (result['ok'] != true) {
      throw StateError(
        result['error'] as String? ?? 'Aether first-run provisioning failed.',
      );
    }
  }

  static Future<void> renewAetherMasqueIdentity(
    String configDir, {
    String? upstream,
  }) async {
    if (Platform.isAndroid) {
      await _methods.invokeMethod('aetherIdentity', {
        'name': 'masque',
        'renew': true,
      });
      return;
    }
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      throw UnsupportedError(
        'Aether MASQUE identity renewal is available on desktop only.',
      );
    }
    final result = await _sendWindowsCommand({
      'command': 'renewAetherMasque',
      'aetherConfigDir': configDir,
      'aetherUpstream': upstream,
    }, timeout: const Duration(minutes: 5));
    if (result['ok'] != true) {
      throw StateError(
        result['error'] as String? ?? 'Aether MASQUE identity renewal failed.',
      );
    }
  }

  /// Sends cancellation out-of-band while the scan command is still awaiting its response.
  static Future<void> _sendAetherScanControl(String command) async {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return;
    final process = _windowsProcess;
    if (process == null) {
      throw StateError('NotDev core process is not running.');
    }
    process.stdin.writeln(jsonEncode({'command': command}));
    await process.stdin.flush();
  }

  static Future<void> pauseAetherEndpointScan() async {
    if (Platform.isAndroid) {
      await _methods.invokeMethod('aetherScanPause');
      return;
    }
    await _sendAetherScanControl('pauseAetherScan');
  }

  static Future<void> resumeAetherEndpointScan() async {
    if (Platform.isAndroid) {
      await _methods.invokeMethod('aetherScanResume');
      return;
    }
    await _sendAetherScanControl('resumeAetherScan');
  }

  static Future<void> cancelAetherEndpointScan() async {
    if (Platform.isAndroid) {
      await _methods.invokeMethod('aetherScanCancel');
      return;
    }
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return;
    final process = _windowsProcess;
    if (process == null) return;
    process.stdin.writeln(jsonEncode({'command': 'cancelAetherScan'}));
    await process.stdin.flush();
  }

  static Future<void> renewAetherWgIdentity(
    String configDir, {
    String? upstream,
  }) async {
    if (Platform.isAndroid) {
      await _methods.invokeMethod('aetherIdentity', {
        'name': 'wg',
        'renew': true,
      });
      return;
    }
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      throw UnsupportedError(
        'Aether WARP identity renewal is available on desktop only.',
      );
    }
    final result = await _sendWindowsCommand({
      'command': 'renewAetherWg',
      'aetherConfigDir': configDir,
      'aetherUpstream': upstream,
    }, timeout: const Duration(minutes: 5));
    if (result['ok'] != true) {
      throw StateError(
        result['error'] as String? ?? 'Aether WARP identity renewal failed.',
      );
    }
  }

  static Stream<AetherScanResult> get aetherScanResults =>
      _windowsAetherScanResults.stream;

  static Future<List<AetherScanResult>> scanAetherEndpoints({
    required String protocol,
    required String configDir,
    required Map<String, String> environment,
    required int outputCount,
    required String upstreamConfig,
    required int upstreamPort,
    int timeoutSeconds = 480,
    void Function(AetherScanResult result)? onResult,
  }) async {
    if (Platform.isAndroid) {
      // PattNG-style scan: Kotlin spawns libaether.so and streams hits.
      const events = EventChannel('notdev/aether-scanner');
      final subscription = onResult == null
          ? null
          : events.receiveBroadcastStream().listen((event) {
              if (event is Map) {
                onResult(
                  AetherScanResult.fromJson(Map<String, dynamic>.from(event)),
                );
              }
            });
      try {
        final raw = await _methods.invokeListMethod<dynamic>(
          'aetherScanStart',
          {
            'protocol': protocol,
            'environment': environment,
            'outputCount': outputCount,
            'timeoutSeconds': timeoutSeconds,
          },
        );
        return (raw ?? const [])
            .whereType<Map>()
            .map(
              (item) =>
                  AetherScanResult.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList();
      } on PlatformException catch (e) {
        throw StateError(e.message ?? 'Aether endpoint scan failed.');
      } finally {
        await subscription?.cancel();
      }
    }
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      throw UnsupportedError(
        'Aether endpoint scanning is not available on this platform yet.',
      );
    }
    final subscription = onResult == null
        ? null
        : _windowsAetherScanResults.stream.listen(onResult);
    try {
      final result = await _sendWindowsCommand({
        'command': 'scanAether',
        'aetherProtocol': protocol,
        'aetherConfigDir': configDir,
        'aetherEnvironment': environment,
        'aetherOutputCount': outputCount,
        'aetherScanTimeoutSeconds': timeoutSeconds,
        'aetherUpstreamConfig': upstreamConfig,
        'aetherUpstreamPort': upstreamPort,
      }, timeout: const Duration(minutes: 10));
      if (result['ok'] != true) {
        throw StateError(
          result['error'] as String? ?? 'Aether endpoint scan failed.',
        );
      }
      return (result['aetherResults'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                AetherScanResult.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList();
    } finally {
      await subscription?.cancel();
    }
  }

  static Future<bool> isWindowsElevated() async {
    try {
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)',
      ]);
      return result.exitCode == 0 &&
          result.stdout.toString().trim().toLowerCase() == 'true';
    } catch (_) {
      return false;
    }
  }

  /// Exact Aether fields sent through the Windows JSON command bridge.
  /// Shared with unit tests to keep Dart keys aligned with Go's request struct.
  @visibleForTesting
  static Map<String, dynamic> aetherStartFields({
    String? configDir,
    String? protocol,
    Map<String, String>? environment,
  }) => {
    'aetherConfigDir': configDir,
    'aetherProtocol': protocol,
    'aetherEnvironment': environment,
  };

  static Future<void> _startWindows({
    required Map<String, dynamic> config,
    required String appMode,
    required bool verifyConnection,
    required bool browserDialer,
    Map<String, dynamic>? sniSpoof,
    String? exit,
    bool exitDirect = false,
    String exitRegion = '',
    Map<String, dynamic>? psiphonConfig,
    String? torBridge,
    List<String> torCustomBridges = const [],
    String? aetherConfigDir,
    String? aetherProtocol,
    Map<String, String>? aetherEnvironment,
    Map<String, dynamic>? sshConfig,
    bool firefoxVpn = false,
  }) async {
    _emitWindowsState(VpnStatus.connecting);
    try {
      final result = await _sendWindowsCommand(
        {
          'command': 'start',
          'mode': appMode,
          'config': jsonEncode(config),
          'browserDialer': browserDialer,
          'sniSpoof': sniSpoof,
          'exit': exit,
          'exitDirect': exitDirect,
          'exitRegion': exitRegion,
          'psiphonConfig': psiphonConfig == null
              ? null
              : jsonEncode(psiphonConfig),
          'torBridge': torBridge,
          'torCustomBridges': torCustomBridges,
          ...aetherStartFields(
            configDir: aetherConfigDir,
            protocol: aetherProtocol,
            environment: aetherEnvironment,
          ),
          'sshConfig': sshConfig == null ? null : jsonEncode(sshConfig),
          'firefoxVpn': firefoxVpn,
          // Do not report CONNECTED until Xray can complete a request through its outbound.
          'verifyConnection': verifyConnection,
        },
        timeout: firefoxVpn
            ? const Duration(seconds: 65)
            : exit == null && aetherProtocol == null
            ? Duration(seconds: _linuxTunSession ? 180 : 30)
            : const Duration(minutes: 16),
      );
      if (result['ok'] != true) {
        throw StateError(
          result['error'] as String? ?? 'NotDev core failed to start.',
        );
      }
      if (browserDialer) await WindowsBrowserDialer.load();
      _emitWindowsState(VpnStatus.connected);
    } catch (error) {
      // A failed start must release the previous core session before another mode is tried.
      try {
        await _sendWindowsCommand({'command': 'stop'});
      } catch (_) {}
      await WindowsBrowserDialer.stop();
      _emitWindowsState(VpnStatus.disconnected, '$error');
      rethrow;
    }
  }

  /// Calls the bundled Firefox VPN core's local API through the Windows Go host.
  /// The core is always bound to loopback; its local token never enters Dart logs.
  static Future<Map<String, dynamic>> firefoxCommand(
    String action, {
    Map<String, dynamic>? data,
  }) async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final raw = await _methods.invokeMethod<String>('firefox', {
        'action': action,
        'data': data == null ? null : jsonEncode(data),
      });
      if (raw == null || raw.isEmpty) return <String, dynamic>{};
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    }
    if (kIsWeb || !isDesktopCore) {
      throw UnsupportedError(
        'Firefox VPN is available only in the desktop app.',
      );
    }
    final result = await _sendWindowsCommand({
      'command': 'firefox',
      'firefoxAction': action,
      'firefoxData': data == null ? null : jsonEncode(data),
    }, timeout: const Duration(seconds: 90));
    if (result['ok'] != true) {
      throw StateError(
        result['error'] as String? ?? 'Firefox VPN request failed.',
      );
    }
    final raw = result['firefox'] as String?;
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  static Future<void> _cancelWindowsStart(Process process) async {
    // The Go host accepts this out-of-band command while its start command is
    // waiting for Tor/Psiphon. It has no reply; the original start request does.
    try {
      process.stdin.writeln(jsonEncode({'command': 'cancel'}));
      await process.stdin.flush();
    } catch (_) {
      // The child may already have exited.
    }
  }

  static Future<void> _stopWindows() async {
    if (_windowsProcess == null) {
      await WindowsBrowserDialer.stop();
      _emitWindowsState(VpnStatus.disconnected);
      return;
    }
    final wasConnecting = _windowsStatus == VpnStatus.connecting;
    _emitWindowsState(VpnStatus.disconnecting);
    if (wasConnecting) await _cancelWindowsStart(_windowsProcess!);
    try {
      final result = await _sendWindowsCommand({'command': 'stop'})
          .timeout(const Duration(seconds: 12));
      if (result['ok'] != true) {
        throw StateError(
          result['error'] as String? ?? 'NotDev core failed to stop.',
        );
      }
      _emitWindowsState(VpnStatus.disconnected);
    } catch (error) {
      _emitWindowsState(VpnStatus.disconnected, '$error');
      rethrow;
    } finally {
      await WindowsBrowserDialer.stop();
    }
  }

  static Future<bool> get supportsAppendHttpProxy {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return Future.value(false);
    }
    return _supportsAppendHttpProxy ??= _methods
        .invokeMethod<bool>('supportsAppendHttpProxy')
        .then((supported) => supported ?? false);
  }

  static Stream<VpnStateEvent> get states {
    if (!kIsWeb && isDesktopCore) {
      return _windowsStates.stream;
    }
    return _events.receiveBroadcastStream().map((e) {
      final map = Map<String, dynamic>.from(e as Map);
      final at = (map['connectedAt'] as num?)?.toInt() ?? 0;
      return VpnStateEvent(
        VpnStatus.values.byName(map['state'] as String),
        map['error'] as String?,
        at > 0 ? DateTime.fromMillisecondsSinceEpoch(at) : null,
        map['detail'] as String?,
      );
    });
  }

  /// Asks for VPN permission if needed; true when granted.
  /// Asks for notification permission and, when [vpn], the VPN permission.
  static Future<bool> prepare({bool vpn = true}) async {
    if (!kIsWeb && isDesktopCore) return true;
    return await _methods.invokeMethod<bool>('prepare', {'vpn': vpn}) ?? false;
  }

  static Future<void> start({
    required Map<String, dynamic> config,
    required String remark,
    required String perAppMode,
    required List<String> apps,
    required int mtu,
    bool appendHttpProxy = false,
    bool proxyOnly = false,
    String appMode = 'vpn',
    String? exit,
    bool exitDirect = false,
    String exitRegion = '',
    String? torBridge,
    List<String> torCustomBridges = const [],
    String? aetherConfigDir,
    String? aetherProtocol,
    Map<String, String>? aetherEnvironment,
    Map<String, dynamic>? psiphonConfig,
    Map<String, dynamic>? sshConfig,
    bool browserDialer = false,
    Map<String, dynamic>? sniSpoof,
    bool verifyConnection = false,
    bool firefoxVpn = false,
  }) async {
    if (sniSpoof != null && !isWindowsDesktop) {
      throw UnsupportedError('Worker SNI Spoof is available on Windows only.');
    }
    if (browserDialer && !isWindowsDesktop) {
      throw UnsupportedError(
        'Browser Dialer is available on Windows only. Choose another Worker mode.',
      );
    }
    if (isMacOSDesktop && appMode == 'vpn') {
      throw UnsupportedError(
        'TUN (VPN) mode is not available on macOS yet. '
        'Use System Proxy or Proxy mode.',
      );
    }
    if (!kIsWeb && isDesktopCore) {
      if (browserDialer && appMode == 'vpn') {
        throw UnsupportedError(
          'Windows Browser Dialer currently supports Proxy and System Proxy modes. TUN support is planned for the TUN stage.',
        );
      }
      if (perAppMode != 'off') {
        throw UnsupportedError(
          'Per-app routing is not available on desktop yet.',
        );
      }
      if (isWindowsDesktop &&
          sniSpoof != null &&
          appMode != 'vpn' &&
          !await isWindowsElevated()) {
        throw StateError(
          'Worker SNI Spoof requires running NotDev VPN as Administrator.',
        );
      }
      if (browserDialer) await WindowsBrowserDialer.prepare();
      if (isWindowsDesktop && appMode == 'vpn' && !await isWindowsElevated()) {
        final executable = Platform.resolvedExecutable.replaceAll("'", "''");
        final script =
            "try { Start-Process -FilePath '$executable' -Verb RunAs -ArgumentList '--notdev-elevated-tun' -ErrorAction Stop; exit 0 } catch { [Console]::Error.WriteLine(\$_.Exception.Message); exit 1 }";
        final launch = await Process.run('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          script,
        ]);
        if (launch.exitCode != 0) {
          throw StateError(
            'Windows TUN requires Administrator permission. '
            '${launch.stderr.toString().trim()}',
          );
        }
        // The elevated copy restores the saved settings and starts the TUN session.
        io.exit(0);
      }
      final linuxTun = isLinuxDesktop && appMode == 'vpn';
      if (linuxTun) {
        _linuxTunSession = true;
        if (!await _linuxCoreHasTunCapability()) {
          // AppImage/portable: ask for the admin password via pkexec.
          // The prompt is the system's; cancelling it fails the connect
          // with a clear message instead of a half-started TUN.
          await _restartCore(elevated: true);
        }
      }
      try {
        await _startWindows(
          config: config,
          appMode: appMode,
          verifyConnection: verifyConnection,
          browserDialer: browserDialer,
          sniSpoof: sniSpoof,
          exit: exit,
          exitDirect: exitDirect,
          exitRegion: exitRegion,
          psiphonConfig: psiphonConfig,
          torBridge: torBridge,
          torCustomBridges: torCustomBridges,
          aetherConfigDir: aetherConfigDir,
          aetherProtocol: aetherProtocol,
          aetherEnvironment: aetherEnvironment,
          sshConfig: sshConfig,
          firefoxVpn: firefoxVpn,
        );
      } catch (_) {
        if (linuxTun) {
          _linuxTunSession = false;
          await _restartCore(elevated: false);
        }
        rethrow;
      }
      return;
    }
    await _methods.invokeMethod('start', {
      'config': jsonEncode(config),
      'remark': remark,
      'perAppMode': perAppMode,
      'apps': apps,
      'mtu': mtu,
      'appendHttpProxy': appendHttpProxy,
      'proxyOnly': proxyOnly,
      'appMode': appMode,
      // Starts that exit process ("psiphon" / "tor"); null for none.
      'exit': exit,
      // The Psiphon / Tor type: the exit connects by itself, not through Xray's psiphon-in / tor-in.
      'exitDirect': exitDirect,
      // The exit's region; "" for the fastest.
      'exitRegion': exitRegion,
      // Tor type: direct, a built-in bridge transport, or custom (torCustomBridges).
      'torBridge': torBridge,
      'torCustomBridges': torCustomBridges,
      'aetherConfigDir': aetherConfigDir,
      // Psiphon config fields for the mode, added to the app's psiphon_config.json (see PsiphonExit.kt).
      'psiphonConfig': psiphonConfig == null ? null : jsonEncode(psiphonConfig),
      // Worker's Browser Dialer: Xray's WebSockets are opened by a WebView (see BrowserDialer.kt).
      'browserDialer': browserDialer,
      'verifyConnection': verifyConnection,
      // Aether connection: Kotlin spawns libaether.so (AetherManager).
      'aetherProtocol': aetherProtocol,
      'aetherEnvironment': aetherEnvironment == null
          ? null
          : jsonEncode(aetherEnvironment),
      // Firefox VPN core: Kotlin spawns libfirefoxcore.so (FirefoxManager).
      'firefoxVpn': firefoxVpn,
      // SSH SOCKS server runs inside the Go core (Controller.configureSSH).
      'sshConfig': sshConfig == null ? null : jsonEncode(sshConfig),
    });
  }

  /// Tests a DNS server through the Go networking module. Latency is the DNS lookup time;
  /// null latency means the server failed its DNS lookup or HTTP 204 validation.
  static Future<({bool ok, double? latency})> checkDns(
    Map<String, dynamic> request,
  ) async {
    final String? raw;
    if (!kIsWeb && isDesktopCore) {
      final result = await _sendWindowsCommand({
        'command': 'checkDns',
        'dns': jsonEncode(request),
      });
      raw = result['dns'] as String?;
    } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      raw = await _methods.invokeMethod<String>(
        'checkDns',
        jsonEncode(request),
      );
    } else {
      throw UnsupportedError(
        'DNS server testing is not available on this platform.',
      );
    }
    if (raw == null || raw.isEmpty) {
      throw StateError('DNS test returned no result.');
    }
    final response = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final ok = response['ok'] == true;
    final latency = response['latency'];
    return (ok: ok, latency: ok && latency is num ? latency.toDouble() : null);
  }

  /// The end of Xray's log for the current/last connection.
  static Future<String> readLog({String log = 'xray'}) async {
    if (!kIsWeb && isDesktopCore) {
      if (log == 'xray') return _windowsLogLines.join('\n');
      if (log == 'ssh') {
        return _windowsLogLines
            .where((line) => line.contains('[SSH]'))
            .join('\n');
      }
      if (log == 'aether' || log == 'aetherScan') {
        final path = log == 'aether'
            ? _windowsAetherLogPath
            : _windowsAetherScanLogPath;
        if (path == null) return '';
        try {
          return await File(path).readAsString(encoding: utf8);
        } on FileSystemException {
          return '';
        }
      }
      if (log != 'tor' && log != 'psiphon') return '';
      final file = File(
        '${_desktopDataDir()}${Platform.pathSeparator}${log == 'tor' ? 'tor.log' : 'psiphon.log'}',
      );
      try {
        return await file.readAsString(encoding: utf8);
      } on FileSystemException {
        return '';
      }
    }
    return await _methods.invokeMethod<String>('readLog', {'log': log}) ?? '';
  }

  /// Bytes in each log ("xray", "tor", "psiphon") since the last connect.
  static Future<Map<String, int>> logSizes() async {
    if (!kIsWeb && isDesktopCore) {
      final root = _desktopDataDir();
      Future<int> sizeOf(String name) async {
        try {
          return await File('$root${Platform.pathSeparator}$name').length();
        } on FileSystemException {
          return 0;
        }
      }

      return {
        'xray': utf8.encode(_windowsLogLines.join('\n')).length,
        'ssh': utf8
            .encode(
              _windowsLogLines
                  .where((line) => line.contains('[SSH]'))
                  .join('\n'),
            )
            .length,
        'tor': await sizeOf('tor.log'),
        'psiphon': await sizeOf('psiphon.log'),
        'aether': _windowsAetherLogPath == null
            ? 0
            : await _fileSize(_windowsAetherLogPath!),
        'aetherScan': _windowsAetherScanLogPath == null
            ? 0
            : await _fileSize(_windowsAetherScanLogPath!),
      };
    }
    return (await _methods.invokeMapMethod<String, int>('logSizes')) ??
        const {};
  }

  static Future<int> _fileSize(String path) async {
    try {
      return await File(path).length();
    } on FileSystemException {
      return 0;
    }
  }

  static Future<void> clearLog() async {
    if (!kIsWeb && isDesktopCore) {
      _windowsLogLines.clear();
      final root = _desktopDataDir();
      for (final name in ['tor.log', 'psiphon.log']) {
        try {
          await File('$root${Platform.pathSeparator}$name').writeAsString('');
        } on FileSystemException {
          // A log that has not been created yet is already empty.
        }
      }
      for (final path in [_windowsAetherLogPath, _windowsAetherScanLogPath]) {
        if (path == null) continue;
        try {
          await File(path).writeAsString('');
        } on FileSystemException {
          // A log that has not been created yet is already empty.
        }
      }
      return;
    }
    await _methods.invokeMethod('clearLog');
  }

  /// Saves [content] as [name] and opens the share sheet (Android) or a Save As dialog (Windows).
  static Future<void> shareFile({
    required String name,
    required String content,
    String title = 'Share',
  }) async {
    if (isWindowsDesktop) {
      await _saveWindowsFile(name: name, content: content, title: title);
      return;
    }
    if (isLinuxDesktop) {
      await _saveLinuxFile(name: name, content: content);
      return;
    }
    if (isMacOSDesktop) {
      await _saveMacOSFile(name: name, content: content);
      return;
    }
    await _methods.invokeMethod('shareFile', {
      'name': name,
      'content': content,
      'title': title,
    });
  }

  /// Shows a native Windows Save As dialog and returns the saved path.
  static Future<String?> _saveWindowsFile({
    required String name,
    required String content,
    String title = 'Save NotDev file',
  }) async {
    const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$d = New-Object System.Windows.Forms.SaveFileDialog
$d.Title = $env:NOTDEV_DIALOG_TITLE
$d.FileName = $env:NOTDEV_DEFAULT_FILE_NAME
$d.Filter = 'NotDev settings (*.json)|*.json|All files (*.*)|*.*'
$d.AddExtension = $true
$d.DefaultExt = 'json'
if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.Write($d.FileName)
}
''';
    final result = await Process.run(
      'powershell.exe',
      ['-NoProfile', '-STA', '-Command', script],
      environment: {
        'NOTDEV_DIALOG_TITLE': title,
        'NOTDEV_DEFAULT_FILE_NAME': name,
      },
    );
    if (result.exitCode != 0) {
      throw StateError('Windows Save As dialog failed: ${result.stderr}');
    }
    final path = (result.stdout as String).trim();
    if (path.isEmpty) return null;
    await File(path).writeAsString(content, encoding: utf8, flush: true);
    return path;
  }

  /// Saves [content] as [name] in a Save As dialog on Windows or Downloads on Android.
  /// Returns the path, or null if the user cancelled.
  static Future<String?> saveFile({
    required String name,
    required String content,
  }) {
    if (isWindowsDesktop) {
      return _saveWindowsFile(name: name, content: content);
    }
    if (isLinuxDesktop) {
      return _saveLinuxFile(name: name, content: content);
    }
    if (isMacOSDesktop) {
      return _saveMacOSFile(name: name, content: content);
    }
    return _methods.invokeMethod<String>('saveFile', {
      'name': name,
      'content': content,
    });
  }

  /// Opens the system file picker and returns the chosen file's name and text, or null if cancelled.
  static Future<({String name, String content})?> pickFile() async {
    if (isMacOSDesktop) {
      final path = await _macOSFileDialog(save: false, name: '');
      if (path == null) return null;
      final file = File(path);
      return (
        name: file.uri.pathSegments.last,
        content: await file.readAsString(),
      );
    }
    if (isLinuxDesktop) {
      final path = await _linuxFileDialog(save: false, name: '');
      if (path == null) return null;
      final file = File(path);
      return (
        name: file.uri.pathSegments.last,
        content: await file.readAsString(),
      );
    }
    if (isWindowsDesktop) {
      const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$d = New-Object System.Windows.Forms.OpenFileDialog
$d.Title = 'Import NotDev settings'
$d.Filter = 'NotDev settings (*.json)|*.json|All files (*.*)|*.*'
$d.CheckFileExists = $true
if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.Write($d.FileName)
}
''';
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-STA',
        '-Command',
        script,
      ]);
      if (result.exitCode != 0) {
        throw StateError('Windows file picker failed: ${result.stderr}');
      }
      final path = (result.stdout as String).trim();
      if (path.isEmpty) return null;
      final file = File(path);
      return (
        name: file.uri.pathSegments.last,
        content: await file.readAsString(),
      );
    }
    final file = await _methods.invokeMapMethod<String, String>('pickFile');
    if (file == null) return null;
    return (name: file['name'] ?? '', content: file['content'] ?? '');
  }

  /// Linux Save As via zenity/kdialog when present; otherwise the file is
  /// written to ~/Downloads/NotDev VPN and that path is returned.
  static Future<String?> _saveLinuxFile({
    required String name,
    required String content,
  }) async {
    final chosen = await _linuxFileDialog(save: true, name: name);
    final String path;
    if (chosen != null) {
      path = chosen;
    } else {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      final dir = Directory(
        '$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}NotDev VPN',
      );
      await dir.create(recursive: true);
      path = '${dir.path}${Platform.pathSeparator}$name';
    }
    await File(path).writeAsString(content, encoding: utf8, flush: true);
    return path;
  }

  static Future<String?> _linuxFileDialog({
    required bool save,
    required String name,
  }) async {
    Future<bool> has(String tool) async {
      try {
        return (await Process.run('which', [tool])).exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    try {
      if (await has('zenity')) {
        final result = await Process.run('zenity', [
          '--file-selection',
          if (save) '--save',
          if (save) '--confirm-overwrite',
          '--title=${save ? 'Save NotDev file' : 'Import NotDev settings'}',
          if (save && name.isNotEmpty) '--filename=$name',
          '--file-filter=NotDev settings (*.json) | *.json',
          '--file-filter=All files | *',
        ]);
        final path = (result.stdout as String).trim();
        return result.exitCode == 0 && path.isNotEmpty ? path : null;
      }
      if (await has('kdialog')) {
        final home = Platform.environment['HOME'] ?? '.';
        final result = await Process.run('kdialog', [
          save ? '--getsavefilename' : '--getopenfilename',
          save && name.isNotEmpty
              ? '$home${Platform.pathSeparator}$name'
              : home,
          'NotDev settings (*.json)',
        ]);
        final path = (result.stdout as String).trim();
        return result.exitCode == 0 && path.isNotEmpty ? path : null;
      }
    } catch (_) {
      // Fall through to the Downloads default / no selection.
    }
    if (!save) {
      throw StateError(
        'No file picker was found. Install zenity (GNOME) or kdialog (KDE) to import settings.',
      );
    }
    return null;
  }

  /// macOS Save As via the native panel (osascript); cancelling returns
  /// null, and a failed dialog falls back to ~/Downloads/NotDev VPN.
  static Future<String?> _saveMacOSFile({
    required String name,
    required String content,
  }) async {
    String? chosen;
    try {
      chosen = await _macOSFileDialog(save: true, name: name);
    } on StateError {
      chosen = null; // Dialog unavailable: Downloads fallback below.
    }
    if (chosen == _macOSDialogCancelled) return null;
    final String path;
    if (chosen != null) {
      path = chosen;
    } else {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      final dir = Directory(
        '$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}NotDev VPN',
      );
      await dir.create(recursive: true);
      path = '${dir.path}${Platform.pathSeparator}$name';
    }
    await File(path).writeAsString(content, encoding: utf8, flush: true);
    return path;
  }

  static Future<String?> _macOSFileDialog({
    required bool save,
    required String name,
  }) async {
    // The file name travels through the environment, never into the script
    // text, so quotes in it cannot break the AppleScript.
    final script = save
        ? 'set f to choose file name with prompt "Save NotDev file" '
              'default name (system attribute "NOTDEV_DEFAULT_FILE_NAME")\n'
              'POSIX path of f'
        : 'set f to choose file with prompt "Import NotDev settings"\n'
              'POSIX path of f';
    try {
      final result = await Process.run(
        'osascript',
        ['-e', script],
        environment: {'NOTDEV_DEFAULT_FILE_NAME': name},
      );
      final path = (result.stdout as String).trim();
      if (result.exitCode == 0 && path.isNotEmpty) return path;
      // A cancelled panel exits non-zero with error -128; anything else is
      // a real dialog failure the caller may fall back from.
      if ('${result.stderr}'.contains('-128')) {
        return save ? _macOSDialogCancelled : null;
      }
      throw StateError('macOS file dialog failed: ${result.stderr}');
    } on ProcessException catch (error) {
      throw StateError('macOS file dialog failed: $error');
    }
  }

  static const _macOSDialogCancelled = '\u0000cancelled';

  /// Android custom-font picker: copies the chosen .ttf/.otf into the app
  /// Fonts folder and returns its name/path, or null if cancelled.
  static Future<({String name, String path})?> pickFont() async {
    final file = await _methods.invokeMapMethod<String, String>('pickFont');
    if (file == null) return null;
    return (name: file['name'] ?? '', path: file['path'] ?? '');
  }

  static Future<List<({String name, String path})>> listFonts() async {
    final raw = await _methods.invokeListMethod<dynamic>('listFonts');
    return [
      for (final item in raw ?? const [])
        if (item is Map)
          (
            name: item['name']?.toString() ?? '',
            path: item['path']?.toString() ?? '',
          ),
    ];
  }

  /// Gracefully asks the Windows Go host to stop Xray and restore system proxy,
  /// then force-terminates the child if it does not exit promptly.
  static Future<void> shutdownWindows() async {
    if (kIsWeb || !isDesktopCore) return;
    _windowsShuttingDown = true;
    final process = _windowsProcess;
    if (process == null) {
      try {
        await WindowsBrowserDialer.stop().timeout(const Duration(seconds: 1));
      } catch (_) {}
      return;
    }
    if (_windowsStatus == VpnStatus.connecting) {
      await _cancelWindowsStart(process);
    }
    // Do not queue shutdown behind periodic status/traffic requests. Send it
    // directly, then impose a short hard deadline so closing the window stays responsive.
    try {
      process.stdin.writeln(jsonEncode({'command': 'shutdown'}));
      await process.stdin.flush().timeout(const Duration(milliseconds: 700));
    } catch (error) {
      _appendWindowsLog('Could not send graceful core shutdown: $error');
    }
    try {
      await process.exitCode.timeout(const Duration(seconds: 4));
    } catch (_) {
      try {
        if (Platform.isWindows) {
          await Process.run('taskkill.exe', [
            '/T',
            '/F',
            '/PID',
            process.pid.toString(),
          ]).timeout(const Duration(seconds: 1));
        }
      } catch (_) {}
      process.kill();
      try {
        await process.exitCode.timeout(const Duration(seconds: 1));
      } catch (_) {}
    }
    if (identical(_windowsProcess, process)) _windowsProcess = null;
    try {
      await WindowsBrowserDialer.stop().timeout(const Duration(seconds: 1));
    } catch (error) {
      _appendWindowsLog(
        'Browser Dialer shutdown exceeded its deadline: $error',
      );
    }
    _emitWindowsState(VpnStatus.disconnected);
  }

  static Future<void> stop() async {
    if (!kIsWeb && isDesktopCore) {
      try {
        await _stopWindows();
      } finally {
        if (_linuxTunSession) {
          _linuxTunSession = false;
          await _restartCore(elevated: false);
        }
      }
      return;
    }
    await _methods.invokeMethod('stop');
  }

  /// Starts the setup wizard's Tor with [bridges]; returns its HTTP proxy port (SetupTor.kt).
  static Future<int> startSetupTor(List<String> bridges) async {
    if (!kIsWeb && isDesktopCore) {
      throw UnsupportedError(
        'Tor setup retry is not available on desktop yet.',
      );
    }
    return await _methods.invokeMethod<int>('startSetupTor', {
          'bridges': bridges,
        }) ??
        0;
  }

  /// The setup wizard's Tor: bootstrap progress (0-100), whether it runs, and why it stopped.
  static Future<({int progress, bool running, String? error})>
  setupTorStatus() async {
    if (!kIsWeb && isDesktopCore) {
      return (
        progress: 0,
        running: false,
        error: 'Tor setup retry is not available on desktop yet.',
      );
    }
    final m =
        await _methods.invokeMapMethod<String, dynamic>('setupTorStatus') ??
        const {};
    return (
      progress: (m['progress'] as int?) ?? 0,
      running: m['running'] == true,
      error: m['error'] as String?,
    );
  }

  static Future<void> stopSetupTor() {
    if (!kIsWeb && isDesktopCore) {
      return Future.value();
    }
    return _methods.invokeMethod('stopSetupTor');
  }

  /// Starts the local ECH gateway (networking/), used when Cloudflare can't be reached directly.
  static Future<void> startEchGateway() {
    if (!kIsWeb && isDesktopCore) {
      throw UnsupportedError(
        'The ECH gateway is not available on desktop yet.',
      );
    }
    return _methods.invokeMethod('startEchGateway');
  }

  /// Opens an HTTP(S) [url] in the default browser; false if it cannot be opened.
  static Future<bool> openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty) {
      return false;
    }
    if (isWindowsDesktop) {
      try {
        await Process.start('rundll32.exe', [
          'url.dll,FileProtocolHandler',
          uri.toString(),
        ], mode: ProcessStartMode.detached);
        return true;
      } on ProcessException {
        return false;
      }
    }
    if (isUnixDesktop) {
      try {
        await Process.start(isMacOSDesktop ? 'open' : 'xdg-open', [
          uri.toString(),
        ], mode: ProcessStartMode.detached);
        return true;
      } on ProcessException {
        return false;
      }
    }
    try {
      return await _methods.invokeMethod<bool>('openUrl', {
            'url': uri.toString(),
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  /// Windows Domain Fronting CA files use NotDev names. On the first launch
  /// after the executable rename, migrate the old BPB files without losing trust.
  static String get _windowsMitmCaPath => Platform.isWindows
      ? '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}NotDev-Cert'
      : '${_desktopDataDir()}${Platform.pathSeparator}NotDev-Cert';

  static String get _legacyWindowsMitmCaPath =>
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}bpb-cert';

  static Future<String> _ensureWindowsMitmCaPath() async {
    final cert = File('$_windowsMitmCaPath.crt');
    final key = File('$_windowsMitmCaPath.key');
    final legacyCert = File('$_legacyWindowsMitmCaPath.crt');
    final legacyKey = File('$_legacyWindowsMitmCaPath.key');

    try {
      if (!await cert.exists() && await legacyCert.exists()) {
        await legacyCert.copy(cert.path);
      }
      if (!await key.exists() && await legacyKey.exists()) {
        await legacyKey.copy(key.path);
      }
    } catch (_) {
      // Keep using the original files if the install directory is not writable.
    }

    // Older installations may still have the BPB common name inside the PEM.
    // Replace that CA/key pair so the Windows certificate viewer shows NotDev as
    // both the subject (Issued to) and issuer (Issued by).
    final candidateCert = await cert.exists() ? cert : legacyCert;
    final candidateKey = await key.exists() ? key : legacyKey;
    if (await candidateCert.exists()) {
      try {
        final pem = await candidateCert.readAsString();
        final encoded = pem
            .replaceAll(RegExp(r'-----[^-]+-----'), '')
            .replaceAll(RegExp(r'\s+'), '');
        final derText = utf8.decode(
          base64.decode(encoded),
          allowMalformed: true,
        );
        if (derText.contains('BPB MITM CA')) {
          await candidateCert.delete();
          if (await candidateKey.exists()) await candidateKey.delete();
          if (await legacyCert.exists()) await legacyCert.delete();
          if (await legacyKey.exists()) await legacyKey.delete();
          return _windowsMitmCaPath;
        }
      } catch (_) {
        // Preserve unreadable certificate files rather than deleting user data.
      }
    }

    if (await cert.exists() && await key.exists()) {
      // Remove legacy names only after both new files are safely present.
      try {
        if (await legacyCert.exists()) await legacyCert.delete();
        if (await legacyKey.exists()) await legacyKey.delete();
      } catch (_) {
        // A duplicate legacy file is safer than interrupting certificate use.
      }
      return _windowsMitmCaPath;
    }
    if (await legacyCert.exists() && await legacyKey.exists()) {
      return _legacyWindowsMitmCaPath;
    }
    return _windowsMitmCaPath;
  }

  /// Run once during Windows startup so old certificate filenames disappear
  /// from the installation folder even before the user opens Browser Security.
  static Future<void> migrateWindowsMitmCaFiles() async {
    if (kIsWeb || !isDesktopCore) return;
    await _ensureWindowsMitmCaPath();
  }

  static Future<bool> mitmCaExists() async {
    if (!kIsWeb && isDesktopCore) {
      final path = await _ensureWindowsMitmCaPath();
      return await File('$path.crt').exists() &&
          await File('$path.key').exists();
    }
    return await _methods.invokeMethod<bool>('mitmCaExists') ?? false;
  }

  /// Whether this exact generated CA is trusted by the current Windows user.
  static Future<bool> mitmCaInstalled() async {
    if (!isWindowsDesktop) return false;
    final caPath = await _ensureWindowsMitmCaPath();
    final certPath = '$caPath.crt';
    if (!await File(certPath).exists()) return false;
    final escapedPath = certPath.replaceAll("'", "''");
    final script =
        """
\$cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new('$escapedPath')
\$match = Get-ChildItem -Path 'Cert:\\CurrentUser\\Root' | Where-Object { \$_.Thumbprint -eq \$cert.Thumbprint } | Select-Object -First 1
if (\$match) { 'true' } else { 'false' }
""";
    try {
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        script,
      ]);
      return result.exitCode == 0 &&
          result.stdout.toString().trim().toLowerCase() == 'true';
    } catch (_) {
      return false;
    }
  }

  static Future<void> saveMitmCa(MitmCa ca) async {
    if (!kIsWeb && isDesktopCore) {
      final path = await _ensureWindowsMitmCaPath();
      await File(path).parent.create(recursive: true);
      final cert = File('$path.crt');
      final key = File('$path.key');
      await cert.writeAsString(ca.cert, flush: true);
      try {
        await key.writeAsString(ca.key, flush: true);
      } catch (_) {
        if (await cert.exists()) await cert.delete();
        rethrow;
      }
      return;
    }
    await _methods.invokeMethod('saveMitmCa', {'cert': ca.cert, 'key': ca.key});
  }

  /// Opens the generated public CA certificate in the Windows certificate viewer.
  static Future<void> openMitmCaCertificate() async {
    if (!isDesktopCore) {
      throw StateError('Opening the certificate is supported on desktop only.');
    }
    final caPath = await _ensureWindowsMitmCaPath();
    final path = '$caPath.crt';
    if (!await File(path).exists()) {
      throw StateError('Create the certificate first.');
    }
    if (Platform.isLinux || Platform.isMacOS) {
      await Process.start(Platform.isMacOS ? 'open' : 'xdg-open', [
        path,
      ], mode: ProcessStartMode.detached);
      return;
    }
    await Process.start('rundll32.exe', [
      'url.dll,FileProtocolHandler',
      path,
    ], mode: ProcessStartMode.detached);
  }

  /// Opens Android's CA install; on Android 11+ after saving NotDev-Cert.crt to Downloads,
  /// whose path it returns.
  static Future<String?> installMitmCa() async {
    if (isUnixDesktop) {
      // Hand the user the certificate file to import into their browser /
      // system store (Keychain Access on macOS).
      await openMitmCaCertificate();
      return '${await _ensureWindowsMitmCaPath()}.crt';
    }
    return _methods.invokeMethod<String>('installMitmCa');
  }

  static const _geoCountryMarkerName = 'geo-country.txt';

  /// Read the country marker bundled beside the Geo files (also travels with portable copies).
  static Future<String?> geoAssetsCountryMarker() async {
    if (kIsWeb || !isDesktopCore) return null;
    final file = File(
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}assets${Platform.pathSeparator}$_geoCountryMarkerName',
    );
    if (!await file.exists()) return null;
    final value = (await file.readAsString()).trim().toLowerCase();
    return const {'iran', 'china', 'russia'}.contains(value) ? value : null;
  }

  /// Update the marker only after the Geo pair has been saved and verified.
  static Future<void> saveGeoAssetsCountryMarker(String country) async {
    if (!isWindowsDesktop) return;
    // The marker always holds a valid country (Iran is the default); writing
    // 'unknown' broke delta-update verification against the shipped file.
    if (!const {'iran', 'china', 'russia'}.contains(country)) {
      throw ArgumentError.value(country, 'country');
    }
    final file = File(
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}assets${Platform.pathSeparator}$_geoCountryMarkerName',
    );
    await file.parent.create(recursive: true);
    await file.writeAsString('$country\n', flush: true);
  }

  /// Fingerprint the installed pair so an app/portable update that replaces the assets
  /// cannot silently leave the stored country marker pointing at the wrong data.
  static Future<String?> geoAssetsFingerprint() async {
    if (kIsWeb || !isDesktopCore) return null;
    final directory = Directory(
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}assets',
    );
    final hashes = <String>[];
    for (final name in const ['geoip.dat', 'geosite.dat']) {
      final file = File('${directory.path}${Platform.pathSeparator}$name');
      if (!await file.exists()) return null;
      final digest = SHA256Digest().process(await file.readAsBytes());
      hashes.add(
        digest.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
      );
    }
    return hashes.join(':');
  }

  /// Replaces Xray's geo files (geoip.dat, geosite.dat) with [files], each checked against its
  /// SHA-256 (hex) first: none is replaced unless all match. Xray uses them from its next start.
  /// Android: whether geoip.dat/geosite.dat are already on disk.
  static Future<bool> geoAssetsPresent() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    return await _methods.invokeMethod<bool>('geoAssetsPresent') ?? false;
  }

  static Future<void> saveGeoAssets(
    Map<String, ({Uint8List data, String sha256})> files,
  ) async {
    if (isUnixDesktop) {
      throw StateError(
        'Geo files are bundled with the ${isMacOSDesktop ? 'macOS app' : 'Linux package'} '
        'and update with the app; the install location is read-only.',
      );
    }
    if (isWindowsDesktop) {
      const allowed = {'geoip.dat', 'geosite.dat'};
      if (files.isEmpty || files.keys.any((name) => !allowed.contains(name))) {
        throw ArgumentError('Only geoip.dat and geosite.dat can be replaced.');
      }
      final digest = SHA256Digest();
      // Verify every file before touching the installed assets.
      for (final entry in files.entries) {
        final actual = digest
            .process(entry.value.data)
            .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
            .join();
        if (actual != entry.value.sha256.toLowerCase()) {
          throw StateError('${entry.key} failed SHA-256 verification.');
        }
      }
      final directory = Directory(
        '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}assets',
      );
      await directory.create(recursive: true);
      for (final entry in files.entries) {
        final target = File(
          '${directory.path}${Platform.pathSeparator}${entry.key}',
        );
        final temporary = File('${target.path}.tmp');
        final backup = File('${target.path}.bpb-backup');
        await temporary.writeAsBytes(entry.value.data, flush: true);
        if (await backup.exists()) await backup.delete();
        if (await target.exists()) await target.rename(backup.path);
        try {
          await temporary.rename(target.path);
          if (await backup.exists()) await backup.delete();
        } catch (_) {
          if (await backup.exists()) await backup.rename(target.path);
          rethrow;
        }
      }
      return;
    }
    await _methods.invokeMethod('saveGeoAssets', {
      'files': {
        for (final e in files.entries)
          e.key: {'data': e.value.data, 'sha256': e.value.sha256},
      },
    });
  }

  /// The cores' versions, from their own reports: Xray (e.g. 26.10.21) and
  /// the Psiphon (its core's module version) and Tor ("Tor version …") binaries; empty if unknown.
  static Future<
    ({String xray, String psiphon, String tor, String aether, String firefox})
  >
  versions() async {
    if (!kIsWeb && isDesktopCore) {
      final result = await _sendWindowsCommand({'command': 'versions'});
      return (
        xray: result['xray'] as String? ?? '',
        psiphon: result['psiphon'] as String? ?? '',
        tor: result['tor'] as String? ?? '',
        aether: result['aether'] as String? ?? '2.5.5',
        firefox: result['firefox'] as String? ?? '2.0.24',
      );
    }
    final m =
        await _methods.invokeMapMethod<String, String>('versions') ?? const {};
    return (
      xray: m['xray'] ?? '',
      psiphon: m['psiphon'] ?? '',
      tor: m['tor'] ?? '',
      aether: m['aether'] ?? '',
      firefox: m['firefox'] ?? '',
    );
  }

  /// The installed app's version and, on Android, supported ABIs.
  /// Android: open the system installer for a downloaded update APK.
  static Future<void> installApk(String path) async {
    await _methods.invokeMethod('installApk', {'path': path});
  }

  static Future<({String version, List<String> abis})> appInfo() async {
    if (!kIsWeb && isDesktopCore) {
      // Keep this in sync with the version field in pubspec.yaml until a desktop
      // release channel supplies package metadata.
      final arch = switch (Abi.current()) {
        Abi.linuxArm64 || Abi.macosArm64 => 'arm64',
        Abi.linuxX64 || Abi.macosX64 => 'x86_64',
        _ => '',
      };
      return (
        version: appVersionLabel,
        abis: arch.isEmpty ? const <String>[] : [arch],
      );
    }
    final m =
        await _methods.invokeMapMethod<String, dynamic>('appInfo') ?? const {};
    return (
      version: '${m['version'] ?? ''}',
      abis: (m['abis'] as List? ?? const []).map((e) => '$e').toList(),
    );
  }

  /// Whether the native Xray core is still running. Windows exposes this through
  /// the existing lightweight status command; other platforms keep their native
  /// state-event lifecycle and do not use this Windows-only poll.
  static Future<bool> isCoreRunning() async {
    if (!kIsWeb && isDesktopCore) {
      final result = await _sendWindowsCommand({
        'command': 'status',
      }, timeout: const Duration(seconds: 5));
      return result['running'] == true;
    }
    return true;
  }

  /// Delay in ms through the running tunnel.
  static Future<int> measureDelay({String? url}) async {
    if (!kIsWeb && isDesktopCore) {
      final result = await _sendWindowsCommand({
        'command': 'delay',
        'url': url,
      });
      return (result['delay'] as num?)?.toInt() ?? -1;
    }
    final ms = await _methods.invokeMethod<int>('measureDelay', {'url': url});
    return ms ?? -1;
  }

  /// Measures HTTP delay through each supplied Xray outbound.
  /// The isolated scanner core requires the VPN to be disconnected.
  static Future<Map<String, dynamic>> probeV2rayOutbounds(
    List<Map<String, dynamic>> outbounds, {
    String? probeUrl,
  }) async {
    if (!kIsWeb && isDesktopCore) {
      return _sendWindowsCommand({
        'command': 'probeV2ray',
        'outbounds': outbounds,
        'url': probeUrl,
      }, timeout: const Duration(seconds: 10));
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final raw = await _methods.invokeMethod<String>('probeV2ray', {
        'probes': jsonEncode(outbounds),
        'url': probeUrl ?? '',
      });
      final decoded = jsonDecode(raw ?? '[]');
      if (decoded is Map && decoded['error'] != null) {
        throw StateError('${decoded['error']}');
      }
      return {'pings': decoded};
    }
    throw UnsupportedError(
      'Real V2Ray subscription delay testing is not available on this platform yet.',
    );
  }

  /// Proxied traffic: bytes in the last second and since connecting, sampled by the
  /// VPN service (which also shows proxy and direct rates in its notification).
  static Future<
    ({
      int up,
      int down,
      int totalUp,
      int totalDown,
      int vpnUp,
      int vpnDown,
      int directUp,
      int directDown,
    })
  >
  traffic() async {
    if (!kIsWeb && isDesktopCore) {
      final result = await _sendWindowsCommand({'command': 'traffic'});
      var vpnUp = 0;
      var vpnDown = 0;
      var directUp = 0;
      var directDown = 0;
      // The "exit" outbound carries traffic into the Firefox VPN local proxy.
      // Excluding it makes Firefox Exit Node appear idle despite real traffic.
      const ignored = {'block', 'dns-out'};
      for (final item in (result['traffic'] as String? ?? '').split(';')) {
        final fields = item.split(',');
        if (fields.length != 3) continue;
        final tag = fields[0];
        if (ignored.contains(tag) ||
            tag.startsWith('chain-') ||
            tag.startsWith('redirect-out-')) {
          continue;
        }
        final bytes = int.tryParse(fields[2]) ?? 0;
        if (bytes <= 0) continue;
        final direct = tag == 'direct';
        if (fields[1] == 'uplink') {
          if (direct) {
            directUp += bytes;
          } else {
            vpnUp += bytes;
          }
        } else if (fields[1] == 'downlink') {
          if (direct) {
            directDown += bytes;
          } else {
            vpnDown += bytes;
          }
        }
      }
      final up = vpnUp + directUp;
      final down = vpnDown + directDown;
      return (
        up: up,
        down: down,
        totalUp: up,
        totalDown: down,
        vpnUp: vpnUp,
        vpnDown: vpnDown,
        directUp: directUp,
        directDown: directDown,
      );
    }
    final m = await _methods.invokeMapMethod<String, int>('trafficStats');
    final vpnUp = m?['proxyUp'] ?? 0;
    final vpnDown = m?['proxyDown'] ?? 0;
    final directUp = m?['directUp'] ?? 0;
    final directDown = m?['directDown'] ?? 0;
    return (
      up: vpnUp + directUp,
      down: vpnDown + directDown,
      totalUp: (m?['proxyUpTotal'] ?? 0) + (m?['directUpTotal'] ?? 0),
      totalDown: (m?['proxyDownTotal'] ?? 0) + (m?['directDownTotal'] ?? 0),
      vpnUp: vpnUp,
      vpnDown: vpnDown,
      directUp: directUp,
      directDown: directDown,
    );
  }

  static Future<List<InstalledApp>> installedApps() async {
    final list =
        await _methods.invokeListMethod<Map>('installedApps') ?? const [];
    return list
        .map(
          (m) => InstalledApp(
            m['package'] as String,
            m['label'] as String,
            m['system'] as bool? ?? false,
            m['icon'] as Uint8List?,
          ),
        )
        .toList();
  }
}
