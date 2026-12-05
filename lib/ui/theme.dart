import 'package:flutter/material.dart';

import '../models/theme_color.dart';

// The app's look in one place: the design values below, and [buildTheme], which applies
// them to every Material component. Restyle here rather than in individual widgets.

// region shapes

/// Home controls that must not dismiss the open Connections selector.
const Object kConnectionMenuTapRegionGroup = 'notdev-connection-menu-safe-controls';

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

/// Paints an optional decorative border over an existing card without changing
/// its layout, dimensions, fill, or hit-testing.
class CardBorderStyleOverlay extends StatelessWidget {
  final String style;
  final double radius;
  final double strokeWidth;
  final Widget child;

  const CardBorderStyleOverlay({
    super.key,
    required this.style,
    required this.radius,
    required this.child,
    this.strokeWidth = 1,
  });

  @override
  Widget build(BuildContext context) {
    if (style == 'classic') return child;
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      foregroundPainter: _CardBorderStylePainter(
        style: style,
        primary: scheme.primary,
        secondary: scheme.tertiary,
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
          ..strokeWidth = width + 2
          ..color = glowColor.withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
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
  final Color primary;
  final Color secondary;
  final double radius;
  final double strokeWidth;

  const _CardBorderStylePainter({
    required this.style,
    required this.primary,
    required this.secondary,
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
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 2
          ..color = primary.withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..color = primary.withValues(alpha: 0.95),
      );
    } else if (style == 'gradient') {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 0.35
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [primary, secondary, primary],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CardBorderStylePainter oldDelegate) =>
      style != oldDelegate.style ||
      primary != oldDelegate.primary ||
      secondary != oldDelegate.secondary ||
      radius != oldDelegate.radius ||
      strokeWidth != oldDelegate.strokeWidth;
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
  final inputDecoration = InputDecorationTheme(
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
    ),
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Color.lerp(
      scheme.surface,
      Colors.black,
      scheme.brightness == Brightness.dark ? 0.065 : 0.025,
    ),
    useMaterial3: true,
    fontFamily: fontFamily,
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 20),
      mouseCursor: WidgetStateMouseCursor.clickable,
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(mouseCursor: WidgetStateMouseCursor.clickable),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(mouseCursor: WidgetStateMouseCursor.clickable),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(mouseCursor: WidgetStateMouseCursor.clickable),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(mouseCursor: WidgetStateMouseCursor.clickable),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(mouseCursor: WidgetStateMouseCursor.clickable),
    ),
    // Superellipse corners for every card and dialog.
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer.withValues(alpha: 0.84),
      shape: roundedShape(kSmallCardRadius),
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
