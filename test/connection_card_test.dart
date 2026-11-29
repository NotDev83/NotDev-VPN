import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bpb/state/app_state.dart';
import 'package:bpb/ui/connection_card.dart';

void main() {
  testWidgets(
    'Connections menu closes on outside click and toggles from its header',
    (tester) async {
      final state = AppState();
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                child: Column(
                  children: const [
                    ConnectionCard(),
                    Expanded(
                      child: Center(child: Text('Outside target')),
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

      await tester.tap(find.text('Outside target'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsNothing);

      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsOneWidget);

      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsNothing);
    },
  );
}
