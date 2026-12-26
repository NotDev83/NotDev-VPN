import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'theme.dart';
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

  /// Android: menus inside the Connections overlay don't respond reliably to
  /// touch, so pick from a bottom sheet instead.
  Future<void> _openAndroidSheet(BuildContext context) async {
    final picked = await showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final v in values)
              ListTile(
                title: FlagText(label(v), maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (badges?.call(v) case final tags?)
                    for (final tag in tags) ...[badge(sheetContext, tag), const SizedBox(width: 4)],
                  if (v == selected) const Icon(Icons.check_rounded),
                ]),
                selected: v == selected,
                onTap: () => Navigator.of(sheetContext).pop(v),
              ),
          ],
        ),
      ),
    );
    if (picked != null) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier?.device ?? const DeviceSettings();
    final menuBorderColor = cardGlowColor(device.homeCardGlowColor, scheme.primary);
    // A few Android builds report a smaller (or zero) bottom view padding for
    // the menu overlay than the navigation bar actually occupies.
    final bottomSystemInset = math.max(
      MediaQuery.viewPaddingOf(context).bottom,
      48.0,
    ).toDouble();
    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      // The app-level SafeArea consumes the body padding, but menu overlays can
      // still span to the window edge. Reserve the nav bar inset, with a 48 dp
      // floor for Android builds that under-report it.
      reservedPadding: EdgeInsets.fromLTRB(8, 8, 8, bottomSystemInset + 8),
      style: MenuStyle(
        shape: WidgetStatePropertyAll(roundedShape(kMenuRadius, side: BorderSide(
          color: device.homeCardBorderStyle == 'classic' ? scheme.outlineVariant.withValues(alpha: 0.72) : menuBorderColor.withValues(alpha: 0.72),
          width: 0.8,
        ))),
      ),
      menuChildren: [
        for (final (index, v) in values.indexed) ...[
          if (index > 0) Divider(height: 1, thickness: 0.65, indent: 10, endIndent: 10, color: device.homeCardBorderStyle == 'classic' ? scheme.outlineVariant.withValues(alpha: 0.55) : menuBorderColor.withValues(alpha: 0.28)),
          TapRegion(
            groupId: kConnectionMenuTapRegionGroup,
            child: MenuItemButton(
              style: ButtonStyle(
                mouseCursor: WidgetStateMouseCursor.clickable,
                shape: WidgetStatePropertyAll(roundedShape(11)),
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (v == selected) {
                    return Color.lerp(
                      scheme.surfaceContainer,
                      scheme.primary,
                      scheme.brightness == Brightness.dark ? 0.38 : 0.22,
                    );
                  }
                  return states.contains(WidgetState.hovered)
                      ? scheme.primary.withValues(alpha: 0.10)
                      : null;
                }),
                foregroundColor: WidgetStatePropertyAll(scheme.onSurface),
                textStyle: WidgetStatePropertyAll(theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.normal)),
              ),
              onPressed: () => onSelected(v),
              child: SizedBox(width: width, child: Row(children: [
                Expanded(child: switch (subtitleBadges?.call(v)) {
                  final tags? when tags.isNotEmpty => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      FlagText(label(v), maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Wrap(spacing: 4, runSpacing: 4, children: [for (final tag in tags) badge(context, tag)]),
                    ]),
                  ),
                  _ => FlagText(label(v), maxLines: 1, overflow: TextOverflow.ellipsis),
                }),
                if (badges?.call(v) case final tags?)
                  for (final (i, tag) in tags.indexed) ...[SizedBox(width: i == 0 ? 12 : 4), badge(context, tag)],

              ])),
            ),
          ),
        ],
      ],
      builder: (context, controller, _) => Material(
        color: scheme.surfaceContainerHighest,
        shape: const StadiumBorder(),
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          customBorder: const StadiumBorder(),
          onTap: enabled
              ? () => defaultTargetPlatform == TargetPlatform.android
                    ? _openAndroidSheet(context)
                    : controller.isOpen
                    ? controller.close()
                    : controller.open()
              : null,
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
