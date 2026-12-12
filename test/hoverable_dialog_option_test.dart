import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/ui/prefs.dart';

void main() {
  testWidgets('dialog option uses a click cursor and highlights on hover', (
    tester,
  ) async {
    var tapped = false;
    const optionKey = ValueKey('hoverable-dialog-option');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: HoverableDialogOption(
              key: optionKey,
              selected: false,
              onTap: () => tapped = true,
              child: const Text('Firefox VPN'),
            ),
          ),
        ),
      ),
    );

    final option = find.byKey(optionKey);
    final mouseRegion = find.descendant(
      of: option,
      matching: find.byType(MouseRegion),
    );
    expect(mouseRegion, findsWidgets);
    expect(
      tester
          .widgetList<MouseRegion>(mouseRegion)
          .any((region) => region.cursor == SystemMouseCursors.click),
      isTrue,
    );

    final background = find.descendant(
      of: option,
      matching: find.byType(AnimatedContainer),
    );
    BoxDecoration decoration() => tester
        .widget<AnimatedContainer>(background)
        .decoration! as BoxDecoration;

    expect(decoration().color, Colors.transparent);

    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await mouse.addPointer(location: tester.getCenter(option));
    await mouse.moveTo(tester.getCenter(option));
    await tester.pump(const Duration(milliseconds: 120));

    expect(decoration().color, isNot(Colors.transparent));

    await tester.tap(find.text('Firefox VPN'));
    expect(tapped, isTrue);
  });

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
