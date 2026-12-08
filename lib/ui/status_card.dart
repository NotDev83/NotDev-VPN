import 'dart:async';
import 'dart:math' as math;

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

/// A status-coloured outline with a continuous luminous band travelling clockwise.
class _AnimatedStatusBorder extends StatefulWidget {
  final Color color;
  final Widget child;

  const _AnimatedStatusBorder({
    required this.color,
    required this.child,
  });

  @override
  State<_AnimatedStatusBorder> createState() => _AnimatedStatusBorderState();
}

class _AnimatedStatusBorderState extends State<_AnimatedStatusBorder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _rotation,
    child: widget.child,
    builder: (context, child) => CustomPaint(
      foregroundPainter: _StatusBorderPainter(
        color: widget.color,
        phase: _rotation.value,
      ),
      child: child,
    ),
  );
}

class _StatusBorderPainter extends CustomPainter {
  final Color color;
  final double phase;

  const _StatusBorderPainter({required this.color, required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final rect = Offset(0.6, 0.6) & Size(size.width - 1.2, size.height - 1.2);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)));
    final highlight = Color.lerp(color, Colors.white, color == _green ? 0.88 : 0.76)!;
    final gradient = SweepGradient(
      startAngle: -math.pi / 2,
      endAngle: math.pi * 1.5,
      colors: [
        color.withValues(alpha: 0.02),
        color.withValues(alpha: 0.10),
        highlight.withValues(alpha: 0.96),
        color.withValues(alpha: 0.10),
        color.withValues(alpha: 0.02),
      ],
      stops: const [0, 0.60, 0.70, 0.80, 1],
      // Positive angular rotation moves clockwise in the canvas coordinate system.
      transform: GradientRotation(2 * math.pi * phase),
    );
    // Keep the perimeter itself in the VPN status color; the bright sweep is an overlay.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = color.withValues(alpha: 0.96),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = gradient.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _StatusBorderPainter oldDelegate) =>
      color != oldDelegate.color || phase != oldDelegate.phase;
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
      final ipTextPainter = TextPainter(
        text: TextSpan(text: ipText, style: DefaultTextStyle.of(context).style),
        textDirection: Directionality.of(context),
        maxLines: 1,
      )..layout();
      final ipTextWidth = ipTextPainter.width;
      const flagHeight = 14.0;
      const flagWidth = 21.0;
      final textTop = (24 - ipTextPainter.height) / 2;
      final textBaselineY = textTop +
          ipTextPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      ipTextPainter.dispose();
      const yellow = Color(0xFFFFD54F);
      return SizedBox(
        height: 24,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: Center(
                  child: Text(
                    ipText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              if (flag != null)
                Positioned(
                  left: constraints.maxWidth / 2 + ipTextWidth / 2 + 8,
                  top: textBaselineY - flagHeight,
                  child: _WavingCountryFlag(
                    countryCode: flag,
                    height: flagHeight,
                    width: flagWidth,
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


/// Subtle waving effect used only for the country flag in the home Public IP metric.
class _WavingCountryFlag extends StatefulWidget {
  final String countryCode;
  final double height;
  final double width;

  const _WavingCountryFlag({
    required this.countryCode,
    required this.height,
    required this.width,
  });

  @override
  State<_WavingCountryFlag> createState() => _WavingCountryFlagState();
}

class _WavingCountryFlagState extends State<_WavingCountryFlag>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _wave,
    builder: (context, child) {
      final phase = _wave.value * 2 * math.pi;
      final transform = Matrix4.identity()
        ..setEntry(3, 2, 0.001)
        ..rotateY(math.sin(phase) * 0.13);
      return Transform(
        alignment: Alignment.bottomLeft,
        transform: transform,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(1.5),
          child: CountryFlagImage(
            countryCode: widget.countryCode,
            height: widget.height,
            width: widget.width,
          ),
        ),
      );
    },
  );
}

// Places the icon at the midpoint between the card's left edge and the
// beginning of the reserved widest-number area.
double _centeredIconLeft({
  required double cardLeft,
  required double numberStart,
  required double iconWidth,
}) => (cardLeft + numberStart) / 2 - iconWidth / 2;

class _SpeedMetric extends StatelessWidget {
  final IconData icon;
  final int value;
  final Color color;
  const _SpeedMetric({required this.icon, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final kbps = value / 1024.0;
    final isMegabytes = kbps >= 1024.0;
    final displayedSpeed = isMegabytes ? kbps / 1024.0 : kbps;
    final roundedSpeed = (displayedSpeed * 10).round() / 10.0;
    final speedText = (value > 0 && roundedSpeed == 0 ? 0.1 : roundedSpeed).toStringAsFixed(1);
    final speedUnit = isMegabytes ? 'MB/s' : 'KB/s';
    final valueStyle = theme.textTheme.titleSmall?.copyWith(
      color: color,
      fontSize: 13,
      fontWeight: FontWeight.w400,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    const iconSize = 16.0;
    const cardHorizontalPadding = 8.0;
    const unitGap = 4.0;
    const unitWidth = 34.0;

    // Reserve exactly the width needed by the longest displayed value (555/55).
    // The value itself is centered in this area; the unit never affects its center.
    final numberPainter = TextPainter(
      text: TextSpan(text: '555/55', style: valueStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final numberWidth = numberPainter.width;

    final card = Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: cardHorizontalPadding),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: state.device.homeCardsGlass ? 0.30 : 0.48),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.48),
          width: 0.7,
        ),
      ),
      alignment: Alignment.center,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final centerX = constraints.maxWidth / 2;
          return SizedBox.expand(
            child: Stack(
              textDirection: TextDirection.ltr,
              children: [
                // The numeric value is centered on the center of the whole card.
                Positioned(
                  left: centerX - numberWidth / 2,
                  top: 0,
                  bottom: 0,
                  width: numberWidth,
                  child: Center(
                    child: Text(
                      speedText,
                      textDirection: TextDirection.ltr,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: valueStyle,
                    ),
                  ),
                ),
                // Fixed unit position: one constant gap after the widest number.
                Positioned(
                  left: centerX + numberWidth / 2 + unitGap,
                  top: 0,
                  bottom: 0,
                  width: unitWidth,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      speedUnit,
                      maxLines: 1,
                      softWrap: false,
                      style: valueStyle,
                    ),
                  ),
                ),
                // Fixed icon position, measured from the widest number's left edge.
                Positioned(
                  left: _centeredIconLeft(
                    cardLeft: -cardHorizontalPadding,
                    numberStart: centerX - numberWidth / 2,
                    iconWidth: iconSize,
                  ),
                  top: 0,
                  bottom: 0,
                  width: iconSize,
                  child: Center(child: Icon(icon, size: iconSize, color: color)),
                ),
              ],
            ),
          );
        },
      ),
    );
    return CardBorderStyleOverlay(
      style: state.device.homeCardBorderStyle,
      glowColor: cardGlowColor(state.device.homeCardGlowColor, Theme.of(context).colorScheme.primary),
      radius: 14,
      strokeWidth: 0.7,
      child: card,
    );
  }
}

class _ConnectionTypeMetric extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final connected = state.isConnected;
    final (type, badge) = switch (state.mode) {
      ConnectionMode.worker => ('Worker', 'VLESS'),
      ConnectionMode.v2ray => ('V2ray', 'Xray'),
      ConnectionMode.warp => ('WARP', state.core.label),
      ConnectionMode.masque => ('MASQUE', state.core.label),
      ConnectionMode.ssh => ('SSH', 'TCP'),
      ConnectionMode.psiphon => ('Psiphon', 'SSH'),
      ConnectionMode.tor => ('Tor', 'Onion'),
      ConnectionMode.serverless => ('Serverless', 'Direct'),
      ConnectionMode.aether => ('Aether', 'Aether'),
      ConnectionMode.firefox => ('Firefox VPN', 'Mozilla'),
    };
    final muted = theme.colorScheme.onSurfaceVariant;
    final routeBadges = <String>[
      if (state.exitNode == ExitNode.chain) 'Chain',
      if (state.mode != ConnectionMode.tor && state.exitNode == ExitNode.tor) 'Tor',
      if (state.mode != ConnectionMode.psiphon && state.exitNode == ExitNode.psiphon) 'Psiphon',
      if (state.exitNode == ExitNode.firefox) 'Mozilla',
    ];

    Widget badgeChip(String label, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: connected ? color : muted.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(label, maxLines: 1,
        style: const TextStyle(color: Colors.white,
          fontSize: 10, height: 1.05, fontWeight: FontWeight.w700)),
    );

    final card = Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: state.device.homeCardsGlass ? 0.30 : 0.48),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.48),
          width: 0.7,
        ),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(type, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color: const Color(0xFFF59E0B),
                fontWeight: FontWeight.w700, fontSize: 14.5)),
            const SizedBox(width: 6),
            badgeChip(badge, const Color(0xFF2563EB)),
            for (final route in routeBadges) ...[
              const SizedBox(width: 4),
              badgeChip(route, const Color(0xFFDC3545)),
            ],
          ],
        ),
      ),
    );
    return CardBorderStyleOverlay(
      style: state.device.homeCardBorderStyle,
      glowColor: cardGlowColor(state.device.homeCardGlowColor, theme.colorScheme.primary),
      radius: 14,
      strokeWidth: 0.7,
      child: card,
    );
  }
}

class _Metric extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget value;
  final Color? iconColor;

  /// Tap action to refresh the displayed exit IP.
  final VoidCallback? onTap;
  final FontWeight valueWeight;

  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.iconColor,
    this.onTap,
    this.valueWeight = FontWeight.w400,
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: state.device.homeCardsGlass ? 0.30 : 0.48),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.48),
          width: 0.7,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: iconColor ?? theme.colorScheme.onSurfaceVariant,
                weight: 500,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.normal,
                    fontSize: 14.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          DefaultTextStyle.merge(
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: valueWeight, fontSize: 13)
                .merge(_tabular),
            child: SizedBox(
              height: 38,
              child: Align(
                alignment: Alignment.center,
                child: Center(child: value),
              ),
            ),
          ),
        ],
      ),
    );
    final styledContent = CardBorderStyleOverlay(
      style: state.device.homeCardBorderStyle,
      radius: 14,
      strokeWidth: 0.7,
      child: content,
    );
    if (onTap == null) return styledContent;
    return TapRegion(
      groupId: kConnectionMenuTapRegionGroup,
      child: Tooltip(
      message: 'Refresh IP address',
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: styledContent,
      ),
      ),
    );
  }
}

/// Tests the tunnel ping and shows an image warning when no ping is available.
class _PingButton extends StatelessWidget {
  const _PingButton();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final ping = state.pingMs;
    if (!state.isConnected) return const Text('—');
    final noPing = ping == null || ping < 0;
    const color = _green;
    final pingColor = noPing
        ? theme.colorScheme.error
        : ping < 500
            ? _green
            : ping <= 1500
                ? const Color(0xFFFFA726)
                : _red;

    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          if (state.pinging) ...[
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: color,
              ),
            ),
            const SizedBox(width: 6),
            const Text(
              'Testing',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: color),
            ),
          ] else ...[
            if (noPing) ...[
              Image.asset(
                'images/icon/Warning.png',
                width: 18,
                height: 18,
                fit: BoxFit.contain,
              ),
              const SizedBox(width: 5),
            ],
            Text(
              noPing ? 'Timeout' : '$ping ms',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: pingColor,
                fontSize: 14,
              ),
            ),
          ],
        ],
      ),
    );

    return TapRegion(
      groupId: kConnectionMenuTapRegionGroup,
      child: Tooltip(
      message: 'Test ping',
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        borderRadius: BorderRadius.circular(16),
        onTap: state.pinging ? null : state.testPing,
        child: content,
      ),
      ),
    );
  }
}

/// Big round power button. All three source artworks are upright; the status effects
/// stay outside the protected transparent icon circle.
const _powerArtworkFilter = ColorFilter.matrix(<double>[
  0.84, 0, 0, 0, 8,
  0, 0.84, 0, 0, 8,
  0, 0, 0.84, 0, 8,
  0, 0, 0, 1, 0,
]);

class _PowerButton extends StatefulWidget {
  final double size;
  const _PowerButton({this.size = _button});

  @override
  State<_PowerButton> createState() => _PowerButtonState();
}

class _PowerButtonState extends State<_PowerButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final busy = state.isBusy;
    final fill = switch (state.status) {
      VpnStatus.connected => _green,
      VpnStatus.disconnected => _red,
      _ => _connecting,
    };
    const duration = Duration(milliseconds: 500);

    return Semantics(
      button: true,
      label: state.status == VpnStatus.disconnected ? 'Connect' : 'Disconnect',
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          _PowerGlow(
            size: widget.size,
            color: fill,
            strong: state.isConnected,
          ),
          if (state.isConnected)
            Positioned.fill(
              child: OverflowBox(
                minWidth: 0,
                minHeight: 0,
                maxWidth: widget.size * 1.68,
                maxHeight: widget.size * 1.68,
                child: _PowerPulse(size: widget.size),
              ),
            ),
          if (busy)
            Positioned.fill(
              child: OverflowBox(
                minWidth: 0,
                minHeight: 0,
                maxWidth: widget.size + 16,
                maxHeight: widget.size + 16,
                child: SizedBox(
                  width: widget.size + 16,
                  height: widget.size + 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    strokeCap: StrokeCap.round,
                    color: fill,
                  ),
                ),
              ),
            ),
          AnimatedScale(
            scale: _pressed ? 0.92 : 1,
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              width: widget.size,
              height: widget.size,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.transparent,
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  mouseCursor: WidgetStateMouseCursor.clickable,
                  hoverColor: Colors.transparent,
                  focusColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  splashColor: Colors.transparent,
                  // Keep the protected icon circle completely free of hover/splash tint.
                  // Always tappable: while connecting (Psiphon may search for a long time) it cancels.
                  onTap: () {
                    if (state.status == VpnStatus.disconnected &&
                        state.mode == ConnectionMode.worker &&
                        state.variant == ConnectionVariant.browserDialer &&
                        state.tunMode) {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Browser Dialer is not supported in TUN mode. Switch to Proxy or System Proxy.',
                            ),
                          ),
                        );
                      return;
                    }
                    state.toggle(
                      onSshHostKey: (fingerprint) =>
                          showSshHostKeyDialog(context, fingerprint),
                    );
                  },
                  onHighlightChanged: (v) => setState(() => _pressed = v),
                  child: Center(
                    child: busy
                        ? _SpinningArtwork(
                            asset: 'images/icon/NotDev-connecting.png',
                            size: widget.size,
                          )
                        : ColorFiltered(
                            colorFilter: _powerArtworkFilter,
                            child: Image.asset(
                              state.status == VpnStatus.connected
                                  ? (state.mode == ConnectionMode.firefox
                                      ? 'images/icon/NotDev-Connected-Firefox.png'
                                      : 'images/icon/NotDev-connected.png')
                                  : 'images/icon/NotDev-Disconnected.png',
                              width: widget.size,
                              height: widget.size,
                              fit: BoxFit.contain,
                              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                                if (wasSynchronouslyLoaded || frame != null) return child;
                                return Icon(
                                  Icons.power_settings_new_rounded,
                                  size: widget.size * 0.42,
                                  color: Colors.white,
                                );
                              },
                              errorBuilder: (_, _, _) => Icon(
                                Icons.power_settings_new_rounded,
                                size: widget.size * 0.42,
                                color: Colors.white,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


/// Soft, colour-matched glow kept visible for every button state.
class _PowerGlow extends StatelessWidget {
  final double size;
  final Color color;
  final bool strong;

  const _PowerGlow({
    required this.size,
    required this.color,
    required this.strong,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size + 60),
    painter: _PowerGlowPainter(color: color, strong: strong),
  );
}

class _PowerGlowPainter extends CustomPainter {
  final Color color;
  final bool strong;
  const _PowerGlowPainter({required this.color, required this.strong});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = size.shortestSide / 2;
    final alpha = strong ? 0.34 : 0.27;
    final gradient = RadialGradient(
      colors: [
        Colors.transparent,
        Colors.transparent,
        color.withValues(alpha: alpha),
        color.withValues(alpha: alpha * 0.34),
        Colors.transparent,
      ],
      stops: const [0, 0.69, 0.77, 0.91, 1],
    );
    canvas.drawCircle(rect.center, radius, Paint()..shader = gradient.createShader(rect));
  }

  @override
  bool shouldRepaint(covariant _PowerGlowPainter oldDelegate) =>
      color != oldDelegate.color || strong != oldDelegate.strong;
}

/// Three staggered green rings expand outward and fade as they move away.
class _PowerPulse extends StatefulWidget {
  final double size;
  const _PowerPulse({required this.size});

  @override
  State<_PowerPulse> createState() => _PowerPulseState();
}

class _PowerPulseState extends State<_PowerPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => CustomPaint(
        size: Size.square(widget.size * 1.68),
        painter: _PowerPulsePainter(
          buttonSize: widget.size,
          progress: _pulse.value,
        ),
      ),
    ),
  );
}

class _PowerPulsePainter extends CustomPainter {
  final double buttonSize;
  final double progress;

  const _PowerPulsePainter({
    required this.buttonSize,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    for (var i = 0; i < 3; i++) {
      final t = (progress + i / 3) % 1;
      final eased = Curves.easeOutCubic.transform(t);
      // Start just outside the image's protected circle and travel smoothly outward.
      final diameter = buttonSize * (1.04 + 0.64 * eased);
      final opacity = 0.34 * math.sin(math.pi * t);
      final rect = Rect.fromCircle(center: center, radius: diameter / 2);
      canvas.drawOval(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.8
          ..color = _green.withValues(alpha: opacity * 0.42)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + 4 * eased),
      );
      canvas.drawOval(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.8
          ..color = _green.withValues(alpha: opacity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PowerPulsePainter oldDelegate) =>
      progress != oldDelegate.progress || buttonSize != oldDelegate.buttonSize;
}

class _SpinningArtwork extends StatefulWidget {
  final String asset;
  final double size;

  const _SpinningArtwork({required this.asset, required this.size});

  @override
  State<_SpinningArtwork> createState() => _SpinningArtworkState();
}

class _SpinningArtworkState extends State<_SpinningArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat();

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    turns: _rotation,
    child: ColorFiltered(
      colorFilter: _powerArtworkFilter,
      child: Image.asset(
        widget.asset,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
      ),
    ),
  );
}

