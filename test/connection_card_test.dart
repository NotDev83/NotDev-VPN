import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/connection_card.dart';
import 'package:notdev_vpn/ui/theme.dart';

void main() {
  testWidgets(
    'Connections menu stays open for actionable controls and closes on a true outside tap',
    (tester) async {
      // Desktop panel behavior: on Android a translucent full-screen
      // listener closes the panel on any outside tap, safe controls
      // included. The test host reports Android, so pin Linux.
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

      // A real, actionable control outside the card must receive the tap and
      // keep the selector open.
      await tester.tap(find.text('Outside control'));
      await tester.pumpAndSettle();
      expect(controlTaps, 1);
      expect(find.text('Type'), findsOneWidget);

      // An otherwise empty area is a genuine outside tap and dismisses it.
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
