import 'package:flutter/material.dart';

/// Lays [child] out at `window / scale` and paints it scaled back up to
/// fill the window, so every element (not only text) grows with UI Scale.
///
/// The [Align] is essential: without it the tight full-window constraints
/// from the app root force the [SizedBox] back to the full window size,
/// so the layout happens at full width and [Transform.scale] then paints
/// it larger than the window, clipping the right and bottom edges.
/// [Align] loosens the constraints so the child really gets the scaled
/// size, and the transform's hit testing maps pointer coordinates back
/// into the scaled layout.
class UiScaleShell extends StatelessWidget {
  final double scale;
  final double fontScale;
  final Widget child;

  const UiScaleShell({
    super.key,
    required this.scale,
    required this.fontScale,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final scaledSize = Size(mq.size.width / scale, mq.size.height / scale);
    EdgeInsets divide(EdgeInsets e) => EdgeInsets.fromLTRB(
      e.left / scale,
      e.top / scale,
      e.right / scale,
      e.bottom / scale,
    );
    return MediaQuery(
      data: mq.copyWith(
        size: scaledSize,
        devicePixelRatio: mq.devicePixelRatio * scale,
        padding: divide(mq.padding),
        viewPadding: divide(mq.viewPadding),
        viewInsets: divide(mq.viewInsets),
        systemGestureInsets: divide(mq.systemGestureInsets),
        textScaler: TextScaler.linear(fontScale),
      ),
      child: Align(
        alignment: Alignment.topLeft,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: scaledSize.width,
            height: scaledSize.height,
            child: child,
          ),
        ),
      ),
    );
  }
}
