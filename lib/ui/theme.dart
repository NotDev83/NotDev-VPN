import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../models/theme_color.dart';

// The app's look in one place: the design values below, and [buildTheme], which applies
// them to every Material component. Restyle here rather than in individual widgets.

// region shapes

/// Home controls that must not dismiss the open Connections selector.
const Object kConnectionMenuTapRegionGroup = 'notdev-connection-menu-safe-controls';

/// Keep desktop scrollbars inside the open connection selector's tap region.
class ConnectionMenuScrollBehavior extends MaterialScrollBehavior {
  const ConnectionMenuScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return TapRegion(
      groupId: kConnectionMenuTapRegionGroup,
      child: super.buildScrollbar(context, child, details),
    );
  }
}

// Corner radii follow the card's role: the big status card is the hero and gets the
// extra-large shape; the smaller cards around it share one radius so they read as a group.

/// Status card.
const kHeroRadius = 28.0;

/// Traffic, usage and banner cards.
const kCardRadius = 20.0;

/// Material's default card radius, for the other cards in the app.
const kSmallCardRadius = 12.0;

/// Dialogs (Material's default radius).
const kDialogRadius = 28.0;

/// Menus and dropdown lists.
const kMenuRadius = 16.0;

/// Text fields and dropdown fields, like the small cards they sit in.
const kInputRadius = 12.0;

/// Superellipse ("squircle") corners everywhere: they blend into the edges more smoothly
/// than circular ones.
RoundedSuperellipseBorder roundedShape(
  double radius, {
  BorderSide side = BorderSide.none,
}) => RoundedSuperellipseBorder(
  borderRadius: BorderRadius.circular(radius),
  side: side,
);

/// Paints a configurable, static border without changing card geometry or hit-testing.
class CardBorderStyleOverlay extends StatelessWidget {
  final String style;
  final double radius;
  final double strokeWidth;
  final Color? glowColor;
  final Widget child;

  const CardBorderStyleOverlay({
    super.key,
    required this.style,
    required this.radius,
    required this.child,
    this.strokeWidth = 1,
    this.glowColor,
  });

  @override
  Widget build(BuildContext context) {
    if (style == 'classic') return child;
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      foregroundPainter: _CardBorderStylePainter(
        style: style,
        color: glowColor ?? scheme.primary,
        radius: radius,
        strokeWidth: strokeWidth,
      ),
      child: child,
    );
  }
}

/// Styles the app's superellipse-corner cards while preserving their existing geometry.
class StyledCardShape extends RoundedSuperellipseBorder {
  final String style;
  final Color glowColor;
  final Color gradientColor;

  const StyledCardShape({
    required this.style,
    required this.glowColor,
    required this.gradientColor,
    super.borderRadius = BorderRadius.zero,
    super.side = BorderSide.none,
  });

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    super.paint(canvas, rect, textDirection: textDirection);
    if (style == 'classic') return;
    final width = side.width > 0 ? side.width : 1.0;
    final path = getOuterPath(rect.deflate(width / 2), textDirection: textDirection);
    if (style == 'glow') {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = glowColor.withValues(alpha: 0.95),
      );
    } else if (style == 'gradient') {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width + 0.35
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [glowColor, gradientColor, glowColor],
          ).createShader(rect),
      );
    }
  }
}

class _CardBorderStylePainter extends CustomPainter {
  final String style;
  final Color color;
  final double radius;
  final double strokeWidth;

  const _CardBorderStylePainter({
    required this.style,
    required this.color,
    required this.radius,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= strokeWidth || size.height <= strokeWidth) return;
    final rect = Offset(strokeWidth / 2, strokeWidth / 2) &
        Size(size.width - strokeWidth, size.height - strokeWidth);
    final path = roundedShape(radius).getOuterPath(rect);

    if (style == 'glow') {
      // Glow is intentionally a single, static colour stroke: no blur, sweep or ticker.
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..color = color.withValues(alpha: 0.95),
      );
    } else if (style == 'gradient') {
      // Keep the existing multicolour sweep, frozen at one orientation.
      final gradient = SweepGradient(
        colors: const [
          Color(0xFF9B5DE5),
          Color(0xFF172B78),
          Color(0xFFFF9F43),
          Color(0xFFE84855),
          Color(0xFF9B5DE5),
        ],
        stops: const [0, 0.25, 0.52, 0.76, 1],
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 0.25
          ..shader = gradient.createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CardBorderStylePainter oldDelegate) =>
      style != oldDelegate.style ||
      color != oldDelegate.color ||
      radius != oldDelegate.radius ||
      strokeWidth != oldDelegate.strokeWidth;
}

Color cardGlowColor(String value, Color fallback) {
  final raw = value.startsWith('#') ? value.substring(1) : value;
  final parsed = int.tryParse(raw, radix: 16);
  return parsed == null ? fallback : Color(0xFF000000 | parsed);
}

// endregion

// region form spacing

/// Space between stacked fields in a form card (fragments, noises).
const kFieldGap = 16.0;

/// Space on each side of the "–" between a min and a max field.
const kRangeDashGap = 12.0;

// endregion

/// The app theme for [brightness], with the palette seeded from [color] (picked in Settings).
ThemeData buildTheme(Brightness brightness, ThemeColor color, {String fontFamily = 'Tahoma'}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: color.seed,
    brightness: brightness,
  );
  final theme = _buildTheme(scheme, fontFamily);
  // No letter spacing: Material's (up to 0.5) is tuned for Roboto. It's applied to the finished
  // theme's text styles, which already carry the colors and font; to turn it off, return
  // `theme` instead.
  // return theme.copyWith(textTheme: _withoutLetterSpacing(theme.textTheme));
  return theme;
}

ThemeData _buildTheme(ColorScheme scheme, String fontFamily) {
  // Android has no Tahoma/Arial/Segoe UI system fonts: map the built-in
  // choices to Android system sans families so selecting them works.
  final effectiveFontFamily =
      defaultTargetPlatform == TargetPlatform.android
      ? switch (fontFamily) {
          'Tahoma' => 'sans-serif',
          'Arial' => 'sans-serif',
          'Segoe UI' => 'sans-serif',
          _ => fontFamily,
        }
      : fontFamily;
  final inputDecoration = InputDecorationTheme(
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
    ),
  );
  return ThemeData(
    colorScheme: scheme,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    focusColor: Colors.transparent,
    scaffoldBackgroundColor: Color.lerp(
      scheme.surface,
      Colors.black,
      scheme.brightness == Brightness.dark ? 0.065 : 0.025,
    ),
    useMaterial3: true,
    fontFamily: effectiveFontFamily,
    hoverColor: Colors.transparent,
    splashColor: Colors.transparent,
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      mouseCursor: WidgetStateMouseCursor.clickable,
      shape: roundedShape(11),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        mouseCursor: WidgetStateMouseCursor.clickable,
        shape: WidgetStatePropertyAll(roundedShape(10)),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        animationDuration: Duration.zero,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        mouseCursor: WidgetStateMouseCursor.clickable,
        shape: WidgetStatePropertyAll(roundedShape(12)),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        animationDuration: Duration.zero,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        mouseCursor: WidgetStateMouseCursor.clickable,
        shape: WidgetStatePropertyAll(roundedShape(10)),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        animationDuration: Duration.zero,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        mouseCursor: WidgetStateMouseCursor.clickable,
        shape: WidgetStatePropertyAll(roundedShape(10)),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        animationDuration: Duration.zero,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        mouseCursor: WidgetStateMouseCursor.clickable,
        shape: WidgetStatePropertyAll(roundedShape(10)),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        animationDuration: Duration.zero,
      ),
    ),
    // Superellipse corners for every card and dialog.
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer.withValues(alpha: 0.84),
      shape: roundedShape(kSmallCardRadius),
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: DialogThemeData(shape: roundedShape(kDialogRadius)),
    // One style for every text and dropdown field. For filled fields instead of outlined:
    // InputDecorationTheme(filled: true, border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: …)).
    inputDecorationTheme: inputDecoration,
    menuTheme: MenuThemeData(
      style: MenuStyle(
        shape: WidgetStatePropertyAll(roundedShape(kMenuRadius)),
      ),
    ),
    // DropdownMenu doesn't fall back to the theme's inputDecorationTheme (it'd get Flutter's
    // 4 px corners), so its field gets the same one.
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: inputDecoration,
      menuStyle: MenuStyle(
        shape: WidgetStatePropertyAll(roundedShape(kMenuRadius)),
      ),
    ),
    // Floating messages, shaped like the small cards.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: roundedShape(kSmallCardRadius),
    ),
    // Material Symbols Rounded variable axes; tweak here to restyle every icon.
    iconTheme: IconThemeData(
      color: scheme.primary,
      fill: 0,
      weight: 400,
      grade: 0,
      opticalSize: 24,
    ),
  );
}
