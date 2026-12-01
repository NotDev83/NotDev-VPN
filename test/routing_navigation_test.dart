import 'package:bpb/state/app_state.dart';
import 'package:bpb/ui/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> openRoutingGroup(WidgetTester tester, String groupTitle) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      tester.view.reset();
      debugDefaultTargetPlatformOverride = null;
    });
    await tester.pumpWidget(
      AppScope(
        state: AppState(),
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Routing').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(groupTitle).first);
    await tester.pumpAndSettle();
  }

  testWidgets('Bypass rules render in the right content pane', (tester) async {
    await openRoutingGroup(tester, 'Bypass rules');
    expect(find.text('Country'), findsOneWidget);
    expect(find.text('BitTorrent'), findsOneWidget);
    expect(find.text('Domains'), findsOneWidget);
    expect(find.text('IPs or CIDRs'), findsOneWidget);
  });

  testWidgets('Sanction rules render in the right content pane', (tester) async {
    await openRoutingGroup(tester, 'Sanction rules');
    expect(find.text('ChatGPT'), findsOneWidget);
    expect(find.text('Google AIs'), findsOneWidget);
    expect(find.text('Domains'), findsOneWidget);
  });

  testWidgets('Block rules render in the right content pane', (tester) async {
    await openRoutingGroup(tester, 'Block rules');
    expect(find.text('Ads'), findsOneWidget);
    expect(find.text('Malware'), findsOneWidget);
    expect(find.text('Domains'), findsOneWidget);
  });
}
