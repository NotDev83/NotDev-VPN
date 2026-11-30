import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bpb/state/app_state.dart';
import 'package:bpb/ui/connection_card.dart';

void main() {
  testWidgets(
    'Connections menu does not intercept outside controls and toggles from its header',
    (tester) async {
      final state = AppState();
      final cardKey = GlobalKey<ConnectionCardState>();
      var outsideTaps = 0;
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (event) {
                    final renderObject = cardKey.currentContext?.findRenderObject();
                    if (renderObject is RenderBox && renderObject.hasSize) {
                      final origin = renderObject.localToGlobal(Offset.zero);
                      if (!(origin & renderObject.size).contains(event.position)) {
                        cardKey.currentState?.collapse();
                      }
                    }
                  },
                  child: Column(
                    children: [
                      ConnectionCard(key: cardKey),
                      Expanded(
                        child: Center(
                          child: FilledButton(
                            onPressed: () => outsideTaps++,
                            child: const Text('Outside target'),
                          ),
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

      await tester.tap(find.text('Outside target'));
      await tester.pumpAndSettle();
      expect(outsideTaps, 1);
      expect(find.text('Type'), findsNothing);

      await tester.tap(find.text('Connections'));
      await tester.pumpAndSettle();
      expect(find.text('Type'), findsNothing);
    },
  );
}
