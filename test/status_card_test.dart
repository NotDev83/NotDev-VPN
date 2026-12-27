import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/ui/status_card.dart';
import 'package:notdev_vpn/services/vpn_channel.dart';
import 'package:notdev_vpn/services/my_ip.dart';
import 'package:notdev_vpn/models/settings.dart';
import 'package:notdev_vpn/ui/flag_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('network recheck keeps the home status clean', (tester) async {
    final state = AppState()
      ..status = VpnStatus.connecting
      ..connectedAt = DateTime.now()
      ..exitDetail = 'Checking internet connection…';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );
    expect(find.text('CONNECTING'), findsOneWidget);
    expect(find.text('Checking internet connection…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('disconnecting has its own status label', (tester) async {
    final state = AppState()..status = VpnStatus.disconnecting;
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );

    expect(find.text('DISCONNECTING'), findsOneWidget);
    expect(find.text('CONNECTING'), findsNothing);
    expect(find.text('Stopping connection…'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('connecting remains cancellable without showing log details', (
    tester,
  ) async {
    final state = AppState()
      ..status = VpnStatus.connecting
      ..exitDetail = 'Failed · Retrying…';
    const channel = MethodChannel('notdev/core');
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );

    expect(find.text('CONNECTING'), findsOneWidget);
    expect(find.text('Failed · Retrying…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == 'Disconnect',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(InkWell).first);
    await tester.pump();
    expect(calls, ['stop']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('connect button is centered above the connection status', (tester) async {
    await tester.pumpWidget(
      AppScope(
        state: AppState(),
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );

    final card = tester.getRect(find.byType(Card).first);
    final button = tester.getRect(find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == 'Connect',
    ));
    final status = tester.getRect(find.text('DISCONNECTED'));
    expect((button.center.dx - card.center.dx).abs(), lessThan(1));
    expect(status.top, greaterThanOrEqualTo(button.bottom));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('disconnected ping displays only a dash', (tester) async {
    final state = AppState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );

    expect(find.text('Timeout'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName == 'images/icon/Warning.png',
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ping thresholds use green, orange, and red states', (
    tester,
  ) async {
    const samples = [
      (499, Color(0xFF39FF75)),
      (500, Color(0xFFFFA726)),
      (1500, Color(0xFFFFA726)),
      (1501, Color(0xFFFF4D5A)),
    ];
    for (final (ping, expectedColor) in samples) {
      final state = AppState()
        ..status = VpnStatus.connected
        ..pingMs = ping;
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: const MaterialApp(home: Scaffold(body: StatusCard())),
        ),
      );
      final value = tester.widget<Text>(find.text('$ping ms'));
      expect(value.style?.color, expectedColor, reason: '$ping ms');
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    }
  });

  testWidgets('disconnected status keeps public IP and ISP visible', (
    tester,
  ) async {
    final state = AppState()
      ..myIps = MyIps(
        local: (
          ip: '203.0.113.24',
          country: 'BE',
          isp: 'Example Fiber',
        ),
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );

    expect(find.text('203.0.113.24'), findsOneWidget);
    expect(find.text('Example Fiber'), findsOneWidget);
    expect(find.text('ISP'), findsOneWidget);
    expect(find.text('Duration'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('connected status shows the exit ISP with the exit IP', (tester) async {
    const localIp = '192.0.2.10';
    const exitIp = '198.51.100.20';
    final state = AppState()
      ..status = VpnStatus.connected
      ..myIps = MyIps(
        local: (ip: localIp, country: 'DE', isp: 'Local Fiber ISP'),
        other: (ip: exitIp, country: 'US', isp: 'Exit Hosting ISP'),
      );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );

    expect(find.text(exitIp), findsOneWidget);
    expect(find.text('Exit Hosting ISP'), findsOneWidget);
    expect(find.text('Local Fiber ISP'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('connection mode selector fills only the selected segment', (tester) async {
    final state = AppState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: const Scaffold(body: StatusCard()),
        ),
      ),
    );

    final selector = tester.widget<SegmentedButton<AppMode>>(
      find.byType(SegmentedButton<AppMode>),
    );
    final scheme = Theme.of(tester.element(find.byType(SegmentedButton<AppMode>))).colorScheme;
    expect(
      selector.style!.side!.resolve({}),
      BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.78),
        width: 1,
      ),
    );
    // Selected segment is neutral grey, never the theme/status colour;
    // unselected segments are opaque dark so the status glow behind the
    // selector cannot show through as a coloured fill.
    expect(
      selector.style!.backgroundColor!.resolve({WidgetState.selected}),
      Color.lerp(scheme.surfaceContainerHighest, Colors.white, 0.28),
    );
    expect(
      selector.style!.backgroundColor!.resolve({}),
      scheme.surfaceContainerLowest.withValues(alpha: 0.85),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('long public IP keeps its country flag visible beside the IP', (tester) async {
    const ip = '2606:4700:4700:0000:0000:0000:0000:1111';
    final state = AppState()
      ..status = VpnStatus.connected
      ..myIps = MyIps(other: (ip: ip, country: 'US', isp: null));
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: Scaffold(body: StatusCard())),
      ),
    );
    expect(find.text(ip), findsNothing);
    final shortenedIp = find.byWidgetPredicate(
      (widget) => widget is Text &&
          widget.data != null &&
          widget.data!.startsWith('2606:4700') &&
          widget.data!.endsWith('...'),
    );
    expect(shortenedIp, findsOneWidget);
    expect(find.byType(CountryFlagImage), findsOneWidget);
    final ipRect = tester.getRect(shortenedIp);
    final flagRect = tester.getRect(find.byType(CountryFlagImage));
    expect(flagRect.left - ipRect.right, closeTo(8, 0.1));
    final cardRect = tester.getRect(find.byType(Card).first);
    expect(flagRect.right, lessThanOrEqualTo(cardRect.right));
    await tester.pumpWidget(const SizedBox.shrink());
  });



}
