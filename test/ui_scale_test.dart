import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/ui/ui_scale.dart';

void main() {
  for (final scale in [1.0, 1.25, 1.5, 1.75]) {
    testWidgets('UI scale $scale fills window without clipping', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var taps = 0;
      Size? seenSize;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              UiScaleShell(scale: scale, fontScale: 1, child: child!),
          home: Builder(
            builder: (context) {
              seenSize = MediaQuery.sizeOf(context);
              return Scaffold(
                body: Stack(
                  children: [
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: GestureDetector(
                        key: const Key('corner'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => taps++,
                        child: const SizedBox(width: 40, height: 40),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      // Layout happens at window/scale...
      expect(seenSize!.width, closeTo(1200 / scale, 0.01));
      expect(seenSize!.height, closeTo(800 / scale, 0.01));
      // ...but paints exactly to the window's bottom-right corner.
      final rect = tester.getRect(find.byKey(const Key('corner')));
      expect(rect.right, closeTo(1200, 0.01));
      expect(rect.bottom, closeTo(800, 0.01));
      expect(rect.width, closeTo(40 * scale, 0.01));
      // Pointer coordinates map back into the scaled layout.
      await tester.tapAt(Offset(1200 - 5, 800 - 5));
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
