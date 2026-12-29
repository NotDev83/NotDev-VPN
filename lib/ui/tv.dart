import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Android TV (leanback) support, modelled on Arman VPN's behaviour: the
/// same APK runs on phones and TVs, the app asks Android at startup whether
/// it is on a television, and only then do the remote-control behaviours
/// below switch on. On a phone (and on Windows, which never loads this)
/// everything here is inert.
class TvMode {
  TvMode._();

  static bool _isTv = false;

  /// Test seam: forces TV mode on/off regardless of the platform channel.
  @visibleForTesting
  static bool? debugOverride;

  static bool get isTv => debugOverride ?? _isTv;

  /// True only on an Android television — the gate for every TV behaviour.
  static bool get enabled =>
      !kIsWeb &&
      (debugOverride != null ||
          defaultTargetPlatform == TargetPlatform.android) &&
      isTv;

  static const _channel = MethodChannel('notdev/core');

  /// Ask Android whether this is a TV. Called once before runApp; a missing
  /// channel (desktop, tests) simply leaves TV mode off.
  static Future<void> load() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      _isTv = await _channel.invokeMethod<bool>('isTv') ?? false;
    } catch (_) {
      _isTv = false;
    }
  }

  /// Remote Back handling. On a TV, Android sends Back to the activity,
  /// which forwards it here instead of letting it pop a route directly:
  /// an open dropdown/panel (an overlay, not a route) must close first,
  /// then the top route steps back (dialog, settings subpage, wizard step
  /// — their PopScopes decide), and only at the root does Back fall
  /// through to Android's standard behaviour (app to background).
  /// Returns true when the press was handled in-app.
  static Future<bool> handleBack(GlobalKey<NavigatorState> navigatorKey) async {
    if (TvBackHandlers.handle()) return true;
    final navigator = navigatorKey.currentState;
    if (navigator == null) return false;
    return navigator.maybePop();
  }

  /// Wire the activity's Back forwarding to [handleBack]. TV only; the
  /// phone's Back button keeps its normal Flutter path untouched.
  static void installBackHandler(GlobalKey<NavigatorState> navigatorKey) {
    if (!enabled) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'tvBack') return handleBack(navigatorKey);
      return null;
    });
  }
}

/// Stack of "close me first" handlers for overlays that are not routes
/// (the Connections panel, ChipMenu dropdowns). The most recently opened
/// overlay closes first when the remote's Back is pressed.
class TvBackHandlers {
  TvBackHandlers._();

  static final List<bool Function()> _handlers = [];

  static void register(bool Function() handler) => _handlers.add(handler);

  static void unregister(bool Function() handler) => _handlers.remove(handler);

  /// Close the topmost overlay, if any. True when one was closed.
  static bool handle() {
    while (_handlers.isNotEmpty) {
      if (_handlers.last()) return true;
      _handlers.removeLast();
    }
    return false;
  }

  @visibleForTesting
  static void clear() => _handlers.clear();
}

/// D-pad shortcuts for a TV remote. Up/down must also leave a text field
/// (Flutter otherwise keeps them for the cursor and the remote is trapped);
/// left/right still move the text cursor, as in Arman VPN.
const Map<ShortcutActivator, Intent> tvRemoteShortcuts = {
  SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
    TraversalDirection.up,
    ignoreTextFields: false,
  ),
  SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
    TraversalDirection.down,
    ignoreTextFields: false,
  ),
  SingleActivator(LogicalKeyboardKey.arrowLeft): DirectionalFocusIntent(
    TraversalDirection.left,
  ),
  SingleActivator(LogicalKeyboardKey.arrowRight): DirectionalFocusIntent(
    TraversalDirection.right,
  ),
};

/// Wraps the whole app on a TV: remote shortcuts, a clearly visible focus
/// ring, and dialogs lifted to the top of the screen so the TV keyboard
/// (which covers the lower half) does not hide them. Off a TV the child is
/// returned untouched.
class TvRemoteShell extends StatelessWidget {
  final Widget child;

  /// Escape / goBack keys (some remotes and keyboards send these instead
  /// of Android's Back) take the same one-step-back path.
  final VoidCallback? onBack;
  const TvRemoteShell({super.key, required this.child, this.onBack});

  @override
  Widget build(BuildContext context) {
    if (!TvMode.enabled) return child;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        dialogTheme: theme.dialogTheme.copyWith(
          alignment: Alignment.topCenter,
          insetPadding: const EdgeInsets.fromLTRB(40, 24, 40, 24),
        ),
      ),
      child: Shortcuts(
        shortcuts: tvRemoteShortcuts,
        child: CallbackShortcuts(
          bindings: {
            if (onBack != null) ...{
              const SingleActivator(LogicalKeyboardKey.escape): onBack!,
              const SingleActivator(LogicalKeyboardKey.goBack): onBack!,
              const SingleActivator(LogicalKeyboardKey.browserBack): onBack!,
            },
          },
          child: TvFocusRing(child: child),
        ),
      ),
    );
  }
}

/// A bright ring around the control the remote currently has selected.
/// Material's own focus shade is too faint to see across a room. Shown from
/// the start on a TV; a touch hides it until the next remote key.
class TvFocusRing extends StatefulWidget {
  final Widget child;
  const TvFocusRing({super.key, required this.child});

  @override
  State<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<TvFocusRing> {
  static final _remoteKeys = {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.tab,
  };

  bool _visible = true;
  Rect? _lastRect;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addListener(_focusMoved);
    // The focused control can move/resize without focus changing (scroll,
    // page slide, a button changing label): follow it after each frame.
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      if (!mounted || !_visible) return;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_visible) return;
        if (_ringRect(context.size) != _lastRect) setState(() {});
      });
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    FocusManager.instance.removeListener(_focusMoved);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        _remoteKeys.contains(event.logicalKey) &&
        !_visible &&
        mounted) {
      setState(() => _visible = true);
    }
    return false;
  }

  void _focusMoved() {
    if (_visible && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        if (_visible) setState(() => _visible = false);
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (_) {
          _focusMoved();
          return false;
        },
        child: Stack(
          children: [
            widget.child,
            if (_visible)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    key: const ValueKey('tv-focus-ring'),
                    painter: _TvRingPainter(
                      Theme.of(context).colorScheme.primary,
                      onDrawn: (rect) => _lastRect = rect,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The ring's rectangle on a screen of [size], or null when nothing (or only
/// a whole-page scope) has focus.
Rect? _ringRect(Size? size) {
  final node = FocusManager.instance.primaryFocus;
  if (size == null ||
      node == null ||
      node is FocusScopeNode ||
      node.context == null) {
    return null;
  }
  final rect = node.rect.inflate(4).intersect((Offset.zero & size).deflate(2));
  return rect.isEmpty ? null : rect;
}

class _TvRingPainter extends CustomPainter {
  final Color color;
  final ValueChanged<Rect?> onDrawn;
  const _TvRingPainter(this.color, {required this.onDrawn});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = _ringRect(size);
    onDrawn(rect);
    if (rect == null) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = color;
    final round = (rect.width - rect.height).abs() < 6;
    final radius = round ? rect.shortestSide / 2 : 14.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TvRingPainter old) => true;
}
