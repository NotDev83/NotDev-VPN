import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/setup_wizard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpWizard(WidgetTester tester) async {
    // Widget tests default to Android; the wizard has Android-only layout
    // changes, so pin Windows to test the desktop wizard behavior.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        state: AppState(),
        child: const MaterialApp(home: SetupWizard()),
      ),
    );
  }

  testWidgets('welcome step places the primary action below the sign-up link', (
    tester,
  ) async {
    await pumpWizard(tester);
    expect(find.text('Welcome'), findsOneWidget);
    expect(
      find.text(
        'Already have a Cloudflare account? Just tap the button below.',
      ),
      findsOneWidget,
    );
    expect(find.text('New here? Create a free account'), findsOneWidget);
    expect(find.text("LET'S GET STARTED"), findsOneWidget);
    final newHere = tester.getCenter(
      find.text('New here? Create a free account'),
    );
    final start = tester.getCenter(find.text("LET'S GET STARTED"));
    expect(start.dy, greaterThan(newHere.dy));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('sign-up path remains reachable and Back returns to welcome', (
    tester,
  ) async {
    await pumpWizard(tester);
    await tester.tap(find.text('New here? Create a free account'));
    await tester.pumpAndSettle();
    expect(find.text('Create your Cloudflare account'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to NotDev VPN'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('token step displays the privacy notice and validation', (
    tester,
  ) async {
    await pumpWizard(tester);
    await tester.tap(find.text("LET'S GET STARTED"));
    await tester.pumpAndSettle();
    expect(find.text('Token'), findsOneWidget);
    expect(find.text('Grab your token'), findsOneWidget);
    expect(find.text('Stored only on this device.'), findsOneWidget);
    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    expect(find.text('Paste your API token first'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
