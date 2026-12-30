import 'dart:async';

import 'package:flutter/material.dart';

import 'state/app_state.dart';
import 'ui/home_page.dart';
import 'ui/setup_wizard.dart';
import 'ui/theme.dart';
import 'ui/tv.dart';
import 'services/windows_lifecycle.dart';
import 'product.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Android TV detection before the first frame, so remote focus/back
  // behaviour is right from the start. No-op off Android.
  await TvMode.load();
  TvMode.installBackHandler(_navigatorKey);
  final state = AppState();
  await state.init(cleanStart: args.contains('--notdev-clean-start'));
  await WindowsLifecycle.initialize(_navigatorKey, state);
  runApp(NotDevApp(state: state));
  if (args.contains('--notdev-elevated-tun')) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Let the unelevated copy and its core process exit before binding port 10880 again.
      unawaited(
        Future<void>.delayed(const Duration(seconds: 2), state.connect),
      );
    });
  }
}

class NotDevApp extends StatelessWidget {
  final AppState state;
  const NotDevApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      // Rebuilds when the theme or global text scale changes in Settings.
      child: ListenableBuilder(
        listenable: Listenable.merge([
          state.themeColor,
          state.themeMode,
          state.fontScale,
          state.fontFamily,
          state.uiScalePercent,
        ]),
        builder: (context, _) => MaterialApp(
          navigatorKey: _navigatorKey,
          title: appProductName,
          debugShowCheckedModeBanner: false,
          // Android can draw the app into the navigation bar area (notably with
          // gesture navigation). Keep every route's content above that inset.
          builder: (context, child) {
            // UI Scale (Appearance): lay the whole app out at 1/scale of
            // the window and paint it scaled up, so every element grows,
            // not only text. 100% is the unscaled layout.
            final scale = state.uiScalePercent.value / 100;
            final mq = MediaQuery.of(context);
            final scaledSize = Size(
              mq.size.width / scale,
              mq.size.height / scale,
            );
            EdgeInsets divide(EdgeInsets e) => EdgeInsets.fromLTRB(
              e.left / scale,
              e.top / scale,
              e.right / scale,
              e.bottom / scale,
            );
            return MediaQuery(
              data: mq.copyWith(
                size: scaledSize,
                devicePixelRatio: mq.devicePixelRatio * scale,
                padding: divide(mq.padding),
                viewPadding: divide(mq.viewPadding),
                viewInsets: divide(mq.viewInsets),
                systemGestureInsets: divide(mq.systemGestureInsets),
                textScaler: TextScaler.linear(state.fontScale.value),
              ),
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: scaledSize.width,
                  height: scaledSize.height,
                  child: SafeArea(
                    top: false,
                    // On a TV: D-pad shortcuts, visible focus ring, dialogs
                    // above the TV keyboard. Inert on phone/Windows.
                    child: TvRemoteShell(
                      onBack: () => TvMode.handleBack(_navigatorKey),
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            );
          },
          theme: buildTheme(
            Brightness.light,
            state.themeColor.value,
            fontFamily: state.fontFamily.value,
          ),
          darkTheme: buildTheme(
            Brightness.dark,
            state.themeColor.value,
            fontFamily: state.fontFamily.value,
          ),
          scrollBehavior: const ConnectionMenuScrollBehavior(),
          themeMode: state.themeMode.value,
          home: const _Root(),
        ),
      ),
    );
  }
}

/// The setup wizard until a VPN worker is set up, then the home page.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final needsSetup = AppScope.of(context).needsSetup;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: needsSetup
          ? const SetupWizard(key: ValueKey('setup'))
          : const HomePage(key: ValueKey('home')),
    );
  }
}
