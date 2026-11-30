import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bpb/state/app_state.dart';
import 'package:bpb/ui/connection_card.dart';

void main() {
  testWidgets(
    'Connections menu stays open for other controls and closes on a true outside tap',
    (tester) async {
      final state = AppState();
      final cardKey = GlobalKey<ConnectionCardState>();
      var controlTaps = 0;
      var blankTaps = 0;
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            home: TapRegionSurface(
              child: Scaffold(
                body: SizedBox(
                  width: 900,
                  child: Column(
                    children: [
                      ConnectionCard(key: cardKey),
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
        ),
      );

      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsOneWidget);

      // A real, actionable control outside the card must keep the selector open.
      await tester.tap(find.text('Outside control'));
      await tester.pumpAndSettle();
      expect(controlTaps, 1);
      expect(find.text('Type'), findsOneWidget);

      // An otherwise empty area is a genuine outside tap and dismisses it.
      await tester.tapAt(const Offset(450, 650));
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
    },
  );
}
