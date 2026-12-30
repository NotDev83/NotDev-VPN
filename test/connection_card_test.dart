import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/connection_card.dart';
import 'package:notdev_vpn/ui/theme.dart';

void main() {
  testWidgets(
    'Connections menu closes on any outside tap on desktop too',
    (tester) async {
      // All platforms: a translucent full-screen listener closes the panel
      // on any outside tap. Pin Linux to prove desktop behaves like Android.
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(1000, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = AppState();
      final cardKey = GlobalKey<ConnectionCardState>();
      var controlTaps = 0;
      var blankTaps = 0;
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.maybeOf(context)?.copyWith(disableAnimations: true) ?? const MediaQueryData(disableAnimations: true), child: child!),
            home: Scaffold(
              body: SizedBox(
                width: 900,
                child: Column(
                  children: [
                    ConnectionCard(key: cardKey),
                    // The selector panel is rendered below the Connections card.
                    // Keep the actionable control below that panel, as it is in the
                    // real home page (inside the Status card), rather than placing
                    // it underneath the overlay and accidentally testing hit-test
                    // occlusion instead of TapRegion's outside-tap behavior.
                    const SizedBox(height: 500),
                    TapRegion(
                      groupId: kConnectionMenuTapRegionGroup,
                      child: FilledButton(
                        onPressed: () => controlTaps++,
                        child: const Text('Outside control'),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => blankTaps++,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsOneWidget);

      // A real, actionable control outside the card receives the tap and
      // the panel closes.
      await tester.tap(find.text('Outside control'));
      await tester.pumpAndSettle();
      expect(controlTaps, 1);
      expect(find.text('Type'), findsNothing);

      // Reopen; an empty area also dismisses it.
      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsOneWidget);
      await tester.tapAt(const Offset(850, 900));
      await tester.pumpAndSettle();
      expect(blankTaps, 1);
      expect(find.text('Type'), findsNothing);

      // The card header still toggles the selector normally.
      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsOneWidget);
      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
