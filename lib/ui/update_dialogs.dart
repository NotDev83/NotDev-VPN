import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../product.dart';
import '../services/updates.dart';
import '../state/app_state.dart';

Future<void> showUpdateAvailableDialog(
  BuildContext context,
  AppState state,
  AppUpdate update,
) async {
  final selectedUpdateType = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 24, 26, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset('images/icon/NotDev-Icon.png', width: 34, height: 34),
                  const SizedBox(width: 11),
                  Text(
                    'Update Available',
                    style: Theme.of(dialogContext).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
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
                      style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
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
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: update.deltaAvailable
                          ? () => Navigator.of(dialogContext).pop('delta')
                          : null,
                      child: const Text('Delta Update'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A36A),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => Navigator.of(dialogContext).pop('full'),
                      child: const Text('Full Update'),
                    ),
                  ),
                ],
              ),
              if (!update.deltaAvailable) ...[
                const SizedBox(height: 8),
                const Text(
                  'Delta Update is not available for this installed version.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
              ],
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Not Now'),
              ),
            ],
          ),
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
  if (!state.updateDownloading && state.downloadedUpdatePath == null) {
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

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: SafeArea(
        child: Center(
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
            final title = widget.useDelta ? 'Downloading Delta Update' : 'Downloading Full Update';

            if (_minimized) {
              return Material(
                elevation: 12,
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(28),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => setState(() => _minimized = false),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          complete ? Icons.check_circle_rounded : Icons.download_rounded,
                          color: complete
                              ? const Color(0xFF16A36A)
                              : Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 9),
                        Text(
                          complete
                              ? 'Update ready'
                              : error != null
                                  ? 'Download interrupted'
                                  : 'Update · $percent',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.expand_less_rounded, size: 20),
                      ],
                    ),
                  ),
                ),
              );
            }

            return ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: Material(
                elevation: 16,
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            complete ? Icons.check_circle_rounded : Icons.download_rounded,
                            color: complete
                                ? const Color(0xFF16A36A)
                                : Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              complete ? 'Update Ready' : title,
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ),
                          if (!downloading)
                            IconButton(
                              tooltip: 'Close',
                              visualDensity: VisualDensity.compact,
                              onPressed: widget.onClose,
                              icon: const Icon(Icons.close_rounded),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(
                          value: complete ? 1 : fraction,
                          minHeight: 10,
                          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                          valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF16A34A)),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(percent, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('$received / $total'),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text('Download speed: $speed/s'),
                      if (error != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          error,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ],
                      if (complete) ...[
                        const SizedBox(height: 10),
                        const Text('Download complete. The verified update package is ready.'),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (downloading) ...[
                            TextButton(
                              onPressed: state.updateDownloadPaused
                                  ? state.resumeUpdateDownload
                                  : state.pauseUpdateDownload,
                              child: Text(state.updateDownloadPaused ? 'Resume' : 'Pause'),
                            ),
                            TextButton(
                              onPressed: () async {
                                await state.cancelUpdateDownload();
                                widget.onClose();
                              },
                              child: const Text('Cancel'),
                            ),
                          ] else if (error != null) ...[
                            TextButton(
                              onPressed: widget.onClose,
                              child: const Text('Close'),
                            ),
                            FilledButton(
                              onPressed: () => unawaited(
                                state.downloadUpdate(widget.update, useDelta: widget.useDelta).then<void>(
                                  (_) {},
                                  onError: (Object _) {},
                                ),
                              ),
                              child: const Text('Retry'),
                            ),
                          ] else if (complete) ...[
                            TextButton(
                              onPressed: widget.onClose,
                              child: const Text('Later'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF16A36A),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: widget.onInstall,
                              child: const Text('Install'),
                            ),
                          ],
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _minimized = true),
                          icon: const Icon(Icons.minimize_rounded, size: 17),
                          label: const Text('Minimize panel'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          ),
        ),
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
