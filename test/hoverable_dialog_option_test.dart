import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/ui/prefs.dart';

const _optionLabels = [
  'Worker',
  'Chain Proxy',
  'Firefox VPN',
  'Psiphon',
  'Tor',
];

void main() {
  for (final hoveredLabel in _optionLabels) {
    testWidgets(
      'shows the hand cursor and highlights only $hoveredLabel on hover',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final label in _optionLabels)
                      HoverableDialogOption(
                        key: ValueKey(label),
                        selected: false,
                        onTap: () {},
                        child: SizedBox(
                          width: 240,
                          child: Text(label),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );

        for (final label in _optionLabels) {
          final option = find.byKey(ValueKey(label));
          final mouseRegions = find.descendant(
            of: option,
            matching: find.byType(MouseRegion),
          );
          expect(mouseRegions, findsWidgets);
          expect(
            tester
                .widgetList<MouseRegion>(mouseRegions)
                .any((region) => region.cursor == SystemMouseCursors.click),
            isTrue,
            reason: '$label must use a hand cursor',
          );
        }

        Color backgroundColor(String label) {
          final background = find.descendant(
            of: find.byKey(ValueKey(label)),
            matching: find.byType(AnimatedContainer),
          );
          final decoration = tester
              .widget<AnimatedContainer>(background)
              .decoration! as BoxDecoration;
          return decoration.color ?? Colors.transparent;
        }

        for (final label in _optionLabels) {
          expect(
            backgroundColor(label),
            Colors.transparent,
            reason: '$label must not be highlighted before hovering',
          );
        }

        final target = find.byKey(ValueKey(hoveredLabel));
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: tester.getCenter(target));
        await mouse.moveTo(tester.getCenter(target));
        await tester.pump(const Duration(milliseconds: 120));

        for (final label in _optionLabels) {
          expect(
            backgroundColor(label) == Colors.transparent,
            label == hoveredLabel ? isFalse : isTrue,
            reason: label == hoveredLabel
                ? '$label must be highlighted while hovered'
                : '$label must remain unhighlighted while another option is hovered',
          );
        }

        await mouse.removePointer();
      },
    );
  }

  testWidgets('selected dialog option stays highlighted without hovering', (
    tester,
  ) async {
    const optionKey = ValueKey('selected-dialog-option');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: HoverableDialogOption(
              key: optionKey,
              selected: true,
              onTap: () {},
              child: const Text('Selected'),
            ),
          ),
        ),
      ),
    );

    final background = find.descendant(
      of: find.byKey(optionKey),
      matching: find.byType(AnimatedContainer),
    );
    final decoration = tester
        .widget<AnimatedContainer>(background)
        .decoration! as BoxDecoration;

    expect(decoration.color, isNot(Colors.transparent));
  });
}
