import 'dart:async';
import 'dart:io';

import '../product.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../models/settings.dart';
import '../state/app_state.dart';
import 'scanner_channel.dart';
import 'vpn_channel.dart';
import 'xray_config.dart';

/// Desktop close/minimize lifecycle. On Windows the tray remains available
/// while the main window is hidden; on Linux/macOS there is no tray plugin
/// yet (the local tray_manager fork is Windows-only), so minimize is a
/// normal window minimize. Exit always shuts down the Go/Xray child first
/// (restoring the system proxy).
class WindowsLifecycle with WindowListener, TrayListener, ScreenListener {
  WindowsLifecycle._(this.navigatorKey, this.appState);

  final GlobalKey<NavigatorState> navigatorKey;
  final AppState appState;
  static const _choiceKey = 'windows.closeChoice';
  static const _minimizeChoice = 'minimize';
  static const _exitChoice = 'exit';

  static WindowsLifecycle? _instance;
  bool _handlingClose = false;
  bool _exiting = false;
  String? _lastIconState;
  late final MenuItem _proxyMenuItem;
  late final MenuItem _systemProxyMenuItem;
  late final MenuItem _tunMenuItem;

  /// Fit the complete native window (including its title bar) inside the
  /// operating system's current work area, leaving five logical pixels below it.
  Future<void> _fitWindowToWorkArea() async {
    if (_exiting) return;
    final display = await screenRetriever.getPrimaryDisplay();
    final workAreaTop = display.visiblePosition?.dy ?? 0.0;
    final workAreaSize = display.visibleSize ?? display.size;

    if (workAreaSize.isEmpty) return;
    final currentBounds = await windowManager.getBounds();
    final targetHeight = (workAreaSize.height - 5)
        .clamp(1.0, double.infinity)
        .toDouble();
    await windowManager.setBounds(
      Rect.fromLTWH(
        currentBounds.left,
        workAreaTop,
        currentBounds.width,
        targetHeight,
      ),
    );
  }

  @override
  void onScreenEvent(String eventName) {
    unawaited(_fitWindowToWorkArea());
  }

  /// Update both the notification-area icon and the window/taskbar icon on state changes.
  void _updateConnectionIcons() {
    final iconState = !appState.isConnected
        ? 'disconnected'
        : appState.mode == ConnectionMode.firefox
        ? 'firefox-connected'
        : 'connected';
    if (_exiting || _lastIconState == iconState) return;
    _lastIconState = iconState;
    unawaited(_applyConnectionIcons(iconState));
  }

  Future<void> _applyConnectionIcons(String iconState) async {
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final fileName = switch (iconState) {
      'firefox-connected' => 'NotDev-Tray-Connected-Firefox.ico',
      'connected' => 'NotDev-Tray-Connected.ico',
      _ => 'NotDev-Tray.ico',
    };
    final icon = File('$executableDirectory${Platform.pathSeparator}$fileName');
    if (!await icon.exists()) return;
    try {
      // The green variant is a tray-only connected indicator. Keep the window/taskbar
      // icon unchanged; when disconnected, restore the original tray icon.
      await trayManager.setIcon(icon.path);
    } catch (_) {
      // Keep the connection state functional even if Windows rejects an icon update.
    }
  }

  /// Keep exactly one check mark beside the connection mode currently selected in the app.
  void _updateTrayMode() {
    if (_exiting) return;
    final mode = appState.device.appMode;
    _proxyMenuItem.checked = mode == AppMode.proxy;
    _systemProxyMenuItem.checked = mode == AppMode.systemProxy;
    _tunMenuItem.checked = mode == AppMode.vpn;
  }

  static Future<void> initialize(
    GlobalKey<NavigatorState> navigatorKey,
    AppState appState,
  ) async {
    if (!isDesktopCore || _instance != null) {
      return;
    }
    final lifecycle = WindowsLifecycle._(navigatorKey, appState);
    _instance = lifecycle;
    try {
      await VpnChannel.migrateWindowsMitmCaFiles();
    } catch (_) {
      // Certificate migration is best-effort; legacy files remain usable on failure.
    }
    await windowManager.ensureInitialized();
    final elevated = isWindowsDesktop && await VpnChannel.isWindowsElevated();
    final titleVersion = productVersionLabel(appVersion);
    await windowManager.setTitle(
      '$appProductName v$titleVersion${elevated ? ' - ADMIN' : ''}',
    );
    await lifecycle._fitWindowToWorkArea();
    screenRetriever.addListener(lifecycle);
    await windowManager.setPreventClose(true);
    windowManager.addListener(lifecycle);
    if (isLinuxDesktop) {
      // Native GtkStatusIcon tray in the Linux runner; Quit comes back
      // here so the core/system proxy shut down cleanly.
      const MethodChannel('notdev/linux_tray')
          .setMethodCallHandler((call) async {
            if (call.method == 'exit') await lifecycle._exit();
            return null;
          });
      return;
    }
    if (isMacOSDesktop) {
      return;
    }
    trayManager.addListener(lifecycle);
    final trayIcon = File(
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}NotDev-Tray.ico',
    );
    if (await trayIcon.exists()) await trayManager.setIcon(trayIcon.path);
    await trayManager.setToolTip(appProductName);
    appState.addListener(lifecycle._updateConnectionIcons);
    lifecycle._updateConnectionIcons();
    lifecycle._proxyMenuItem = MenuItem.checkbox(
      key: 'mode_proxy',
      label: 'Proxy service only',
      checked: appState.device.appMode == AppMode.proxy,
    );
    lifecycle._systemProxyMenuItem = MenuItem.checkbox(
      key: 'mode_system_proxy',
      label: 'Set system proxy',
      checked: appState.device.appMode == AppMode.systemProxy,
    );
    lifecycle._tunMenuItem = MenuItem.checkbox(
      key: 'mode_tun',
      label: 'TUN mode (all apps)',
      checked: appState.device.appMode == AppMode.vpn,
    );
    appState.addListener(lifecycle._updateTrayMode);
    await trayManager.setContextMenu(
      Menu(
        items: [
          MenuItem(key: 'show_window', label: 'Open NotDev VPN'),
          MenuItem.separator(),
          lifecycle._proxyMenuItem,
          lifecycle._systemProxyMenuItem,
          lifecycle._tunMenuItem,
          MenuItem.separator(),
          MenuItem(key: 'exit_app', label: 'Quit'),
        ],
      ),
    );
  }

  @override
  void onWindowClose() {
    if (!_exiting) unawaited(_handleClose());
  }

  Future<void> _handleClose() async {
    if (_handlingClose || _exiting) return;
    _handlingClose = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_choiceKey);
      if (saved == _minimizeChoice) {
        await _minimize();
        return;
      }
      if (saved == _exitChoice) {
        await _exit();
        return;
      }

      final context = navigatorKey.currentContext;
      if (context == null) {
        await _minimize();
        return;
      }
      if (!context.mounted) return;
      var alwaysUse = false;
      final decision = await showDialog<String>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('What would you like to do?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isMacOSDesktop
                      ? 'Minimize $appProductName or close it completely?'
                      : 'Minimize $appProductName to the system tray or close it completely?',
                ),
                const SizedBox(height: 6),
                ListTileTheme(
                  data: const ListTileThemeData(
                    horizontalTitleGap: 4,
                    minLeadingWidth: 0,
                  ),
                  child: CheckboxListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    contentPadding: EdgeInsets.zero,
                    value: alwaysUse,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Always use this choice',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (value) =>
                        setDialogState(() => alwaysUse = value ?? false),
                  ),
                ),
              ],
            ),
            actions: [
              FilledButton.tonal(
                autofocus: true,
                onPressed: () => Navigator.of(dialogContext).pop('minimize'),
                child: const Text('Minimize'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(dialogContext).pop('exit'),
                icon: const Icon(Icons.close_rounded),
                label: const Text('Close'),
              ),
            ],
          ),
        ),
      );
      // Clicking outside only dismisses this confirmation dialog; keep the app visible.
      if (decision == null) return;
      if (alwaysUse) await prefs.setString(_choiceKey, decision);
      if (decision == _minimizeChoice) {
        await _minimize();
      } else {
        await _exit();
      }
    } finally {
      _handlingClose = false;
    }
  }

  Future<void> _minimize() async {
    if (isMacOSDesktop) {
      await windowManager.minimize();
      return;
    }
    // Windows and Linux (native tray icon): hide to the system tray.
    await windowManager.hide();
  }

  @override
  void onWindowMinimize() {
    // Linux: the minimize button goes to the tray, like Windows.
    if (isLinuxDesktop && !_exiting) {
      unawaited(windowManager.hide());
    }
  }

  Future<void> _showWindow() async {
    await windowManager.show();
    if (isLinuxDesktop) await windowManager.restore();
    await windowManager.focus();
  }

  Future<void> _exit() async {
    if (_exiting) return;
    _exiting = true;

    // Close the visible window immediately. Keep this process alive in the
    // background until every helper/core has finished shutting down.
    try {
      await windowManager.hide();
    } catch (_) {
      // Continue shutdown even if the window could not be hidden.
    }
    unawaited(_finishExit());
  }

  Future<void> _finishExit() async {
    appState.removeListener(_updateTrayMode);
    appState.removeListener(_updateConnectionIcons);
    screenRetriever.removeListener(this);
    try {
      // Independent helpers shut down concurrently so their waits do not add up.
      await Future.wait([
        ScannerChannel.shutdownDesktop(),
        VpnChannel.shutdownWindows(),
      ]);
    } finally {
      try {
        if (isWindowsDesktop) await trayManager.destroy();
      } finally {
        await windowManager.setPreventClose(false);
        await windowManager.destroy();
      }
    }
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final key = menuItem.key;
    if (key == 'show_window') {
      unawaited(_showWindow());
    } else if (key == 'mode_proxy') {
      unawaited(_selectMode(AppMode.proxy));
    } else if (key == 'mode_system_proxy') {
      unawaited(_selectMode(AppMode.systemProxy));
    } else if (key == 'mode_tun') {
      unawaited(_selectMode(AppMode.vpn));
    } else if (key == 'exit_app') {
      unawaited(_exit());
    }
  }

  Future<void> _selectMode(AppMode mode) async {
    if (_exiting || appState.isBusy) return;
    appState.setAppMode(mode);
    await _showWindow();
    await appState.reconnect();
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(_showWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }
}
