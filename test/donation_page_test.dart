import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/donation_page.dart';
import 'package:notdev_vpn/ui/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  testWidgets('Donation is the last About item and opens the page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('bpb/state'),
      (_) async => null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(
      const MethodChannel('bpb/state'), null,
    ));
    final state = AppState(executablePathForTesting: r'C:\\test\\NotDev-VPN.exe');
    await state.init(startLanTimer: false);
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.maybeOf(context)?.copyWith(disableAnimations: true) ?? const MediaQueryData(disableAnimations: true), child: child!),
          home: SettingsPage()),
      ),
    );
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Donation (NotDev)'),
      500,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Donation (NotDev)')).dy,
      greaterThan(tester.getTopLeft(find.text('Open Source License')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Original BPB Project Donation')).dy,
      greaterThan(tester.getTopLeft(find.text('Donation (NotDev)')).dy),
    );
    await tester.tap(find.text('Donation (NotDev)'));
    await tester.pumpAndSettle();
    expect(find.byType(DonationPage), findsOneWidget);
    expect(find.text('Tether - BEP20'), findsOneWidget);
    expect(find.text('Tether - TRC20'), findsOneWidget);
    expect(find.text('Tether - TON'), findsOneWidget);
  });

  testWidgets('unconfigured addresses disable their actions', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.maybeOf(context)?.copyWith(disableAnimations: true) ?? const MediaQueryData(disableAnimations: true), child: child!),
        home: DonationPage(
          bep20Address: null,
          trc20Address: null,
          tonAddress: null,
        ),
      ),
    );
    expect(find.text('Address not configured'), findsNWidgets(3));
    for (final network in ['BEP20', 'TRC20', 'TON']) {
      for (final tooltip in [
        'Copy $network address',
        network == 'BEP20' ? 'BEP-20 QR code' : '$network QR code',
      ]) {
        expect(
          tester
              .widget<IconButton>(
                find.byWidgetPredicate(
                  (widget) => widget is IconButton && widget.tooltip == tooltip,
                ),
              )
              .onPressed,
          isNull,
        );
      }
    }
  });

  testWidgets('copy and QR actions use their respective configured addresses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.maybeOf(context)?.copyWith(disableAnimations: true) ?? const MediaQueryData(disableAnimations: true), child: child!),
        home: DonationPage(
          bep20Address: 'test-bep20-address',
          trc20Address: 'test-trc20-address',
          tonAddress: 'test-ton-address',
        ),
      ),
    );

    for (final (network, address) in [
      ('BEP20', 'test-bep20-address'),
      ('TRC20', 'test-trc20-address'),
      ('TON', 'test-ton-address'),
    ]) {
      await tester.tap(find.byTooltip('Copy $network address'));
      await tester.pump();
      expect(copied, address);
      await tester.tap(find.byTooltip(network == 'BEP20' ? 'BEP-20 QR code' : '$network QR code'));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(address),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  for (final screenSize in [
    const Size(320, 700),
    const Size(400, 700),
    const Size(800, 400),
  ]) {
    testWidgets('QR is one-third of its previous responsive size at $screenSize', (
      tester,
    ) async {
      tester.view.physicalSize = screenSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(data: MediaQuery.maybeOf(context)?.copyWith(disableAnimations: true) ?? const MediaQueryData(disableAnimations: true), child: child!),
          home: DonationPage()));
      await tester.tap(find.byTooltip('BEP-20 QR code'));
      await tester.pumpAndSettle();

      final qr = find.byType(QrImageView);
      final content = find.ancestor(of: qr, matching: find.byType(Column)).first;
      final qrSize = tester.getSize(qr);
      expect(qrSize.width, qrSize.height);
      final expectedSize = ((screenSize.width - 128) / 3)
          .clamp(0.0, (screenSize.height - 250).clamp(0.0, double.infinity));
      expect(qrSize.width, closeTo(expectedSize, 0.01));
      expect(qrSize.width, lessThan(tester.getSize(content).width));
      expect(find.byType(Scrollable).last, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
