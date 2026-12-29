import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'theme.dart';
import 'tv.dart';
import 'flag_text.dart';
import '../models/settings.dart';
import '../state/app_state.dart';

/// Chip showing the selected value; tapping opens a menu with the selected item highlighted.
class ChipMenu<T> extends StatelessWidget {
  final List<T> values;
  final T? selected;
  final String? placeholder;
  final double width;
  final bool expand;
  final String Function(T) label;

  /// Optional tags after the label (e.g. the protocol), each in its own badge.
  final List<String> Function(T)? badges;

  /// Optional tags under the label, in the open menu only (e.g. a chain proxy's protocol).
  final List<String> Function(T)? subtitleBadges;
  final ValueChanged<T> onSelected;
  final bool enabled;

  const ChipMenu({
    super.key,
    required this.values,
    required this.selected,
    this.placeholder,
    this.width = 170,
    this.expand = false,
    required this.label,
    this.badges,
    this.subtitleBadges,
    required this.onSelected,
    this.enabled = true,
  });

  /// One tag (a protocol, TCP / UDP…), as the chips show it; also used by ChoicePref.
  static Widget badge(BuildContext context, String text) {
    final theme = Theme.of(context);
    // Keep the VLESS protocol tag recognizable regardless of the user's theme color.
    final isVless = text.toUpperCase() == 'VLESS';
    final background = isVless
        ? const Color(0xFF2563EB)
        : theme.colorScheme.primaryContainer;
    final foreground = isVless
        ? Colors.white
        : theme.colorScheme.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.normal,
        ),
      ),
    );
  }

  /// Opens the same dropdown menu as on Windows, anchored under the chip.
  /// Implemented with an explicit OverlayEntry (instead of MenuAnchor, whose
  /// menu did not respond to touch inside the Connections overlay panel on
  /// Android) so tapping works identically with mouse and touch.
  void _openDropdown(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (overlayBox == null) return;
    final chipTopLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final chipSize = box.size;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = context
            .dependOnInheritedWidgetOfExactType<AppScope>()
            ?.notifier
            ?.device ??
        const DeviceSettings();
    final menuBorderColor = cardGlowColor(device.homeCardGlowColor, scheme.primary);
    final screen = overlayBox.size;
    final menuWidth = math.min(
      math.max(chipSize.width, width + 24),
      screen.width - 16,
    );
    final left = (chipTopLeft.dx + chipSize.width - menuWidth)
        .clamp(8.0, math.max(8.0, screen.width - menuWidth - 8)).toDouble();
    final bottomInset = math.max(MediaQuery.viewPaddingOf(context).bottom, 48.0);
    final maxMenuHeight = math.max(
      120.0,
      screen.height - (chipTopLeft.dy + chipSize.height + 6) - bottomInset - 8,
    );

    late OverlayEntry entry;
    // Remote Back closes the dropdown first (it is an overlay, not a
    // route), and focus returns to the chip it came from.
    final previousFocus = FocusManager.instance.primaryFocus;
    late void Function() close;
    bool backClose() {
      close();
      return true;
    }
    close = () {
      TvBackHandlers.unregister(backClose);
      if (entry.mounted) entry.remove();
      if (TvMode.enabled) previousFocus?.requestFocus();
    };
    if (TvMode.enabled) TvBackHandlers.register(backClose);

    entry = OverlayEntry(
      builder: (overlayContext) => Stack(
        children: [
          // Tap anywhere outside closes the menu; tapping outside the
          // Connections panel too also closes the panel.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: close,
            ),
          ),
          Positioned(
            left: left,
            top: chipTopLeft.dy + chipSize.height + 6,
            width: menuWidth,
            child: TapRegion(
              groupId: kConnectionMenuTapRegionGroup,
              child: Material(
                elevation: 12,
                color: scheme.surfaceContainer,
                shape: roundedShape(kMenuRadius,
                    side: BorderSide(
                      color: device.homeCardBorderStyle == 'classic'
                          ? scheme.outlineVariant.withValues(alpha: 0.72)
                          : menuBorderColor.withValues(alpha: 0.72),
                      width: 0.8,
                    )),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxMenuHeight),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    children: [
                      for (final (index, v) in values.indexed) ...[
                        if (index > 0)
                          Divider(
                              height: 1,
                              thickness: 0.65,
                              indent: 10,
                              endIndent: 10,
                              color: device.homeCardBorderStyle == 'classic'
                                  ? scheme.outlineVariant.withValues(alpha: 0.55)
                                  : menuBorderColor.withValues(alpha: 0.28)),
                        InkWell(
                          // On a TV the remote starts on the current value.
                          autofocus: TvMode.enabled &&
                              (v == selected ||
                                  (selected == null && index == 0)),
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          onTap: () {
                            close();
                            onSelected(v);
                          },
                          child: Container(
                            color: v == selected
                                ? Color.lerp(
                                    scheme.surfaceContainer,
                                    scheme.primary,
                                    scheme.brightness == Brightness.dark
                                        ? 0.38
                                        : 0.22,
                                  )
                                : null,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            child: Row(children: [
                              Expanded(
                                  child: switch (subtitleBadges?.call(v)) {
                                final tags? when tags.isNotEmpty => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      FlagText(label(v),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 4),
                                      Wrap(spacing: 4, runSpacing: 4, children: [
                                        for (final tag in tags)
                                          badge(overlayContext, tag)
                                      ]),
                                    ],
                                  ),
                                _ => FlagText(label(v),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                              }),
                              if (badges?.call(v) case final tags?)
                                for (final (i, tag) in tags.indexed) ...[
                                  SizedBox(width: i == 0 ? 12 : 4),
                                  badge(overlayContext, tag)
                                ],
                            ]),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(entry);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Builder(
      builder: (chipContext) => Material(
        color: scheme.surfaceContainerHighest,
        shape: const StadiumBorder(),
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          customBorder: const StadiumBorder(),
          onTap: enabled ? () => _openDropdown(chipContext) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            child: SizedBox(
              width: expand ? double.infinity : width,
              child: Row(
                children: [
                  Expanded(
                    child: FlagText(
                      selected == null ? (placeholder ?? '') : label(selected as T),
                      style: theme.textTheme.labelLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(Symbols.expand_more_rounded, size: 20, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
