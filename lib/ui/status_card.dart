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
                  Text('Verify SSH Server Host Key', style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.normal)),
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

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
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
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.normal,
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
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: TapRegion(
                groupId: kConnectionMenuTapRegionGroup,
                child: SegmentedButton<AppMode>(
                segments: [
                  ButtonSegment<AppMode>(
                    value: AppMode.proxy,
                    label: const Text('Proxy'),
                    icon: const Icon(Symbols.swap_horiz_rounded),
                  ),
                  if (defaultTargetPlatform == TargetPlatform.windows)
                    const ButtonSegment<AppMode>(
                      value: AppMode.systemProxy,
                      label: Text('System Proxy'),
                      icon: Icon(Symbols.desktop_windows_rounded),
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
                      icon: Icon(Symbols.language_rounded),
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
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                  shape: WidgetStateProperty.all(
                    const StadiumBorder(),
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
    );
  }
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
      const yellow = Color(0xFFFFD54F);
      return SizedBox(
        height: 24,
        width: double.infinity,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Keep the IP itself on the exact horizontal center of the metric.
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.fromLTRB(cloudflare ? 30 : 8, 0, 8, 0),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final style = DefaultTextStyle.of(context).style;
                    final painter = TextPainter(
                      text: TextSpan(text: ipText, style: style),
                      textDirection: TextDirection.ltr,
                      maxLines: 1,
                    )..layout(maxWidth: constraints.maxWidth);
                    final flagLeft = ((constraints.maxWidth + painter.width) / 2 + 4)
                        .clamp(0.0, math.max(0.0, constraints.maxWidth - 20.0)).toDouble();
                    return Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned.fill(child: Center(child: Text(
                          ipText, maxLines: 1, overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ))),
                        if (flag != null) Positioned(
                          left: flagLeft, top: 5.5,
                          child: _WavingCountryFlag(countryCode: flag, height: 13, width: 20),
                        ),
                      ],
                    );
                  },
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
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ),
            
          ],
        ),
      );
    }

    final refreshIps = state.isConnected ? state.refreshMyIps : null;
    final myIpValue = ip(ips?.other ?? ips?.cloudflare);
    return Column(
      children: [
        Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: _Metric(icon: Symbols.location_on_rounded, iconColor: const Color(0xFFFFA34D), label: 'Public IP', value: myIpValue, onTap: refreshIps)),
          const SizedBox(width: 8),
          Expanded(child: _Metric(icon: Symbols.speed_rounded, iconColor: _green, label: 'Ping', value: const _PingButton(), valueWeight: FontWeight.normal)),
          const SizedBox(width: 8),
          Expanded(child: _Metric(icon: Symbols.timer_rounded, iconColor: _red, label: 'Duration',
            value: Text(state.isConnected && since != null
              ? formatDuration(DateTime.now().difference(since)) : '—', textAlign: TextAlign.center))),
        ]),
        const SizedBox(height: 8),
        Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: _SpeedMetric(icon: Symbols.download_rounded, label: 'Download', value: state.downSpeed, color: const Color(0xFF20D6A0))),
          const SizedBox(width: 8),
          Expanded(child: _ConnectionTypeMetric()),
          const SizedBox(width: 8),
          Expanded(child: _SpeedMetric(icon: Symbols.upload_rounded, label: 'Upload', value: state.upSpeed, color: const Color(0xFF4F8DF7))),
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
        ..setEntry(3, 2, 0.0025)
        ..rotateY(math.sin(phase) * 0.34)
        ..rotateZ(math.sin(phase + 0.65) * 0.055)
        ..setEntry(0, 1, math.sin(phase + 0.8) * 0.075);
      return Transform(
        alignment: Alignment.centerLeft,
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

class _SpeedMetric extends StatefulWidget {
  final IconData icon;
  final int value;
  final Color color;
  final String label;
  const _SpeedMetric({required this.icon, required this.value, required this.color, required this.label});
  @override
  State<_SpeedMetric> createState() => _SpeedMetricState();
}

class _SpeedMetricState extends State<_SpeedMetric> with SingleTickerProviderStateMixin {
  final List<int> _samples = [];
  late final AnimationController _motion = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void initState() { super.initState(); _samples.add(widget.value); }

  @override
  void didUpdateWidget(covariant _SpeedMetric oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _samples.add(widget.value);
      if (_samples.length > 32) _samples.removeAt(0);
    }
  }

  @override
  void dispose() { _motion.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 104,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.48), width: 0.7),
      ),
      child: Column(children: [
        Row(children: [
          Container(
            width: 32, height: 32,
            decoration: BoxDecoration(color: widget.color.withValues(alpha: 0.16), shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Icon(widget.icon, size: 19, color: widget.color),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w400))),
          const SizedBox(width: 5),
          Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(
            '${formatBytes(widget.value)}/s',
            style: theme.textTheme.titleMedium?.copyWith(color: widget.color, fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()]),
          ))),
        ]),
        const SizedBox(height: 5),
        Expanded(child: AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => CustomPaint(
            painter: _TrafficChartPainter(samples: List<int>.unmodifiable(_samples), color: widget.color, progress: _motion.value),
            child: const SizedBox.expand(),
          ),
        )),
      ]),
    );
  }
}

class _TrafficChartPainter extends CustomPainter {
  final List<int> samples;
  final Color color;
  final double progress;
  const _TrafficChartPainter({required this.samples, required this.color, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final base = size.height - 3.5;
    final h = math.max(1.0, size.height - 7);
    canvas.drawLine(Offset(0, base), Offset(size.width, base),
      Paint()..color = color.withValues(alpha: 0.18)..strokeWidth = 1.2);
    final vals = samples.isEmpty ? const [0] : samples;
    final peak = vals.fold<int>(0, (a, b) => a > b ? a : b);
    final pts = <Offset>[];
    for (var i = 0; i < vals.length; i++) {
      final x = vals.length == 1 ? size.width : size.width * i / (vals.length - 1);
      final ratio = peak == 0 ? 0.0 : math.log(1 + vals[i]) / math.log(1 + peak);
      pts.add(Offset(x, base - ratio * h * 0.88));
    }
    final path = Path()..moveTo(0, base);
    if (pts.length == 1) {
      path.lineTo(size.width, base);
    } else {
      path.lineTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        final a = pts[i - 1], b = pts[i], mid = (a.dx + b.dx) / 2;
        path.quadraticBezierTo(a.dx, a.dy, mid, (a.dy + b.dy) / 2);
        path.quadraticBezierTo(b.dx, b.dy, b.dx, b.dy);
      }
      path.lineTo(size.width, base);
    }
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.22)..style = PaintingStyle.stroke
      ..strokeWidth = 5..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke
      ..strokeWidth = 2.8..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    final x = size.width * progress;
    var y = pts.isEmpty ? base : pts.last.dy;
    for (var i = 1; i < pts.length; i++) {
      if (x <= pts[i].dx) {
        final a = pts[i - 1], b = pts[i];
        final t = b.dx == a.dx ? 0.0 : (x - a.dx) / (b.dx - a.dx);
        y = a.dy + (b.dy - a.dy) * t;
        break;
      }
    }
    canvas.drawCircle(Offset(x, y), 4, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(Offset(x, y), 3, Paint()..color = color);
    canvas.drawCircle(Offset(x, y), 3, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 1.1);
  }

  @override
  bool shouldRepaint(covariant _TrafficChartPainter old) =>
      old.progress != progress || old.color != color || !listEquals(old.samples, samples);
}

class _ConnectionTypeMetric extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final connected = state.isConnected;
    final (type, protocol) = switch (state.mode) {
      ConnectionMode.worker => ('Worker', 'VLESS'),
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
    final routes = <String>[
      if (state.exitNode == ExitNode.chain) 'Chain',
      if (state.mode != ConnectionMode.tor && state.exitNode == ExitNode.tor) 'Tor',
      if (state.mode != ConnectionMode.psiphon && state.exitNode == ExitNode.psiphon) 'Psiphon',
    ];
    Widget chip(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(color: connected ? color : muted.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(5)),
      child: Text(text, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 10, height: 1.05, fontWeight: FontWeight.w600)),
    );
    return Container(
      height: 104,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.48), width: 0.7),
      ),
      child: Column(children: [
        Row(children: [
          Container(
            width: 32, height: 32,
            decoration: BoxDecoration(color: const Color(0xFF0EA5E9).withValues(alpha: 0.16), shape: BoxShape.circle),
            alignment: Alignment.center,
            child: const Icon(Symbols.category_rounded, color: Color(0xFF0EA5E9), size: 19),
          ),
          const SizedBox(width: 7),
          Expanded(child: Text('Connection Type', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w400))),
        ]),
        const Spacer(),
        FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(type, style: theme.textTheme.titleMedium?.copyWith(
            color: connected ? theme.colorScheme.onSurface : muted, fontWeight: FontWeight.w700)),
          const SizedBox(width: 6),
          chip(protocol, const Color(0xFF2563EB)),
          for (final route in routes) ...[const SizedBox(width: 4), chip(route, const Color(0xFFDC3545))],
        ])),
        const Spacer(),
      ]),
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
    final theme = Theme.of(context);
    final content = Container(
      height: 104,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.48),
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
              height: 56,
              child: Align(
                alignment: Alignment.center,
                child: Center(child: value),
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return TapRegion(
      groupId: kConnectionMenuTapRegionGroup,
      child: Tooltip(
      message: 'Refresh IP address',
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: content,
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

/// Big round power button. The icon points down while disconnected and flips up when
/// connecting/connected; it glows when connected and shows a spinning ring while busy.
class _PowerButton extends StatefulWidget {
  final double size;
  const _PowerButton({this.size = _button});

  @override
  State<_PowerButton> createState() => _PowerButtonState();
}

class _PowerButtonState extends State<_PowerButton> {
  bool _pressed = false;

  /// Icon rotation in turns. It only ever grows by half a turn, so the icon always
  /// spins clockwise: down → up on connect, up → down on disconnect.
  double? _turns;
  bool? _up;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final busy = state.isBusy;
    final fill = switch (state.status) {
      VpnStatus.connected => _green,
      VpnStatus.disconnected => _red,
      _ => _connecting,
    };
    final up =
        state.status == VpnStatus.connected ||
        state.status == VpnStatus.connecting;
    if (_up == null) {
      _turns = up ? 0 : 0.5;
    } else if (_up != up) {
      _turns = _turns! + 0.5;
    }
    _up = up;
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
          ),
          if (state.isConnected) _PowerPulse(size: widget.size),
          if (busy)
            Positioned.fill(
              child: CircularProgressIndicator(
                strokeWidth: 3,
                strokeCap: StrokeCap.round,
                color: fill,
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
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                // A slightly lighter top-left gives the button some depth.
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(fill, Colors.white, 0.18)!, fill],
                ),
                boxShadow: [
                  // Coloured glow, stronger when connected.
                  BoxShadow(
                    color: fill.withValues(
                      alpha: state.isConnected ? 0.55 : 0.35,
                    ),
                    blurRadius: state.isConnected ? 96 : 72,
                    spreadRadius: 3,
                    offset: const Offset(0, 10),
                  ),
                  // Tight contact shadow under the button.
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  mouseCursor: WidgetStateMouseCursor.clickable,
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
                    child: AnimatedRotation(
                      turns: _turns!,
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutBack,
                      child: busy
                          ? _SpinningArtwork(
                              asset: 'images/icon/Connecting.png',
                              size: widget.size,
                            )
                          : Image.asset(
                              state.status == VpnStatus.connected
                                  ? 'images/icon/Connected.png'
                                  : 'images/icon/Disconnected.png',
                              width: widget.size,
                              height: widget.size,
                              fit: BoxFit.contain,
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

  const _PowerGlow({required this.size, required this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size + 60,
    height: size + 60,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.30),
            blurRadius: 84,
            spreadRadius: 6,
          ),
          BoxShadow(
            color: color.withValues(alpha: 0.15),
            blurRadius: 36,
            spreadRadius: 3,
          ),
        ],
      ),
    ),
  );
}

/// A restrained green pulse that expands a little, then fades completely.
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
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      width: widget.size + 28,
      height: widget.size + 28,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_pulse.value);
          final diameter = widget.size * (1.025 + 0.15 * t);
          final opacity = 0.34 * (1 - t);
          return Center(
            child: Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: _green.withValues(alpha: opacity),
                  width: 2.4,
                ),
                boxShadow: [
                  BoxShadow(
                    color: _green.withValues(alpha: opacity * 0.42),
                    blurRadius: 10 + 8 * t,
                    spreadRadius: 1 + 2 * t,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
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
    child: Image.asset(
      widget.asset,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
    ),
  );
}

