import 'dart:async';

import 'package:flutter/material.dart';

/// A lightweight notification that stays above every app section.
class AppToast {
  AppToast._();

  static OverlayEntry? _entry;
  static GlobalKey<_ToastOverlayState>? _stateKey;
  static Timer? _timer;

  static void showSnackBar(BuildContext context, SnackBar snackBar) {
    final message = _plainText(snackBar.content);
    if (message.isNotEmpty) show(context, message);
  }

  static String _plainText(Widget widget) {
    if (widget is Text) {
      return widget.data ?? widget.textSpan?.toPlainText() ?? '';
    }
    if (widget is Padding && widget.child != null) return _plainText(widget.child!);
    if (widget is Center && widget.child != null) return _plainText(widget.child!);
    if (widget is Align && widget.child != null) return _plainText(widget.child!);
    if (widget is Row) {
      return widget.children.map(_plainText).where((s) => s.isNotEmpty).join(' ');
    }
    if (widget is Column) {
      return widget.children.map(_plainText).where((s) => s.isNotEmpty).join(' ');
    }
    return '';
  }

  static void show(BuildContext context, String message) {
    if (!context.mounted || message.trim().isEmpty) return;
    _removeCurrent();

    final overlay = Overlay.of(context, rootOverlay: true);
    late final OverlayEntry entry;
    final key = GlobalKey<_ToastOverlayState>();
    entry = OverlayEntry(
      builder: (_) => _ToastOverlay(
        key: key,
        message: message,
        onDismiss: () {
          if (identical(_entry, entry)) _removeCurrent();
        },
      ),
    );
    _entry = entry;
    _stateKey = key;
    overlay.insert(entry);
    _timer = Timer(const Duration(seconds: 5), hide);
  }

  /// Starts the reverse slide/fade animation before removing the overlay.
  static void hide() {
    _timer?.cancel();
    _timer = null;
    final state = _stateKey?.currentState;
    if (state == null) {
      _removeCurrent();
    } else {
      state.dismiss();
    }
  }

  static void _removeCurrent() {
    _timer?.cancel();
    _timer = null;
    final entry = _entry;
    _entry = null;
    _stateKey = null;
    entry?.remove();
  }
}

class _ToastOverlay extends StatefulWidget {
  final String message;
  final VoidCallback onDismiss;

  const _ToastOverlay({
    required this.message,
    required this.onDismiss,
    super.key,
  });

  @override
  State<_ToastOverlay> createState() => _ToastOverlayState();
}

class _ToastOverlayState extends State<_ToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    reverseDuration: const Duration(milliseconds: 220),
  )..forward();

  bool _dismissing = false;

  Future<void> dismiss() async {
    if (_dismissing) return;
    _dismissing = true;
    await _controller.reverse();
    if (mounted) widget.onDismiss();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final motion = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return Positioned(
      top: 14,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Center(
          child: TapRegion(
            consumeOutsideTaps: false,
            onTapOutside: (_) => dismiss(),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -1.25),
                end: Offset.zero,
              ).animate(motion),
              child: FadeTransition(
                opacity: motion,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * (2 / 3),
                  ),
                  child: Material(
                    color: const Color(0xFF202329),
                    elevation: 10,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.lightbulb_rounded,
                            color: Color(0xFFFFD166),
                            size: 21,
                          ),
                          const SizedBox(width: 11),
                          Flexible(
                            child: Text(
                              widget.message,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white,
                                fontSize: 14.5,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
