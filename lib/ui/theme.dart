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

/// Paints a configurable, animated border without changing card geometry or hit-testing.
class CardBorderStyleOverlay extends StatefulWidget {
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
  State<CardBorderStyleOverlay> createState() => _CardBorderStyleOverlayState();
}

class _CardBorderStyleOverlayState extends State<CardBorderStyleOverlay>
    with SingleTickerProviderStateMixin {
  AnimationController? _rotation;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    // Classic is deliberately animation-free: do not even allocate a ticker.
    if (widget.style != 'classic') _createController();
  }

  void _createController() {
    if (_rotation != null) return;
    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    if (_reduceMotion != true) _rotation!.repeat();
  }

  void _stopAndDisposeController() {
    _rotation?.stop();
    _rotation?.dispose();
    _rotation = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _rotation?.stop();
    } else if (widget.style != 'classic') {
      _createController();
      _rotation?.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant CardBorderStyleOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style == widget.style) return;
    if (widget.style == 'classic') {
      _stopAndDisposeController();
    } else {
      _createController();
      if (_reduceMotion == true) {
        _rotation?.stop();
      } else {
        _rotation?.repeat();
      }
    }
  }

  @override
  void dispose() {
    _stopAndDisposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.style == 'classic') return widget.child;
    final scheme = Theme.of(context).colorScheme;
    final color = widget.glowColor ?? scheme.primary;
    Widget paint(Widget? child) => CustomPaint(
      foregroundPainter: _CardBorderStylePainter(
        style: widget.style,
        color: color,
        secondary: scheme.tertiary,
        radius: widget.radius,
        strokeWidth: widget.strokeWidth,
        phase: _reduceMotion == true ? 0 : (_rotation?.value ?? 0),
      ),
      child: child,
    );
    final controller = _rotation;
    if (_reduceMotion == true || controller == null) return paint(widget.child);
    return AnimatedBuilder(
      animation: controller,
      child: widget.child,
      builder: (context, child) => paint(child),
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
  final Color color;
  final Color secondary;
  final double radius;
  final double strokeWidth;
  final double phase;

  const _CardBorderStylePainter({
    required this.style,
    required this.color,
    required this.secondary,
    required this.radius,
    required this.strokeWidth,
    required this.phase,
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
          ..strokeWidth = strokeWidth + 2.4
          ..color = color.withValues(alpha: 0.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..color = color.withValues(alpha: 0.88),
      );
      final sweep = SweepGradient(
        colors: [
          color.withValues(alpha: 0.02),
          Colors.white.withValues(alpha: 0.98),
          color.withValues(alpha: 0.08),
          color.withValues(alpha: 0.02),
        ],
        stops: const [0.58, 0.68, 0.78, 1],
        transform: GradientRotation(2 * 3.141592653589793 * phase),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 0.15
          ..shader = sweep.createShader(rect),
      );
    } else if (style == 'gradient') {
      final sweep = SweepGradient(
        colors: const [
          Color(0xFF9B5DE5),
          Color(0xFF172B78),
          Color(0xFFFF9F43),
          Color(0xFFE84855),
          Color(0xFF9B5DE5),
        ],
        stops: const [0, 0.25, 0.52, 0.76, 1],
        transform: GradientRotation(2 * 3.141592653589793 * phase),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 0.25
          ..shader = sweep.createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CardBorderStylePainter oldDelegate) =>
      style != oldDelegate.style ||
      color != oldDelegate.color ||
      secondary != oldDelegate.secondary ||
      radius != oldDelegate.radius ||
      strokeWidth != oldDelegate.strokeWidth ||
      phase != oldDelegate.phase;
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
    fontFamily: fontFamily,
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
