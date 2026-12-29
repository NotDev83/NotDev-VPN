import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notdev_vpn/ui/chip_menu.dart';
import 'package:notdev_vpn/ui/tv.dart';

void main() {
  setUp(() {
    TvMode.debugOverride = true;
    TvBackHandlers.clear();
  });
  tearDown(() {
    TvMode.debugOverride = null;
    TvBackHandlers.clear();
  });

  Widget app(Widget home, GlobalKey<NavigatorState> nav) => MaterialApp(
    navigatorKey: nav,
    builder: (context, child) => TvRemoteShell(
      onBack: () => TvMode.handleBack(nav),
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  );

  testWidgets('TV: D-pad moves focus and ring is visible', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Column(
            children: [
              FilledButton(
                autofocus: true,
                onPressed: () {},
                child: const Text('Connect'),
              ),
              FilledButton(onPressed: () {}, child: const Text('Settings')),
            ],
          ),
        ),
        nav,
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-focus-ring')), findsOneWidget);
    final firstRect = FocusManager.instance.primaryFocus!.rect;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final secondRect = FocusManager.instance.primaryFocus!.rect;
    expect(secondRect.top, greaterThan(firstRect.top));
  });

  testWidgets('TV: OK/Enter activates the focused control', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    var pressed = 0;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: FilledButton(
            autofocus: true,
            onPressed: () => pressed++,
            child: const Text('Connect'),
          ),
        ),
        nav,
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(pressed, 2);
  });

  testWidgets('TV: Back closes dropdown first, then steps back a page', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    String selected = 'Worker';
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: StatefulBuilder(
                      builder: (context, setState) => ChipMenu<String>(
                        values: const ['Worker', 'WARP', 'Chain proxy'],
                        selected: selected,
                        label: (v) => v,
                        onSelected: (v) => setState(() => selected = v),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
        nav,
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // Open the dropdown with the remote.
    await tester.tap(find.text('Worker'));
    await tester.pumpAndSettle();
    expect(find.text('Chain proxy'), findsOneWidget);
    // Back: dropdown closes, page stays.
    expect(await TvMode.handleBack(nav), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Chain proxy'), findsNothing);
    expect(find.text('Worker'), findsOneWidget);
    // Back again: previous page.
    expect(await TvMode.handleBack(nav), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    // Back at root: not handled in-app (Android standard behaviour).
    expect(await TvMode.handleBack(nav), isFalse);
  });

  testWidgets('TV: Back closes a dialog before the page', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              autofocus: true,
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AlertDialog(title: Text('Sign in')),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
        nav,
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    // Dialog is lifted above where the TV keyboard would be.
    final dialogTop = tester.getTopLeft(find.byType(AlertDialog)).dy;
    expect(dialogTop, lessThan(100));
    expect(await TvMode.handleBack(nav), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('TV: up/down leave a text field instead of trapping', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    final fieldFocus = FocusNode();
    addTearDown(fieldFocus.dispose);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Column(
            children: [
              FilledButton(onPressed: () {}, child: const Text('Above')),
              TextField(focusNode: fieldFocus),
              FilledButton(onPressed: () {}, child: const Text('Below')),
            ],
          ),
        ),
        nav,
      ),
    );
    await tester.pump();
    fieldFocus.requestFocus();
    await tester.pump();
    expect(fieldFocus.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(fieldFocus.hasFocus, isFalse);
  });

  testWidgets('off TV: shell is inert, no ring', (tester) async {
    TvMode.debugOverride = false;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      app(
        Scaffold(
          body: FilledButton(
            autofocus: true,
            onPressed: () {},
            child: const Text('Connect'),
          ),
        ),
        nav,
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-focus-ring')), findsNothing);
  });
}
