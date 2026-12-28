import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../product.dart';
import '../services/updates.dart';
import '../state/app_state.dart';
import 'theme.dart';

String _formatUpdateSize(int? bytes) {
  if (bytes == null || bytes <= 0) return 'Unknown';
  final mb = bytes / (1024 * 1024);
  return mb >= 1024
      ? '${(mb / 1024).toStringAsFixed(2)} GB'
      : '${mb.toStringAsFixed(1)} MB';
}

Future<void> showUpdateAvailableDialog(
  BuildContext context,
  AppState state,
  AppUpdate update,
) async {
  final selectedUpdateType = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 54,
              padding: const EdgeInsets.only(left: 20, right: 10),
              decoration: BoxDecoration(
                color: Theme.of(dialogContext).colorScheme.surfaceContainerHighest.withValues(alpha: 0.62),
                border: Border(
                  bottom: BorderSide(
                    color: Theme.of(dialogContext).colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Image.asset('images/icon/NotDev-Icon-all.png', width: 26, height: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'NotDev VPN · Update Available',
                      style: Theme.of(dialogContext).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "There's an Update For NotDev VPN",
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          productVersionLabel(appVersion),
                          textAlign: TextAlign.center,
                          style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const Icon(Symbols.arrow_forward_rounded, size: 22),
                      Expanded(
                        child: Text(
                          productVersionLabel(isFirefoxProduct ? '${update.version} F' : update.version),
                          textAlign: TextAlign.center,
                          style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF16A36A),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (update.notes.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        update.notes,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.left,
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF16A36A),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: update.fullAvailable
                            ? () => Navigator.of(dialogContext).pop('full')
                            : null,
                        child: Text(
                          'Update · ${_formatUpdateSize(update.fullSize)}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: update.deltaAvailable
                              ? () => Navigator.of(dialogContext).pop('delta')
                              : null,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(text: 'Delta Update · '),
                                TextSpan(
                                  text: _formatUpdateSize(update.deltaSize),
                                  style: TextStyle(
                                    color: update.deltaAvailable ? null : Colors.red,
                                  ),
                                ),
                              ],
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A36A),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: update.fullAvailable
                              ? () => Navigator.of(dialogContext).pop('full')
                              : null,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(text: 'Full Update · '),
                                TextSpan(
                                  text: _formatUpdateSize(update.fullSize),
                                  style: TextStyle(
                                    color: update.fullAvailable ? null : Colors.red,
                                  ),
                                ),
                              ],
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  if (selectedUpdateType != null && context.mounted) {
    await showUpdateDownloadDialog(
      context,
      state,
      update,
      useDelta: selectedUpdateType == 'delta',
    );
  }
}

/// A non-modal root-overlay panel keeps the main application interactive during downloads.
Future<void> showUpdateDownloadDialog(
  BuildContext context,
  AppState state,
  AppUpdate update, {
  bool useDelta = true,
}) async {
  if (!state.updateDownloading) {
    final reused = await state.reuseDownloadedUpdate(useDelta: useDelta);
    if (reused) {
      if (context.mounted) await showUpdateInstallDialog(context, state);
      return;
    }
    if (!context.mounted) return;
    unawaited(
      state.downloadUpdate(update, useDelta: useDelta).then<void>(
        (_) {},
        onError: (Object _) {},
      ),
    );
  }

  final overlay = Overlay.of(context, rootOverlay: true);
  final result = Completer<bool>();
  late final OverlayEntry entry;
  void finish(bool install) {
    if (!result.isCompleted) result.complete(install);
  }

  entry = OverlayEntry(
    builder: (_) => _UpdateDownloadPanel(
      state: state,
      update: update,
      useDelta: useDelta,
      onInstall: () => finish(true),
      onClose: () => finish(false),
    ),
  );
  overlay.insert(entry);

  final install = await result.future;
  entry.remove();
  entry.dispose();
  if (install && context.mounted) {
    await showUpdateInstallDialog(context, state);
  }
}

class _UpdateDownloadPanel extends StatefulWidget {
  final AppState state;
  final AppUpdate update;
  final bool useDelta;
  final VoidCallback onInstall;
  final VoidCallback onClose;

  const _UpdateDownloadPanel({
    required this.state,
    required this.update,
    required this.useDelta,
    required this.onInstall,
    required this.onClose,
  });

  @override
  State<_UpdateDownloadPanel> createState() => _UpdateDownloadPanelState();
}

class _UpdateDownloadPanelState extends State<_UpdateDownloadPanel> {
  bool _minimized = false;

  ButtonStyle _glassButton(BuildContext context, {Color? accent}) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton.styleFrom(
      foregroundColor: accent ?? scheme.onSurface,
      backgroundColor: Colors.white.withValues(alpha: 0.055),
      side: BorderSide(color: (accent ?? scheme.outline).withValues(alpha: 0.42)),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      shape: roundedShape(12),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Positioned.fill(
      child: Stack(
        children: [
          if (!_minimized)
            Positioned.fill(
              child: Material(
                color: Colors.black.withValues(alpha: 0.34),
                child: ListenableBuilder(
            listenable: widget.state,
            builder: (context, _) {
              final state = widget.state;
              final progress = state.updateDownloadProgress;
              final complete = state.downloadedUpdatePath != null;
              final downloading = state.updateDownloading;
              final fraction = progress?.fraction;
              final percent = complete
                  ? '100%'
                  : fraction == null
                      ? '—'
                      : '${(fraction * 100).toStringAsFixed(0)}%';
              final received = _formatBytes(progress?.receivedBytes ?? 0);
              final total = progress?.totalBytes == null
                  ? '—'
                  : _formatBytes(progress!.totalBytes!);
              final speed = _formatBytes((progress?.bytesPerSecond ?? 0).round());
              final error = state.updateDownloadError;
              final title = Platform.isAndroid || Platform.isLinux || Platform.isMacOS
                  ? 'Downloading Update'
                  : widget.useDelta
                  ? 'Downloading Delta Update'
                  : 'Downloading Full Update';

              return Center(child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            scheme.surfaceContainerHigh.withValues(alpha: 0.96),
                            scheme.surface.withValues(alpha: 0.94),
                            scheme.surfaceContainerLow.withValues(alpha: 0.97),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.95), width: 1.1),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.42), blurRadius: 34, offset: const Offset(0, 18)),
                          BoxShadow(color: scheme.primary.withValues(alpha: 0.08), blurRadius: 28, spreadRadius: 1),
                        ],
                      ),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          height: 54,
                          padding: const EdgeInsets.only(left: 18, right: 10),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(alpha: 0.50),
                            border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7))),
                          ),
                          child: Row(children: [
                            Image.asset('images/icon/NotDev-Icon-all.png', width: 25, height: 25),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text('NotDev VPN · Update Manager',
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                            ),
                            IconButton(
                              tooltip: 'Minimize',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() => _minimized = true),
                              icon: const Icon(Icons.minimize_rounded, size: 19),
                            ),
                            if (!downloading)
                              IconButton(
                                tooltip: 'Close',
                                visualDensity: VisualDensity.compact,
                                onPressed: widget.onClose,
                                icon: const Icon(Icons.close_rounded, size: 19),
                              ),
                          ]),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [
                                Container(
                                  width: 48, height: 48,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF16A36A).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(15),
                                    border: Border.all(color: const Color(0xFF16A36A).withValues(alpha: 0.28)),
                                  ),
                                  child: Icon(
                                    complete ? Icons.verified_rounded : Icons.downloading_rounded,
                                    color: const Color(0xFF27BD83), size: 27,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      complete ? 'Update package is ready' : title,
                                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      complete ? 'The package has been downloaded and verified.' : 'Downloading securely · ${widget.update.version}',
                                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                    ),
                                  ],
                                )),
                                Text(percent, style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF27BD83),
                                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                                )),
                              ]),
                              const SizedBox(height: 22),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: LinearProgressIndicator(
                                  value: complete ? 1 : fraction,
                                  minHeight: 11,
                                  backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.9),
                                  valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF27BD83)),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                Text('$received / $total', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                                Text('$speed/s', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                              ]),
                              if (error != null) ...[
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: scheme.error.withValues(alpha: 0.30)),
                                  ),
                                  child: Text(error, style: TextStyle(color: scheme.error)),
                                ),
                              ],
                              if (complete) ...[
                                const SizedBox(height: 14),
                                Text('Your update is ready to install. You can install it now or later.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                              ],
                              const SizedBox(height: 22),
                              Row(
                                children: [
                                  if (downloading) ...[
                                    OutlinedButton.icon(
                                      style: _glassButton(context, accent: scheme.primary),
                                      onPressed: state.updateDownloadPaused
                                          ? state.resumeUpdateDownload
                                          : state.pauseUpdateDownload,
                                      icon: Icon(state.updateDownloadPaused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18),
                                      label: Text(state.updateDownloadPaused ? 'Resume' : 'Pause'),
                                    ),
                                    const SizedBox(width: 9),
                                    OutlinedButton.icon(
                                      style: _glassButton(context, accent: scheme.error),
                                      onPressed: () async {
                                        await state.cancelUpdateDownload();
                                        widget.onClose();
                                      },
                                      icon: const Icon(Icons.close_rounded, size: 17),
                                      label: const Text('Cancel'),
                                    ),
                                  ] else if (error != null) ...[
                                    OutlinedButton(
                                      style: _glassButton(context),
                                      onPressed: widget.onClose,
                                      child: const Text('Close'),
                                    ),
                                    const SizedBox(width: 9),
                                    FilledButton.icon(
                                      onPressed: () => unawaited(state.downloadUpdate(widget.update, useDelta: widget.useDelta).then<void>((_) {}, onError: (Object _) {})),
                                      icon: const Icon(Icons.refresh_rounded, size: 18),
                                      label: const Text('Retry'),
                                    ),
                                  ] else if (complete) ...[
                                    OutlinedButton(
                                      style: _glassButton(context),
                                      onPressed: widget.onClose,
                                      child: const Text('Later'),
                                    ),
                                  ],
                                  const Spacer(),
                                  if (complete)
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFF16A36A),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                                        shape: roundedShape(12),
                                      ),
                                      onPressed: widget.onInstall,
                                      icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                                      label: const Text('Install Update'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ));
                },
              ),
            ),
          ),
      if (_minimized)
        ListenableBuilder(
          listenable: widget.state,
          builder: (context, _) {
            final state = widget.state;
            final complete = state.downloadedUpdatePath != null;
            final fraction = state.updateDownloadProgress?.fraction;
            final percent = complete
                ? '100%'
                : fraction == null
                    ? '—'
                    : '${(fraction * 100).toStringAsFixed(0)}%';
            final error = state.updateDownloadError;
            return Align(
              alignment: Alignment.bottomRight,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(right: 18, bottom: 18),
                  child: Material(
                    color: scheme.surface.withValues(alpha: 0.96),
                    elevation: 18,
                    shape: roundedShape(18, side: BorderSide(color: scheme.outlineVariant)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => setState(() => _minimized = false),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.downloading_rounded, color: Color(0xFF31C48D)),
                          const SizedBox(width: 10),
                          Text(
                            complete ? 'Update ready' : error != null ? 'Download interrupted' : 'Update · $percent',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 12),
                          const Icon(Icons.expand_more_rounded),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    ),
  );
  }
}

Future<void> showUpdateInstallDialog(BuildContext context, AppState state) async {
  var installing = false;
  String? error;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Ready to Install'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'To continue with the update, NotDev VPN must disconnect and close. '
              'Your settings and saved app data will be preserved.',
            ),
            const SizedBox(height: 12),
            const Text('After you click Continue, the app hands control to the independent updater.'),
            if (installing) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('Closing NotDev VPN and handing off the update…'),
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: installing ? null : () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A36A),
              foregroundColor: Colors.white,
            ),
            onPressed: installing
                ? null
                : () async {
                    setDialogState(() {
                      installing = true;
                      error = null;
                    });
                    try {
                      await state.installDownloadedUpdate();
                    } catch (e) {
                      setDialogState(() {
                        installing = false;
                        error = e.toString();
                      });
                    }
                  },
            child: const Text('Continue'),
          ),
        ],
      ),
    ),
  );
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
