import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:material_symbols_icons/symbols.dart';

import 'hover_animated_icon.dart';

import '../state/app_state.dart';
import '../product.dart';
import 'update_dialogs.dart';
import '../services/vpn_channel.dart';
import 'config_view_page.dart';
import 'connection_card.dart';
import 'log_page.dart';
import 'settings_page.dart';
import 'v2ray_subscriptions_page.dart';
import 'theme.dart';
import 'status_card.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _connectionCardKey = GlobalKey<ConnectionCardState>();
  AppState? _listenedState;
  bool _showingAutomaticUpdatePrompt = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!identical(_listenedState, state)) {
      _listenedState?.removeListener(_onAppStateChanged);
      _listenedState = state;
      state.addListener(_onAppStateChanged);
    }
    _maybeShowUpdate(state);
  }

  void _onAppStateChanged() {
    final state = _listenedState;
    if (state != null && mounted) _maybeShowUpdate(state);
  }

  void _maybeShowUpdate(AppState state) {
    if (!state.automaticUpdatePromptPending ||
        state.availableUpdate == null ||
        _showingAutomaticUpdatePrompt) {
      return;
    }
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _showingAutomaticUpdatePrompt = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
        _showingAutomaticUpdatePrompt = false;
        return;
      }
      final shouldShow = await state.consumeAutomaticUpdatePrompt();
      if (!shouldShow || !mounted) {
        _showingAutomaticUpdatePrompt = false;
        return;
      }
      final update = state.availableUpdate;
      if (update != null) {
        await showUpdateAvailableDialog(context, state, update);
      }
      _showingAutomaticUpdatePrompt = false;
    });
  }

  @override
  void dispose() {
    _listenedState?.removeListener(_onAppStateChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    _maybeShowUpdate(state);
    final gap = isDesktopCore ? 6.0 : 16.0;

    Future<void> applyPendingChanges() async {
      _connectionCardKey.currentState?.collapse();
      await state.reconnect(
        onSshHostKey: (fingerprint) =>
            showSshHostKeyDialog(context, fingerprint),
      );
    }

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Text(
          appProductName,
          style: const TextStyle(
            color: Color(0xFFFFA726),
            fontWeight: FontWeight.normal,
          ),
        ),
        actions: [
          // V2Ray is Windows-only; no entry point on Android.
          if (defaultTargetPlatform != TargetPlatform.android)
          IconButton(
            tooltip: 'V2Ray Configs Management',
            icon: HoverAnimatedIcon(
              child: Image.asset(
                'images/icon/V2ray-Icon.png',
                width: 22,
                height: 22,
                fit: BoxFit.contain,
              ),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CompactSettingsTheme(child: const V2raySubscriptionsPage()),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Security Test',
            icon: const HoverAnimatedIcon(child: Icon(Symbols.fact_check_rounded, color: Color(0xFF10B981), size: 22)),
            onPressed: () => VpnChannel.openUrl('https://browserleaks.com/ip'),
          ),
          IconButton(
            tooltip: 'Logs',
            icon: const HoverAnimatedIcon(child: Icon(Symbols.bug_report_rounded, color: Color(0xFFEF5350), size: 22)),
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const LogPage())),
          ),
          IconButton(
            tooltip: 'View config',
            icon: const HoverAnimatedIcon(child: Icon(Symbols.data_object_rounded, color: Color(0xFF26A69A), size: 22)),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const ConfigViewPage())),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const HoverAnimatedIcon(child: Icon(Symbols.settings_rounded, color: Color(0xFF4C8BF5), size: 22)),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const SettingsPage())),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            // Cached layer: full-screen blur must not repaint on 1s traffic ticks.
            child: RepaintBoundary(
              child: IgnorePointer(
              child: ClipRect(
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                  child: Image.asset(
                    'images/icon/bg.jpg',
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -0.18),
                    filterQuality: FilterQuality.high,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.needsReconnect)
                    _ReconnectBanner(
                      onApply: applyPendingChanges,
                      showCancel: state.hasPendingConnectionSelectionChanges,
                      onCancel: state.cancelConnectionSelectionChanges,
                    ),
                  SizedBox(height: gap),
                  // No overlayHeaderBuilder: the banner above is the single
                  // copy (the overlay copy stacked a duplicate on Android).
                  ConnectionCard(key: _connectionCardKey),
                  SizedBox(height: isDesktopCore ? 10 : 28),
                  const StatusCard(),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReconnectBanner extends StatelessWidget {
  final Future<void> Function() onApply;
  final VoidCallback onCancel;
  final bool showCancel;
  const _ReconnectBanner({
    required this.onApply,
    required this.onCancel,
    required this.showCancel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      shape: roundedShape(
        kCardRadius,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.75),
          width: 0.75,
        ),
      ),
      color: Theme.of(context).colorScheme.surfaceContainer,
      elevation: 0,
      child: ListTile(
        dense: defaultTargetPlatform == TargetPlatform.android,
        leading: Icon(
          Symbols.sync_rounded,
          size: defaultTargetPlatform == TargetPlatform.android ? 20 : 24,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Text(
          defaultTargetPlatform == TargetPlatform.android
              ? 'Settings Changed'
              : 'Settings changed',
          style: defaultTargetPlatform == TargetPlatform.android
              ? const TextStyle(fontSize: 14)
              : null,
        ),
        subtitle: Text(
          defaultTargetPlatform == TargetPlatform.android
              ? 'Reconnect to apply'
              : 'Reconnect to apply them.',
          style: defaultTargetPlatform == TargetPlatform.android
              ? const TextStyle(fontSize: 12)
              : null,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showCancel) ...[
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF87464C),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.symmetric(
                    horizontal:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 10
                        : 14,
                    vertical: defaultTargetPlatform == TargetPlatform.android
                        ? 4
                        : 0,
                  ),
                  textStyle: defaultTargetPlatform == TargetPlatform.android
                      ? const TextStyle(fontSize: 12)
                      : null,
                ),
                onPressed: onCancel,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.tonal(
              style: defaultTargetPlatform == TargetPlatform.android
                  ? FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      textStyle: const TextStyle(fontSize: 12),
                    )
                  : null,
              onPressed: onApply,
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }
}
