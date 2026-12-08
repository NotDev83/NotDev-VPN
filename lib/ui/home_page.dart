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

class _V2rayPageCompactTheme extends StatelessWidget {
  final Widget child;
  const _V2rayPageCompactTheme({required this.child});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        textTheme: base.textTheme.copyWith(
          titleLarge: base.textTheme.titleLarge?.copyWith(fontSize: 18),
          titleMedium: base.textTheme.titleMedium?.copyWith(fontSize: 14),
          titleSmall: base.textTheme.titleSmall?.copyWith(fontSize: 13),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 13),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 12.5),
          bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 11.5),
          labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 12.5),
          labelMedium: base.textTheme.labelMedium?.copyWith(fontSize: 11.5),
        ),
        iconTheme: base.iconTheme.copyWith(size: 18, color: base.colorScheme.primary),
        listTileTheme: base.listTileTheme.copyWith(
          visualDensity: VisualDensity.compact,
          minTileHeight: 44,
          minVerticalPadding: 4,
          iconColor: base.colorScheme.primary,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
      child: child,
    );
  }
}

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
    final gap = defaultTargetPlatform == TargetPlatform.windows ? 6.0 : 16.0;

    Future<void> applyPendingChanges() async {
      _connectionCardKey.currentState?.collapse();
      await state.reconnect(
        onSshHostKey: (fingerprint) =>
            showSshHostKeyDialog(context, fingerprint),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'images/icon/NotDev-Icon.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 6),
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => const LinearGradient(
                colors: [Color(0xFFFFA726), Color(0xFFE85D9E), Color(0xFF6C8CFF)],
              ).createShader(bounds),
              child: Text(
                appProductName,
                style: const TextStyle(fontWeight: FontWeight.normal),
              ),
            ),
          ],
        ),
        actions: [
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
                builder: (_) => _V2rayPageCompactTheme(child: const V2raySubscriptionsPage()),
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
          SafeArea(
            bottom: false,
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
                  ConnectionCard(
                    key: _connectionCardKey,
                    overlayHeaderBuilder: (overlayContext) {
                      if (!state.needsReconnect) return const SizedBox.shrink();
                      return _ReconnectBanner(
                        onApply: applyPendingChanges,
                        showCancel: state.hasPendingConnectionSelectionChanges,
                        onCancel: state.cancelConnectionSelectionChanges,
                      );
                    },
                  ),
                  SizedBox(height: defaultTargetPlatform == TargetPlatform.windows ? 10 : 16),
                  const StatusCard(),
                ],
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
        leading: Icon(
          Symbols.sync_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: const Text('Settings changed'),
        subtitle: const Text('Reconnect to apply them.'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showCancel) ...[
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF87464C),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: onCancel,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.tonal(
              onPressed: onApply,
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }
}
