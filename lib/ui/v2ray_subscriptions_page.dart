// ignore_for_file: use_build_context_synchronously

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/settings.dart';
import '../services/chain_proxy.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'app_toast.dart';
import 'chain_proxies_page.dart';
import 'chip_menu.dart';
import 'flag_text.dart';
import 'prefs.dart';
import '../services/v2ray_subscription.dart';
import 'v2ray_config_editor_page.dart';

/// Personal V2Ray subscriptions and the configs they contain.
class V2raySubscriptionsPage extends StatefulWidget {
  const V2raySubscriptionsPage({super.key});

  @override
  State<V2raySubscriptionsPage> createState() => _V2raySubscriptionsPageState();
}

class _V2raySubscriptionsPageState extends State<V2raySubscriptionsPage> {
  String? _selectedId;
  bool _refreshing = false;
  bool _pinging = false;
  String? _pingingSubscriptionId;
  String? _hoveredConfigId;
  final ScrollController _subscriptionTabsController = ScrollController();

  @override
  void dispose() {
    _subscriptionTabsController.dispose();
    super.dispose();
  }

  Future<void> _add(BuildContext context) async {
    final source = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Symbols.content_paste_rounded),
              title: const Text('Import from clipboard'),
              subtitle: const Text('Paste a subscription URL or Config(s)'),
              onTap: () => Navigator.of(context).pop('clipboard'),
            ),
            ListTile(
              leading: const Icon(Symbols.qr_code_scanner_rounded),
              title: const Text('Scan QR code'),
              onTap: () => Navigator.of(context).pop('qr'),
            ),
            ListTile(
              leading: const Icon(Symbols.edit_note_rounded),
              title: const Text('Add Subscription Links Manually'),
              onTap: () => Navigator.of(context).pop('manual'),
            ),
          ],
        ),
      ),
    );
    if (source == null || !context.mounted) return;
    if (source == 'manual') {
      await _showSubscriptionDialog(context);
      return;
    }
    final value = source == 'qr'
        ? (await scanDesktopQr())?.trim()
        : (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (value == null || value.isEmpty) {
      AppToast.showSnackBar(
        context,
        SnackBar(
          content: Text(
            source == 'qr'
                ? 'No subscription URL or config was found in the QR code.'
                : 'The clipboard is empty.',
          ),
        ),
      );
      return;
    }
    final uri = Uri.tryParse(value);
    final state = AppScope.read(context);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        ChainInfo.of(value) == null) {
      final id = state.addV2raySubscription(name: uri.host, url: value);
      setState(() => _selectedId = id);
      await _refresh(context, id);
      return;
    }
    try {
      final payload = V2raySubscriptionPayload.parse(value);
      var target =
          state.profile.v2raySubscriptions
              .where((item) => item.id == _selectedId)
              .firstOrNull ??
          state.profile.v2raySubscriptions.firstOrNull;
      if (target == null) {
        final id = state.addV2raySubscription(name: 'Default', url: '');
        target = state.profile.v2raySubscriptions.firstWhere(
          (item) => item.id == id,
        );
      }
      final targetId = target.id;
      final targetName = target.name;
      final added = state.addV2rayConfigs(targetId, payload.configs);
      setState(() => _selectedId = targetId);
      AppToast.showSnackBar(
        context,
        SnackBar(
          content: Text(
            added == 0
                ? 'These configs are already in $targetName.'
                : 'Added $added config(s) to $targetName.',
          ),
        ),
      );
    } catch (error) {
      AppToast.showSnackBar(
        context,
        SnackBar(content: Text('Could not import configs: $error')),
      );
    }
  }

  Future<void> _showSubscriptionDialog(
    BuildContext context, {
    V2raySubscription? editing,
  }) async {
    final name = TextEditingController(text: editing?.name ?? '');
    final url = TextEditingController(text: editing?.url ?? '');
    final result = await showDialog<({String name, String url})>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          editing == null
              ? 'Add Subscription Links Manually'
              : 'Edit Subscription Link',
        ),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Subscription Name',
                  hintText: 'My personal subscription',
                  prefixIcon: Icon(Symbols.label_rounded),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: url,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Subscription URL',
                  hintText: 'https://example.com/subscription',
                  prefixIcon: Icon(Symbols.link_rounded),
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE05252),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A36A),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final nameValue = name.text.trim();
              final urlValue = url.text.trim();
              final uri = Uri.tryParse(urlValue);
              if (nameValue.isEmpty ||
                  (urlValue.isNotEmpty &&
                      (uri == null ||
                          (uri.scheme != 'https' && uri.scheme != 'http') ||
                          uri.host.isEmpty ||
                          uri.userInfo.isNotEmpty))) {
                AppToast.showSnackBar(
                  dialogContext,
                  const SnackBar(
                    content: Text(
                      'Enter a name and a valid HTTP or HTTPS URL, or leave the URL empty.',
                    ),
                  ),
                );
                return;
              }
              Navigator.of(dialogContext).pop((name: nameValue, url: urlValue));
            },
            child: Text(editing == null ? 'Add' : 'Save'),
          ),
        ],
      ),
    );
    name.dispose();
    url.dispose();
    if (result == null || !context.mounted) return;
    final state = AppScope.read(context);
    if (editing == null) {
      final id = state.addV2raySubscription(name: result.name, url: result.url);
      setState(() => _selectedId = id);
      if (result.url.isNotEmpty) await _refresh(context, id);
    } else {
      state.updateV2raySubscription(
        editing.id,
        name: result.name,
        url: result.url,
      );
      if (result.url.isNotEmpty) await _refresh(context, editing.id);
    }
  }

  Future<void> _refresh(BuildContext context, String id) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await AppScope.read(context).refreshV2raySubscription(id);
      if (context.mounted) {
        AppToast.showSnackBar(
          context,
          const SnackBar(content: Text('Subscription updated.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        AppToast.showSnackBar(
          context,
          SnackBar(content: Text('Subscription update failed: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _pingAll(V2raySubscription subscription) async {
    if (_pinging || subscription.configs.isEmpty) return;
    final state = AppScope.of(context);
    if (state.isBusy) return;
    setState(() {
      _pinging = true;
      _pingingSubscriptionId = subscription.id;
    });
    final results = <String, String>{};
    try {
      final builder = XrayConfigBuilder(state.profile, state.device);
      final probes = <Map<String, dynamic>>[];
      for (final config in subscription.configs) {
        try {
          probes.add({
            'id': config.id,
            'config': builder.v2rayOutboundForLink(config.link),
          });
        } catch (_) {
          results[config.id] = 'Invalid';
        }
      }
      if (probes.isNotEmpty) {
        final response = await VpnChannel.probeV2rayOutbounds(
          probes,
          probeUrl: state.device.testPingUrl,
        );
        final measured = response['pings'];
        if (measured is List) {
          for (final item in measured.whereType<Map>()) {
            final id = item['id']?.toString();
            if (id == null) continue;
            final delay = item['delay'];
            final error = item['error']?.toString();
            results[id] = delay is num && delay >= 0
                ? '${delay.toInt()} ms'
                : (error?.isNotEmpty == true ? 'Failed' : 'Timeout');
          }
        }
      }
      if (mounted) {
        state.updateV2rayPings(results);
        AppToast.showSnackBar(
          context,
          const SnackBar(
            content: Text('Real Xray delay test finished through each config.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        AppToast.showSnackBar(
          context,
          SnackBar(content: Text('Real Xray delay test failed: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _pinging = false;
          _pingingSubscriptionId = null;
        });
      }
    }
  }

  Future<void> _deleteSubscription(
    BuildContext context,
    V2raySubscription subscription,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete subscription?'),
        content: Text(
          '“${subscription.name}” and its saved configs will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE05252),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    AppScope.read(context).deleteV2raySubscription(subscription.id);
    setState(() => _selectedId = null);
  }

  Future<void> _deleteConfig(
    BuildContext context,
    V2raySubscription subscription,
    ChainProxy config,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete config?'),
        content: Text(
          '“${config.name}” will be removed from this subscription.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE05252),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      AppScope.read(context).deleteV2rayConfig(subscription.id, config.id);
    }
  }

  void _showQr(BuildContext context, ChainProxy config) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: FlagText(config.name),
        content: SizedBox(
          width: 260,
          height: 260,
          child: QrImageView(
            data: config.link,
            backgroundColor: Colors.white,
            padding: const EdgeInsets.all(12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: config.link));
              if (dialogContext.mounted) {
                AppToast.showSnackBar(
                  dialogContext,
                  const SnackBar(content: Text('Link copied.')),
                );
              }
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showSubscriptionQr(
    BuildContext context,
    V2raySubscription subscription,
  ) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(subscription.name),
        content: SizedBox(
          width: 260,
          height: 260,
          child: QrImageView(
            data: subscription.url,
            backgroundColor: Colors.white,
            padding: const EdgeInsets.all(12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: subscription.url));
              if (dialogContext.mounted) {
                AppToast.showSnackBar(
                  dialogContext,
                  const SnackBar(content: Text('Subscription URL copied.')),
                );
              }
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final subscriptions = state.profile.v2raySubscriptions;
    final selected =
        subscriptions.where((item) => item.id == _selectedId).firstOrNull ??
        subscriptions.firstOrNull;
    final configs = selected?.configs ?? const <ChainProxy>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Configs Management')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Configs Management',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _add(context),
                icon: const Icon(Symbols.add_rounded, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Manage personal subscription links and choose a server config.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (subscriptions.isNotEmpty) ...[
            const SizedBox(height: 18),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (details) {
                if (!_subscriptionTabsController.hasClients) return;
                final position = _subscriptionTabsController.position;
                final next =
                    (_subscriptionTabsController.offset - details.delta.dx)
                        .clamp(0.0, position.maxScrollExtent);
                _subscriptionTabsController.jumpTo(next);
              },
              child: ScrollConfiguration(
                behavior: const ScrollBehavior().copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  controller: _subscriptionTabsController,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Row(
                    children: [
                      for (final item in subscriptions)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            showCheckmark: false,
                            label: Text(item.name),
                            selected: item.id == selected?.id,
                            onSelected: (_) =>
                                setState(() => _selectedId = item.id),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (selected != null) ...[
              const SizedBox(height: 12),
              SettingsCard(
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                    child: Row(
                      textDirection: TextDirection.rtl,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: IconButton(
                            tooltip: 'Delete subscription',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 40,
                            ),
                            onPressed: () =>
                                _deleteSubscription(context, selected),
                            icon: const Icon(
                              Symbols.delete_rounded,
                              color: Color(0xFFE05252),
                              size: 19,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: IconButton(
                            tooltip: 'Edit subscription',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 40,
                            ),
                            onPressed: () => _showSubscriptionDialog(
                              context,
                              editing: selected,
                            ),
                            icon: const Icon(Symbols.edit_rounded, size: 19),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: IconButton(
                            tooltip: 'Subscription QR code',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 40,
                            ),
                            onPressed: selected.url.trim().isEmpty
                                ? null
                                : () => _showSubscriptionQr(context, selected),
                            icon: const Icon(Symbols.qr_code_rounded, size: 19),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: IconButton(
                            tooltip: 'Refresh subscription',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 40,
                              height: 40,
                            ),
                            onPressed:
                                _refreshing || selected.url.trim().isEmpty
                                ? null
                                : () => _refresh(context, selected.id),
                            icon: _refreshing
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Symbols.refresh_rounded, size: 19),
                          ),
                        ),
                        SizedBox(
                          width: 56,
                          height: 40,
                          child: Center(
                            child: IconButton(
                              tooltip:
                                  'Measure real Xray delay for all configs',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints.tightFor(
                                width: 40,
                                height: 40,
                              ),
                              onPressed: _pinging
                                  ? null
                                  : () => _pingAll(selected),
                              icon: _pingingSubscriptionId == selected.id
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Symbols.bolt_rounded,
                                      color: Color(0xFFFFC107),
                                      size: 20,
                                    ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: Tooltip(
                            message:
                                'Auto-update this subscription every 24 hours',
                            child: Transform.scale(
                              scale: 0.42,
                              alignment: Alignment.center,
                              child: Switch(
                                value: selected.autoUpdate,
                                activeTrackColor: const Color(0xFF16A34A),
                                activeThumbColor: Colors.white,
                                onChanged: selected.url.trim().isEmpty
                                    ? null
                                    : (value) =>
                                          state.setV2raySubscriptionAutoUpdate(
                                            selected.id,
                                            value,
                                          ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                textDirection: TextDirection.ltr,
                                children: [
                                  Expanded(
                                    child: Text(
                                      _formatUsage(selected),
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                  Text(
                                    selected.expireAt == null
                                        ? 'No expiry data'
                                        : _date(selected.expireAt!),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  minHeight: 5,
                                  value: selected.total > 0
                                      ? ((selected.upload + selected.download) /
                                                selected.total)
                                            .clamp(0.0, 1.0)
                                            .toDouble()
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (configs.isEmpty)
                SettingsCard(
                  children: [
                    ListTile(
                      leading: const Icon(Symbols.info_rounded),
                      title: const Text('No configs loaded'),
                      subtitle: Text(
                        selected.url.trim().isEmpty
                            ? 'Paste a config or scan a QR code to add configs to this tab.'
                            : 'Refresh this subscription to download its configs.',
                      ),
                      trailing: IconButton(
                        tooltip: 'Refresh',
                        onPressed: _refreshing || selected.url.trim().isEmpty
                            ? null
                            : () => _refresh(context, selected.id),
                        icon: const Icon(Symbols.refresh_rounded),
                      ),
                    ),
                  ],
                )
              else
                for (final config in configs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Builder(
                      builder: (cardContext) {
                        final isSelected =
                            state.mode == ConnectionMode.v2ray &&
                            state.v2raySubscription?.id == selected.id &&
                            state.v2rayConfig?.id == config.id;
                        final isHovered = _hoveredConfigId == config.id;
                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) =>
                              setState(() => _hoveredConfigId = config.id),
                          onExit: (_) {
                            if (_hoveredConfigId == config.id) {
                              setState(() => _hoveredConfigId = null);
                            }
                          },
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onDoubleTap: () {
                              state.setV2raySubscription(selected);
                              state.setV2rayConfig(config);
                              AppToast.showSnackBar(
                                context,
                                SnackBar(
                                  content: Text(
                                    '${config.name} selected in the V2Ray connection menu.',
                                  ),
                                ),
                              );
                            },
                            child: SettingsCard(
                              backgroundColor: isSelected
                                  ? const Color(0xFF16A36A)
                                        .withValues(alpha: 0.14)
                                  : isHovered
                                  ? theme.colorScheme.primary.withValues(
                                      alpha: 0.10,
                                    )
                                  : null,
                              children: [
                                _V2rayConfigTile(
                                  config: config,
                                  selected: isSelected,
                                  onCopy: () {
                                    Clipboard.setData(
                                      ClipboardData(text: config.link),
                                    );
                                    AppToast.showSnackBar(
                                      context,
                                      const SnackBar(
                                        content: Text('Link copied.'),
                                      ),
                                    );
                                  },
                                  onQr: () => _showQr(context, config),
                                  onEdit: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => V2rayConfigEditorPage(
                                        subscriptionId: selected.id,
                                        config: config,
                                      ),
                                    ),
                                  ),
                                  onDelete: () =>
                                      _deleteConfig(context, selected, config),
                                  ping: state.v2rayPings[config.id],
                                  pinging:
                                      _pingingSubscriptionId == selected.id,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
            ],
          ] else ...[
            const SizedBox(height: 22),
            SettingsCard(
              children: [
                const ListTile(
                  leading: Icon(Symbols.subscriptions_rounded),
                  title: Text('No subscriptions added'),
                  subtitle: Text(
                    'Add a personal subscription link to load your V2Ray configs.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                  child: Align(
                    alignment: Alignment.center,
                    child: FilledButton.icon(
                      onPressed: () => _add(context),
                      icon: const Icon(Symbols.add_rounded),
                      label: const Text('Add'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _formatUsage(V2raySubscription subscription) {
    final used = subscription.upload + subscription.download;
    return subscription.total > 0
        ? '${formatSubscriptionBytes(used)} / ${formatSubscriptionBytes(subscription.total)}'
        : '${formatSubscriptionBytes(used)} used';
  }

  static String _date(DateTime value) {
    final local = value.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }
}

class _V2rayConfigTile extends StatelessWidget {
  final ChainProxy config;
  final VoidCallback onCopy;
  final VoidCallback onQr;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final String? ping;
  final bool pinging;
  final bool selected;

  const _V2rayConfigTile({
    required this.config,
    required this.onCopy,
    required this.onQr,
    required this.onEdit,
    required this.onDelete,
    this.ping,
    this.pinging = false,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = ChainInfo.of(config.link);
    final delay = ping == null ? null : int.tryParse(ping!.split(' ').first);
    final failed = ping != null && delay == null;
    final pingColor = failed
        ? const Color(0xFFFF1744)
        : delay == null
        ? theme.colorScheme.onSurfaceVariant
        : delay < 500
        ? const Color(0xFF00E676)
        : const Color(0xFFE59A32);

    Widget actionButton({
      required String tooltip,
      required VoidCallback onPressed,
      required IconData icon,
      Color? color,
    }) => SizedBox(
      width: 40,
      height: 40,
      child: IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        onPressed: onPressed,
        icon: Icon(icon, color: color, size: 19),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(
        textDirection: TextDirection.rtl,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          actionButton(
            tooltip: 'Delete config',
            onPressed: onDelete,
            icon: Symbols.delete_rounded,
            color: const Color(0xFFE05252),
          ),
          actionButton(
            tooltip: 'Edit config',
            onPressed: onEdit,
            icon: Symbols.edit_rounded,
          ),
          actionButton(
            tooltip: 'QR code',
            onPressed: onQr,
            icon: Symbols.qr_code_rounded,
          ),
          actionButton(
            tooltip: 'Copy link',
            onPressed: onCopy,
            icon: Symbols.content_copy_rounded,
          ),
          SizedBox(
            width: 56,
            height: 40,
            child: ping == null
                ? Center(
                    child: pinging
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            '-',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: pingColor,
                              fontWeight: FontWeight.normal,
                            ),
                          ),
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      failed ? 'Failed' : ping!,
                      textAlign: TextAlign.left,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: pingColor,
                        fontWeight: FontWeight.normal,
                        shadows: [
                          Shadow(
                            color: pingColor.withValues(alpha: 0.72),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          // Keep the config rows aligned with the compact auto-update control above.
          const SizedBox(width: 40),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FlagText(
                        config.name,
                        style: theme.textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (selected)
                      const Icon(
                        Symbols.check_circle_rounded,
                        color: Color(0xFF16A36A),
                        size: 18,
                      ),
                  ],
                ),
                if (info != null) ...[
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final tag in info.tags)
                        if (tag == info.transport)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE05252),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              tag,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.normal,
                              ),
                            ),
                          )
                        else
                          ChipMenu.badge(context, tag),
                    ],
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  info?.address ?? 'Invalid link',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: info == null
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
