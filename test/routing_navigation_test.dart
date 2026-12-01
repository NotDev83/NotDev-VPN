import 'package:bpb/state/app_state.dart';
import 'package:bpb/ui/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _RoutingTestState extends AppState {
  @override
  DateTime? get geoAssetsUpdatedAt => null;
}

void main() {
  Future<void> openRoutingGroup(WidgetTester tester, String groupTitle) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      tester.view.reset();
      debugDefaultTargetPlatformOverride = null;
    });

    final state = _RoutingTestState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Routing').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(groupTitle).first);
    await tester.pump(const Duration(milliseconds: 400));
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
