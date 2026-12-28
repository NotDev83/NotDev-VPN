@TestOn('!windows')
library;

import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/settings_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _S extends AppState {
  _S({super.executablePathForTesting});
  @override
  List<String> readList(String path) => [];
}

void main() {
  testWidgets('android narrow settings all sections', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('bpb/state'),
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('bpb/state'),
        null,
      ),
    );
    final state = _S(
      executablePathForTesting: r'C:\NotDev\test\NotDev-VPN.exe',
    );
    await tester.runAsync(() async {
      try {
        await state
            .init(startLanTimer: false)
            .timeout(const Duration(seconds: 20));
      } catch (_) {}
    });
    addTearDown(state.dispose);
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    for (final title in [
      'Global',
      'Connection',
      'Browser Security',
      'Routing',
      'Statistics',
      'Import / Export',
      'Appearance',
      'About',
    ]) {
      final f = find.text(title);
      expect(f, findsWidgets, reason: '$title missing');
      await tester.ensureVisible(f.first);
      await tester.pump();
      await tester.tap(f.first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final e = tester.takeException();
      expect(e, isNull, reason: '$title crashed');
      // back via system
      final dynamic widgetsAppState = tester.state(find.byType(WidgetsApp));
      await widgetsAppState.didPopRoute();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
