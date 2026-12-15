import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/settings_page.dart';
import 'package:notdev_vpn/ui/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _NavigationState extends AppState {
  @override
  List<String> readList(String path) => [];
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
  await tester.pumpAndSettle();
}

Future<void> _tapBack(WidgetTester tester) async {
  final buttonFinder = find.byWidgetPredicate(
    (widget) => widget is IconButton && widget.tooltip == 'Back',
  );
  final button = tester.widget<IconButton>(buttonFinder);
  expect(button.onPressed, isNotNull);
  button.onPressed!();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('moved settings follow the new navigation map', (tester) async {
    final state = _NavigationState();
    addTearDown(state.dispose);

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
      await _tapBack(tester);
      expect(find.text(title), findsOneWidget, reason: '$title did not return home');
    }

    // Xray Core has its own Worker VLESS, MASQUE and WARP cards.
    // GOOL belongs to Aether Core, not the Xray Core settings page.
    await _tapText(tester, 'Xray Core');
    for (final title in ['Worker VLESS', 'MASQUE', 'WARP']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('GOOL'), findsNothing);
    await _tapText(tester, 'Worker VLESS');
    expect(find.byTooltip('Back'), findsOneWidget);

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

    // Settings renders the sidebar ListView before the selected page ListView.
    // Use the last Scrollable so this always targets the page content, not the
    // independent navigation sidebar (the GOOL header itself is not a stable
    // scrollable anchor across the nested settings routes).
    final contentScrollable = find.byType(Scrollable).last;

    for (final title in [
      'NAT64 exit region',
      'Inner WireGuard peer (optional)',
      'GOOL gateway',
      'Automatically discovered and managed by Aether Core.',
    ]) {
      await tester.scrollUntilVisible(
        find.text(title),
        250,
        scrollable: contentScrollable,
      );
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Scan GOOL gateways'), findsNothing);

    await tester.drag(contentScrollable, const Offset(0, 1600));
    await tester.pumpAndSettle();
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
    expect(find.text('2.5.0'), findsOneWidget);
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
  });
}
