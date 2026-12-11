import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../services/my_ip.dart';
import '../services/xray_config.dart';
import '../services/vpn_channel.dart';
import '../state/app_state.dart';
import 'format.dart';
import 'theme.dart';
import 'flag_text.dart';

/// First-use SSH trust prompt. The card drops in from above and is centered over the app.
Future<bool> showSshHostKeyDialog(BuildContext context, String fingerprint) async {
  final accepted = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'SSH host key verification',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 460),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final size = MediaQuery.sizeOf(dialogContext);
      final width = size.width * 0.8;
      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 28),
          child: SizedBox(
            width: width,
            child: Dialog(
              alignment: Alignment.topCenter,
              constraints: BoxConstraints.tightFor(width: width),
              insetPadding: EdgeInsets.zero,
              child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Verify SSH Server Host Key', style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  Text('This is the first connection to this SSH server. Verify its fingerprint with your hosting provider before trusting it.', style: Theme.of(dialogContext).textTheme.bodyMedium),
                  const SizedBox(height: 18),
                  Text('SHA256 Fingerprint', style: Theme.of(dialogContext).textTheme.labelLarge),
                  const SizedBox(height: 7),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(dialogContext).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(fingerprint, style: const TextStyle(fontFamily: 'Consolas')),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A36A), foregroundColor: Colors.white, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9)),
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: const Text('Accept & Save'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9)),
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, -0.9), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
  );
  return accepted == true;
}

/// Connected colour; stays green whatever theme colour is picked.
const _green = Color(0xFF39FF75);
const _red = Color(0xFFFF4D5A);
const _connecting = Color(0xFF8293A8);
const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
const _button = 116.0;


/// Home status card: state, power button, duration, ping and exit IPs (the connection's
/// settings are on the ConnectionCard above it).
class StatusCard extends StatefulWidget {
  const StatusCard({super.key});

  @override
  State<StatusCard> createState() => _StatusCardState();
}

class _StatusCardState extends State<StatusCard> {
  /// Ticks the connection duration.
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && AppScope.read(context).isConnected) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compact = defaultTargetPlatform == TargetPlatform.windows;
    final buttonSize = compact ? 104.0 : 116.0;
    final (title, subtitle) = switch (state.status) {
      VpnStatus.connected => ('CONNECTED', 'Tap to disconnect'),
      VpnStatus.connecting => ('CONNECTING', 'Establishing secure connection…'),
      VpnStatus.disconnecting => ('DISCONNECTING', 'Stopping connection…'),
      VpnStatus.disconnected => ('DISCONNECTED', 'Tap to connect'),
    };
    final titleColor = state.isConnected
        ? _green
        : state.status == VpnStatus.disconnected
            ? scheme.onSurface
            : scheme.primary;
    final statusBorderColor = switch (state.status) {
      VpnStatus.connected => _green,
      VpnStatus.disconnected => _red,
      _ => _connecting,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Card(
          margin: EdgeInsets.zero,
          color: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: roundedShape(kHeroRadius, side: BorderSide.none),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 16 : 24,
              vertical: compact ? 16 : 24,
            ),
            child: Column(
              children: [
                const SizedBox(height: 4),
                TapRegion(
                  groupId: kConnectionMenuTapRegionGroup,
                  child: _PowerButton(size: buttonSize),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 26),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: TapRegion(
                    groupId: kConnectionMenuTapRegionGroup,
                    child: _AnimatedStatusBorder(
                      color: statusBorderColor,
                      child: SegmentedButton<AppMode>(
                        segments: [
                          ButtonSegment<AppMode>(
                            value: AppMode.proxy,
                            label: const Text('Proxy'),
                            icon: const Icon(Symbols.swap_horiz_rounded, color: Color(0xFF3B82F6)),
                          ),
                          if (defaultTargetPlatform == TargetPlatform.windows)
                            const ButtonSegment<AppMode>(
                              value: AppMode.systemProxy,
                              label: Text('System Proxy'),
                              icon: Icon(Symbols.desktop_windows_rounded, color: Color(0xFF22C55E)),
                            )
                          else
                            const ButtonSegment<AppMode>(
                              value: AppMode.vpn,
                              label: Text('VPN mode'),
                              icon: Icon(Symbols.shield_rounded),
                            ),
                          if (defaultTargetPlatform == TargetPlatform.windows)
                            const ButtonSegment<AppMode>(
                              value: AppMode.vpn,
                              label: Text('TUN'),
                              icon: Icon(Symbols.language_rounded, color: Color(0xFFF59E0B)),
                            ),
                        ],
                        selected: {state.device.appMode},
                        onSelectionChanged: state.isBusy
                            ? null
                            : (selection) => state.setAppMode(selection.first),
                        showSelectedIcon: false,
                        style: ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          padding: WidgetStateProperty.all(
                            const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                          shape: WidgetStateProperty.all(
                            const StadiumBorder(),
                          ),
                          side: WidgetStateProperty.all(
                            BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.78), width: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                _Metrics(),
              ],
            ),
          ),
      ),
    );
  }
}

/// A fixed status-coloured outline; it does not animate.
class _AnimatedStatusBorder extends StatelessWidget {
  final Color color;
  final Widget child;

  const _AnimatedStatusBorder({required this.color, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: StadiumBorder(side: BorderSide(color: color, width: 1)),
    ),
    child: child,
  );
}

/// Connection metrics with compact download/upload cards aligned to My IP and Duration.
class _Metrics extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final since = state.connectedAt;
    final ips = state.myIps;
    Widget ip(IpInfo? info, {bool cloudflare = false}) {
      if (!state.isConnected) {
        return const Text('—', textAlign: TextAlign.center);
      }
      if (ips == null) {
        return Text(state.loadingIps ? '…' : '—', textAlign: TextAlign.center);
      }
      if (info == null && !cloudflare) {
        return const Text('Unavailable', textAlign: TextAlign.center);
      }

      final ipText = info?.ip ?? '—';
      final flag = info?.country;
      const flagHeight = 14.0;
      const flagWidth = 21.0;
      const yellow = Color(0xFFFFD54F);
      return SizedBox(
        height: 24,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            alignment: Alignment.center,
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (constraints.maxWidth - (flag == null ? 0 : flagWidth + 8))
                        .clamp(0.0, constraints.maxWidth).toDouble(),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(ipText, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
                      ),
                      if (flag != null) ...[
                        const SizedBox(width: 8),
                        CountryFlagImage(countryCode: flag, height: flagHeight, width: flagWidth),
                      ],
                    ],
                  ),
                ),
              ),
              if (cloudflare)
                Positioned(
                  left: 0,
                  child: Text(
                    'CF',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: yellow,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final refreshIps = state.isConnected ? state.refreshMyIps : null;
    final twoIps = state.mode.needsWorker &&
        state.mode != ConnectionMode.worker &&
        state.exitNode == ExitNode.worker;
    final myIpValue = twoIps
        ? Column(mainAxisSize: MainAxisSize.min, children: [
            ip(ips?.other),
            if (state.isConnected) ...[
              const SizedBox(height: 2),
              ip(ips?.cloudflare, cloudflare: true),
            ],
          ])
        : ip(ips?.other);
    return Column(
      children: [
        Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: _Metric(icon: Symbols.location_on_rounded, iconColor: const Color(0xFFFFA34D), label: 'Public IP', value: myIpValue, onTap: refreshIps)),
          const SizedBox(width: 8),
          Expanded(child: _Metric(icon: Symbols.speed_rounded, iconColor: _green, label: 'Ping', value: const _PingButton(), valueWeight: FontWeight.normal)),
          const SizedBox(width: 8),
          Expanded(child: _Metric(icon: Symbols.timer_rounded, iconColor: const Color(0xFF29B6FF), label: 'Duration',
            value: Text(state.isConnected && since != null
              ? formatDuration(DateTime.now().difference(since)) : '—', textAlign: TextAlign.center))),
        ]),
        const SizedBox(height: 8),
        Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: _SpeedMetric(icon: Symbols.download_rounded, value: state.downSpeed, color: _green)),
          const SizedBox(width: 8),
          Expanded(child: _ConnectionTypeMetric()),
          const SizedBox(width: 8),
          Expanded(child: _SpeedMetric(icon: Symbols.upload_rounded, value: state.upSpeed, color: _red)),
        ]),
      ],
    );
  }
}
