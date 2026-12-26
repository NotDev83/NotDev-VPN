import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/settings_page.dart';
import 'package:notdev_vpn/ui/prefs.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NavigationState extends AppState {
  _NavigationState({super.executablePathForTesting});
  @override
  List<String> readList(String path) => [];
}


/// Bounded settle: some settings pages contain forever-animating previews,
/// so pumpAndSettle can hang until the test timeout on Windows CI.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tapText(WidgetTester tester, String value, {int index = 0}) async {
  final target = find.text(value).at(index);
  final inkWellFinder = find.ancestor(
    of: target,
    matching: find.byType(InkWell),
  ).first;
  final inkWell = tester.widget<InkWell>(inkWellFinder);
  expect(inkWell.onTap, isNotNull, reason: '$value is not an interactive card or tab');
  inkWell.onTap!();
  await _settle(tester);
}

Future<void> _tapBack(WidgetTester tester) async {
  final buttonFinder = find.byWidgetPredicate(
    (widget) => widget is IconButton && widget.tooltip == 'Back',
  );
  final button = tester.widget<IconButton>(buttonFinder);
  expect(button.onPressed, isNotNull);
  button.onPressed!();
  await _settle(tester);
}

void main() {
  testWidgets('moved settings follow the new navigation map', (tester) async {
    // Desktop navigation map (Spoof SNI etc. are hidden on Android).
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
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
    final state = _NavigationState(
      executablePathForTesting: r'C:\NotDev\test\NotDev-VPN.exe',
    );
    // init() can hang on Windows CI in platform secure-storage reads;
    // prefs are ready before that point, so don't block navigation on it.
    await tester.runAsync(() async {
      try {
        await state
            .init(startLanTimer: false)
            .timeout(const Duration(seconds: 20));
      } catch (_) {
        // Continue with defaults; navigation is what this test covers.
      }
    });
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(1400, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.maybeOf(context)?.copyWith(disableAnimations: true) ?? const MediaQueryData(disableAnimations: true), child: child!),
          home: SettingsPage()),
      ),
    );

    // Existing Global options remain above the separate card of relocated settings.
    for (final title in [
      'Chain proxies',
      'Local DNS',
      'Anti Sanction DNS',
      'Fake DNS',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    for (final title in [
      'IPv6 connection',
      'Prefer IPv6',
      'Share over LAN',
      'VPN MTU',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    final chainProxyCard = find.ancestor(
      of: find.text('Chain proxies'),
      matching: find.byType(SettingsCard),
    ).first;
    final dnsCard = find.ancestor(
      of: find.text('Fake DNS'),
      matching: find.byType(SettingsCard),
    ).first;
    final networkCard = find.ancestor(
      of: find.text('VPN MTU'),
      matching: find.byType(SettingsCard),
    ).first;
    expect(
      tester.getTopLeft(chainProxyCard).dy,
      lessThan(tester.getTopLeft(dnsCard).dy),
      reason: 'Chain proxies must be the first Global card',
    );
    expect(
      tester.getTopLeft(dnsCard).dy,
      lessThan(tester.getTopLeft(networkCard).dy),
      reason: 'IPv6, LAN and MTU must be grouped in the third Global card',
    );

    // Connection is a root tab. Its landing page contains the five moved cards.
    await _tapText(tester, 'Connection');
    for (final title in ['Xray Core', 'Aether Core', 'SSH', 'Tor', 'Serverless']) {
      expect(find.text(title), findsOneWidget);
    }
    for (final title in [
      'IPv6 connection',
      'Prefer IPv6',
      'Share over LAN',
      'VPN MTU',
    ]) {
      expect(find.text(title), findsNothing);
    }

    // Direct Connection cards open their own settings page and return to home.
    for (final title in ['SSH', 'Tor', 'Serverless']) {
      await _tapText(tester, title);
      expect(find.byTooltip('Back'), findsOneWidget, reason: '$title did not open');
      if (title == 'SSH') {
        expect(find.text('SSH profile'), findsOneWidget);
        expect(find.text('Add Profile'), findsOneWidget);
        final back = tester.getRect(find.byTooltip('Back'));
        final selector = tester.getRect(find.text('SSH profile'));
        expect(
          selector.top,
          greaterThan(back.bottom),
          reason: 'The SSH profile selector must sit below the Back/title row.',
        );
      }
      await _tapBack(tester);
      expect(find.text(title), findsOneWidget, reason: '$title did not return home');
    }

    // Xray Core has its own Worker VLESS, MASQUE and WARP cards.
    // GOOL belongs to Aether Core, not the Xray Core settings page.
    await _tapText(tester, 'Xray Core');
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'images/icon/Patterniha.png',
      ),
      findsWidgets,
      reason: 'Xray Core settings must use the Patterniha icon asset.',
    );
    for (final title in ['Worker VLESS', 'MASQUE', 'WARP']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('GOOL'), findsNothing);
    await _tapText(tester, 'Worker VLESS');
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Spoof SNI'), findsOneWidget);
    expect(find.text('Spoof Method'), findsNothing);
    expect(find.text('Fake SNI'), findsNothing);
    expect(find.text('Connect'), findsNothing);
    await _tapText(tester, 'Spoof SNI');
    expect(find.byTooltip('Back'), findsOneWidget);
    for (final title in ['Spoof Method', 'Fake SNI', 'Connect']) {
      expect(find.text(title), findsOneWidget, reason: '$title must be in the Spoof SNI subpage');
    }
    await tester.tap(find.byTooltip('Back'));
    await _settle(tester);
    for (final title in ['TLS ECH', 'Clean IPs or domains', 'Scan clean IPs', 'Cloudflare accounts']) {
      expect(find.text(title), findsOneWidget, reason: '$title must remain in Worker VLESS');
      expect(find.ancestor(of: find.text(title), matching: find.byType(SettingsCard)), findsWidgets);
    }
    expect(find.text('Spoof Method'), findsNothing);
    expect(find.text('Worker Spoof'), findsNothing);
    expect(
      find.textContaining('Worker Spoof mode'),
      findsNothing,
      reason: 'Moved settings must not retain the old Worker Spoof wording.',
    );

    // Selecting the root Connection tab from a nested page resets to its home.
    await _tapText(tester, 'Connection');
    expect(find.text('Xray Core'), findsOneWidget);
    expect(find.text('Aether Core'), findsOneWidget);

    // Aether Core owns the MASQUE, WARP and GOOL settings sections.
    // GOOL is a section on this page (not a separate scanner or navigation route).
    await _tapText(tester, 'Aether Core');
    for (final title in ['MASQUE', 'WARP', 'GOOL']) {
      expect(find.text(title), findsOneWidget);
    }
    // Open the GOOL settings page before checking its lazy preferences.
    await _tapText(tester, 'GOOL');
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == 'images/icon/GOOL-Icon.png'),
      findsOneWidget,
      reason: 'The GOOL page header must use the dedicated GOOL icon asset.',
    );

    // The GOOL settings are children of the page's main ListView. Use
    // ensureVisible so Flutter resolves the actual ancestor scrollable for
    // each preference; do not guess which Scrollable is last in this nested
    // layout (the sidebar and nested preference widgets add their own ones).
    for (final title in [
      'NAT64 exit region',
      'Inner WireGuard peer (optional)',
      'GOOL gateway',
      'This section is controlled automatically by Aether Core.',
    ]) {
      final target = find.text(title);
      expect(target, findsOneWidget);
      // No ensureVisible: its scroll animation never settles on Windows CI
      // (forever-animating previews), hanging the test until timeout.
    }
    expect(find.text('Scan GOOL gateways'), findsNothing);
    await _tapBack(tester);
    expect(find.text('Aether Core'), findsOneWidget);
    await _tapText(tester, 'MASQUE');
    expect(find.byTooltip('Back'), findsOneWidget);
    await _tapBack(tester);
    expect(find.text('Connection'), findsOneWidget);
    expect(find.text('Aether Core'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == 'images/icon/Aether-Icon.png'),
      findsOneWidget,
    );

    // Browser Security is a root tab, separate from Connection.
    await _tapText(tester, 'About');
    expect(find.text('Version'), findsOneWidget);
    await _tapText(tester, 'Version');
    expect(find.text('2.5.5'), findsOneWidget);
    final xrayAboutRow = find.ancestor(
      of: find.text('Xray Core'),
      matching: find.byType(ListTile),
    ).first;
    expect(
      find.descendant(
        of: xrayAboutRow,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName ==
                  'images/icon/Patterniha.png',
        ),
      ),
      findsOneWidget,
      reason: 'About must use the same Patterniha icon as Xray Core settings.',
    );
    expect(find.text('GOOL · WireGuard over MASQUE'), findsNothing);
    final aetherRow = find.ancestor(
      of: find.text('Aether Core'),
      matching: find.byType(ListTile),
    ).first;
    expect(find.descendant(of: aetherRow, matching: find.text('NotDev Mod')), findsOneWidget);
    final aetherTitle = tester.widget<Row>(
      find.descendant(of: aetherRow, matching: find.byType(Row)).first,
    );
    expect(aetherTitle.children.first, isA<Expanded>());
    final modLabel = tester.widget<Text>(
      find.descendant(of: aetherRow, matching: find.text('NotDev Mod')).first,
    );
    expect(modLabel.style?.shadows, isNull);

    await _tapBack(tester);
    await _tapText(tester, 'Browser Security');
    expect(find.text('WebRTC Leak Protection'), findsOneWidget);
    expect(find.text('Browser Privacy'), findsOneWidget);
    expect(find.text('Xray Core'), findsNothing);
    expect(find.text('SSH'), findsNothing);

    // Re-selecting Appearance from one of its nested pages always returns to its root.
    // Use Theme Options / Typography here: the border preview intentionally animates forever.
    await _tapText(tester, 'Appearance');
    await _tapText(tester, 'Theme Options');
    expect(find.text('Theme mode'), findsOneWidget);
    await _tapText(tester, 'Appearance');
    expect(find.text('Theme Options'), findsOneWidget);
    expect(find.text('Font & Typography'), findsOneWidget);
    expect(find.text('Card Border Style'), findsOneWidget);

    await _tapText(tester, 'Font & Typography');
    await _tapText(tester, 'Connection');
    await _tapText(tester, 'Appearance');
    expect(find.text('Theme Options'), findsOneWidget);
    expect(find.text('Card Border Style'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  }, timeout: const Timeout(Duration(minutes: 3)));
}
