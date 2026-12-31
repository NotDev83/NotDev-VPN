import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../product.dart';
import '../services/my_ip.dart';
import '../services/xray_config.dart';
import '../services/vpn_channel.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'tv.dart';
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


/// Home status card: state, power button, ping, ISP and exit IPs (the connection's
/// settings are on the ConnectionCard above it).
class StatusCard extends StatelessWidget {
  const StatusCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compact = isDesktopCore;
    final buttonSize = compact ? 104.0 : 132.0; // Android: slightly bigger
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
              // Android: slim side padding so the four metric cards run wider.
              horizontal: compact
                  ? 16
                  : defaultTargetPlatform == TargetPlatform.android
                  ? 8
                  : 24,
              vertical: compact ? 16 : 24,
            ),
            child: Column(
              children: [
                // Android: connect button sits a bit lower.
                SizedBox(
                  height: defaultTargetPlatform == TargetPlatform.android
                      ? 28
                      : 4,
                ),
                TapRegion(
                  groupId: 'status-card-controls',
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
                  state.error ?? subtitle,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: state.error != null
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
                if (defaultTargetPlatform == TargetPlatform.android) ...[
                  const SizedBox(height: 12),
                  // Reserved ping slot above the mode selector (Android):
                  // ping value / Timeout, centered, only while connected.
                  SizedBox(
                    height: 28,
                    child: Center(
                      child: state.isConnected
                          ? const _PingButton()
                          : const SizedBox.shrink(),
                    ),
                  ),
                  const SizedBox(height: 12),
                ] else
                  const SizedBox(height: 26),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: TapRegion(
                    groupId: 'status-card-controls',
                    child: _StatusBorder(
                      color: statusBorderColor,
                      // Clip segment backgrounds/hover to the stadium frame
                      // so they never paint outside the selector outline.
                      child: ClipPath(
                        clipper: const ShapeBorderClipper(
                          shape: StadiumBorder(),
                        ),
                        child: SegmentedButton<AppMode>(
                        segments: [
                          ButtonSegment<AppMode>(
                            value: AppMode.proxy,
                            label: const Text('Proxy'),
                            icon: const Icon(Symbols.swap_horiz_rounded, color: Color(0xFF3B82F6)),
                          ),
                          if (isDesktopCore)
                            const ButtonSegment<AppMode>(
                              value: AppMode.systemProxy,
                              label: Text('System Proxy'),
                              icon: Icon(Symbols.desktop_windows_rounded, color: Color(0xFF22C55E)),
                            )
                          else
                            const ButtonSegment<AppMode>(
                              value: AppMode.vpn,
                              label: Text('VPN mode'),
                              icon: Icon(Symbols.shield_rounded, color: Color(0xFF22C55E)),
                            ),
                          if (isWindowsDesktop || isLinuxDesktop)
                            const ButtonSegment<AppMode>(
                              value: AppMode.vpn,
                              label: Text('TUN'),
                              icon: Icon(Symbols.language_rounded, color: Color(0xFFF59E0B)),
                            ),
                        ],
                        selected: {
                          isMacOSDesktop &&
                                  state.device.appMode == AppMode.vpn
                              ? AppMode.systemProxy
                              : state.device.appMode,
                        },
                        onSelectionChanged: state.isBusy
                            ? null
                            : (selection) => state.setAppMode(selection.first),
                        showSelectedIcon: false,
                        style: ButtonStyle(
                          // No theme-coloured fill: the selected segment is a
                          // neutral grey (as in the screenshots) and the status
                          // colour lives only on the outline (_StatusBorder).
                          // Unselected segments must be opaque: transparent
                          // ones let the green status glow behind the
                          // selector show through as a green fill.
                          backgroundColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? Color.lerp(scheme.surfaceContainerHighest, Colors.white, 0.28)
                                : scheme.surfaceContainerLowest.withValues(
                                    alpha: 0.85,
                                  ),
                          ),
                          foregroundColor: WidgetStateProperty.all(
                            scheme.onSurface,
                          ),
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
                            BorderSide(
                              color: scheme.outlineVariant.withValues(alpha: 0.78),
                              width: 1,
                            ),
                          ),
                          // Hover/pressed wash stays inside the segment.
                          overlayColor: WidgetStateProperty.resolveWith(
                            (states) =>
                                states.contains(WidgetState.hovered) ||
                                        states.contains(WidgetState.pressed)
                                    ? scheme.onSurface.withValues(alpha: 0.08)
                                    : Colors.transparent,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
class _StatusBorder extends StatelessWidget {
  final Color color;
  final Widget child;

  const _StatusBorder({required this.color, required this.child});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      shape: StadiumBorder(
        side: BorderSide(
          color: color == _green ? const Color(0xFF00FF5C) : color,
          width: color == _green ? 1.45 : 1,
        ),
      ),
      shadows: color == _green
          ? [
              BoxShadow(
                color: _green.withValues(alpha: 0.34),
                blurRadius: 8,
                spreadRadius: 0.5,
              ),
            ]
          : const [],
    ),
    child: child,
  );
}

/// Connection metrics with compact download/upload cards aligned to Public IP and ISP.
class _Metrics extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
      final ips = state.myIps;
    Widget ip(IpInfo? info, {bool cloudflare = false}) {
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
      const flagGap = 8.0;
      const yellow = Color(0xFFFFD54F);
      return SizedBox(
        height: 24,
        width: double.infinity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableTextWidth = (constraints.maxWidth -
                    (flag == null ? 0 : flagWidth + flagGap))
                .clamp(0.0, constraints.maxWidth)
                .toDouble();
            final textStyle = DefaultTextStyle.of(context).style;

            // Reserve room for the flag and its gap first. Shorten only when
            // needed, keeping the start of the IP and adding a visible "...".
            String fitIp(String value, double maxWidth) {
              final full = TextPainter(
                text: TextSpan(text: value, style: textStyle),
                textDirection: TextDirection.ltr,
                maxLines: 1,
              )..layout();
              if (full.width <= maxWidth) return value;

              const suffix = '...';
              final suffixPainter = TextPainter(
                text: TextSpan(text: suffix, style: textStyle),
                textDirection: TextDirection.ltr,
                maxLines: 1,
              )..layout();
              if (suffixPainter.width > maxWidth) return '';

              var low = 0;
              var high = value.length;
              while (low < high) {
                final middle = (low + high + 1) ~/ 2;
                final candidatePainter = TextPainter(
                  text: TextSpan(
                    text: '${value.substring(0, middle)}$suffix',
                    style: textStyle,
                  ),
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                )..layout();
                if (candidatePainter.width <= maxWidth) {
                  low = middle;
                } else {
                  high = middle - 1;
                }
              }
              return '${value.substring(0, low)}$suffix';
            }

            final displayedIp = fitIp(ipText, availableTextWidth);
            final ipPainter = TextPainter(
              text: TextSpan(text: displayedIp, style: textStyle),
              textDirection: TextDirection.ltr,
              maxLines: 1,
            )..layout();
            final textWidth = ipPainter.width;
            final groupWidth =
                textWidth + (flag == null ? 0 : flagGap + flagWidth);
            final groupLeft = ((constraints.maxWidth - groupWidth) / 2)
                .clamp(0.0, constraints.maxWidth)
                .toDouble();

            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: groupLeft,
                  top: 0,
                  bottom: 0,
                  width: textWidth,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      displayedIp,
                      maxLines: 1,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                    ),
                  ),
                ),
                if (flag != null)
                  Positioned(
                    left: groupLeft + textWidth + flagGap,
                    top: (24 - flagHeight) / 2,
                    child: CountryFlagImage(
                      countryCode: flag,
                      height: flagHeight,
                      width: flagWidth,
                    ),
                  ),
                if (cloudflare)
                  Positioned(
                    left: 0,
                    top: 0,
                    child: Text(
                      'CF',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: yellow,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      );
    }

    final refreshIps = state.refreshMyIps;
    final twoIps = state.isConnected && state.mode.needsWorker &&
        state.mode != ConnectionMode.worker &&
        state.exitNode == ExitNode.worker;
    final primaryIp = state.isConnected ? (ips?.other ?? ips?.cloudflare) : ips?.local;
    // ISP matches the displayed public IP: the local provider while
    // disconnected, the exit IP's provider once connected.
    final displayedIsp = state.isConnected
        ? (ips?.other?.isp ?? ips?.cloudflare?.isp)
        : ips?.local?.isp;
    final myIpValue = twoIps
        ? Column(mainAxisSize: MainAxisSize.min, children: [
            ip(ips?.other),
            if (state.isConnected) ...[
              const SizedBox(height: 2),
              ip(ips?.cloudflare, cloudflare: true),
            ],
          ])
        : ip(primaryIp);
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    if (isAndroid) {
      // Android: Public IP + ISP row, connection status card under it, then
      // one tidy card with download + upload speed side by side.
      // Two columns: Public IP / connection status, ISP / speed.
      return Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(children: [
              _Metric(icon: Symbols.location_on_rounded, iconColor: const Color(0xFFFFA34D), label: 'Public IP', value: myIpValue, onTap: refreshIps),
              const SizedBox(height: 8),
              _ConnectionTypeMetric(),
            ]),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(children: [
              _Metric(
                icon: Symbols.router_rounded,
                iconColor: const Color(0xFF29B6FF),
                label: 'ISP',
                value: _IspValue(
                  displayedIsp ?? (state.loadingIps ? '…' : '—'),
                ),
                valueWeight: FontWeight.normal,
              ),
              const SizedBox(height: 8),
              const _CombinedSpeedMetric(),
            ]),
          ),
        ],
      );
    }
    return Column(
      children: [
        Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: _Metric(icon: Symbols.location_on_rounded, iconColor: const Color(0xFFFFA34D), label: 'Public IP', value: myIpValue, onTap: refreshIps)),
          const SizedBox(width: 8),
          Expanded(child: _Metric(icon: Symbols.speed_rounded, iconColor: _green, label: 'Ping', value: const _PingButton(), valueWeight: FontWeight.normal)),
          const SizedBox(width: 8),
          Expanded(
            child: _Metric(
              icon: Symbols.router_rounded,
              iconColor: const Color(0xFF29B6FF),
              label: 'ISP',
              value: _IspValue(
                displayedIsp ?? (state.loadingIps ? '…' : '—'),
              ),
              valueWeight: FontWeight.normal,
            ),
          ),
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

/// ISP name, ellipsized to fit its card. Hovering shows the full name in a
/// tooltip, but only when it actually had to be shortened.
class _IspValue extends StatelessWidget {
  final String text;
  const _IspValue(this.text);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final style = DefaultTextStyle.of(context).style;
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final truncated = painter.width > constraints.maxWidth;
        final child = Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        );
        return truncated ? Tooltip(message: text, child: child) : child;
      },
    );
  }
}

// Places the icon midway between the card's left edge and the reserved number area.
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
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: state.device.homeCardsGlass ? 0.54 : 1),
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
                      // Desktop (Windows/Linux) unit larger; Android uses _CombinedSpeedMetric.
                      style: valueStyle?.copyWith(fontSize: 10),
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
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          enabled: state.device.homeCardsGlass,
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: card,
        ),
      ),
    );
  }
}

/// Android: download + upload speed side by side in one tidy card.
class _CombinedSpeedMetric extends StatelessWidget {
  const _CombinedSpeedMetric();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    (String, String) fmt(int value) {
      final kbps = value / 1024.0;
      if (kbps >= 1024) return ((kbps / 1024).toStringAsFixed(1), 'MB/s');
      return (kbps.toStringAsFixed(1), 'KB/s');
    }

    // No icons inside the speed card; the value shrinks to fit one line
    // instead of overflowing its half of the card.
    Widget side(int value, Color color, String label) => Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Builder(builder: (context) {
              final (number, unit) = fmt(value);
              final base = theme.textTheme.titleSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              );
              return Text.rich(
                TextSpan(children: [
                  TextSpan(text: number),
                  TextSpan(
                    text: ' $unit',
                    // Unit at half the number's font size.
                    style: base?.copyWith(
                      fontSize: (base.fontSize ?? 14) / 2,
                    ),
                  ),
                ]),
                textDirection: TextDirection.ltr,
                maxLines: 1,
                softWrap: false,
                style: base,
              );
            }),
          ),
        ],
      ),
    );

    final card = Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: state.device.homeCardsGlass ? 0.54 : 1,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.48),
          width: 0.7,
        ),
      ),
      child: Row(
        textDirection: TextDirection.ltr,
        children: [
          side(state.downSpeed, _green, 'Down'),
          VerticalDivider(
            width: 12,
            indent: 12,
            endIndent: 12,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          side(state.upSpeed, _red, 'Up'),
        ],
      ),
    );
    return CardBorderStyleOverlay(
      style: state.device.homeCardBorderStyle,
      glowColor: cardGlowColor(
        state.device.homeCardGlowColor,
        theme.colorScheme.primary,
      ),
      radius: 14,
      strokeWidth: 0.7,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          enabled: state.device.homeCardsGlass,
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: card,
        ),
      ),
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
      ConnectionMode.gool => ('GOOL', state.core.label),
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
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: state.device.homeCardsGlass ? 0.54 : 1),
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
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          enabled: state.device.homeCardsGlass,
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: card,
        ),
      ),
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
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: state.device.homeCardsGlass ? 0.54 : 1),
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
    // Public IP, Ping and ISP stay on their original flat card borders.
    final styledContent = CardBorderStyleOverlay(
      style: state.device.homeCardBorderStyle,
      glowColor: cardGlowColor(state.device.homeCardGlowColor, theme.colorScheme.primary),
      radius: 14,
      strokeWidth: 0.7,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          enabled: state.device.homeCardsGlass,
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: content,
        ),
      ),
    );
    if (onTap == null) return styledContent;
    return TapRegion(
      groupId: 'status-card-controls',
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
                // Without this, a failed decode renders Flutter's error
                // text at full width and overflows the ping row (this is
                // what kept failing the status card tests in CI).
                errorBuilder: (_, _, _) => Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: pingColor,
                ),
              ),
              const SizedBox(width: 5),
            ],
            if (!noPing) ...[
              const Text('⚡', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 6),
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
      groupId: 'status-card-controls',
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

class _PowerButton extends StatelessWidget {
  final double size;
  const _PowerButton({this.size = _button});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final busy = state.isBusy;
    final fill = switch (state.status) {
      VpnStatus.connected => _green,
      VpnStatus.disconnected => _red,
      _ => _connecting,
    };

    return Semantics(
      button: true,
      label: state.status == VpnStatus.disconnected ? 'Connect' : 'Disconnect',
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          _PowerGlow(
            size: size,
            color: fill,
          ),
          if (busy)
            Positioned.fill(
              child: OverflowBox(
                minWidth: 0,
                minHeight: 0,
                maxWidth: size + 16,
                maxHeight: size + 16,
                child: SizedBox(
                  width: size + 16,
                  height: size + 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    strokeCap: StrokeCap.round,
                    color: fill,
                  ),
                ),
              ),
            ),
          SizedBox(
            width: size,
            height: size,
            child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  // On a TV the remote starts on the connect button.
                  autofocus: TvMode.enabled,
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
                  child: Center(
                    child: busy
                        ? _SpinningArtwork(
                            asset: 'images/icon/NotDev-Connecting.png',
                            size: size,
                          )
                        : ColorFiltered(
                            colorFilter: _powerArtworkFilter,
                            child: Image.asset(
                              state.status == VpnStatus.connected
                                  ? (state.mode == ConnectionMode.firefox
                                      ? 'images/icon/NotDev-Connected-Firefox.png'
                                      : 'images/icon/NotDev-Connected.png')
                                  : 'images/icon/NotDev-Disconnected.png',
                              width: size,
                              height: size,
                              fit: BoxFit.contain,
                              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                                if (wasSynchronouslyLoaded || frame != null) return child;
                                return Icon(
                                  Icons.power_settings_new_rounded,
                                  size: size * 0.42,
                                  color: Colors.white,
                                );
                              },
                              errorBuilder: (_, _, _) => Icon(
                                Icons.power_settings_new_rounded,
                                size: size * 0.42,
                                color: Colors.white,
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


/// Static status-coloured halo; same intensity in Disconnected and Connected states.
class _PowerGlow extends StatelessWidget {
  final double size;
  final Color color;

  const _PowerGlow({
    required this.size,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size + 60),
    painter: _PowerGlowPainter(color: color),
  );
}

class _PowerGlowPainter extends CustomPainter {
  final Color color;
  const _PowerGlowPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = size.shortestSide / 2;
    const alpha = 0.27;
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
      color != oldDelegate.color;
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

