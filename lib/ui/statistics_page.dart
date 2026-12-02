import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';
import '../services/vpn_channel.dart';
import 'format.dart';
import 'theme.dart';
import 'chip_menu.dart';

const _download = Color(0xFF39FF75);
const _upload = Color(0xFF8B7CFF);
const _worker = Color(0xFF8B7CFF);
const _total = Color(0xFF46B8FF);

class StatisticsPage extends StatelessWidget {
  const StatisticsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Statistics')),
    body: const SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: StatisticsPanel(),
    ),
  );
}

/// The same statistics cards can be embedded in the home dashboard or opened
/// from Settings. The cards themselves keep one shared implementation.
class StatisticsPanel extends StatelessWidget {
  const StatisticsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TrafficCard(
          download: state.allTimeDown,
          upload: state.allTimeUp,
          total: state.allTimeDown + state.allTimeUp,
        ),
        const SizedBox(height: 12),
        _WorkerRequestCard(),
        const SizedBox(height: 12),
        const _FirefoxUsageCard(),
      ],
    );
  }
}

/// One unified traffic panel: Download, Upload and Total always share one row.
class _TrafficCard extends StatelessWidget {
  final int download;
  final int upload;
  final int total;
  const _TrafficCard({required this.download, required this.upload, required this.total});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.9),
      shape: roundedShape(kHeroRadius,
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 17, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 38, height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: _total.withValues(alpha: 0.14),
                ),
                child: const Icon(Symbols.swap_vert_rounded, color: _total),
              ),
              const SizedBox(width: 11),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Traffic usage', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.normal)),
                  Text('All-time data transfer', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              )),
            ]),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: _TrafficValue(label: 'DOWNLOAD', value: formatBytes(download), icon: Symbols.south_rounded, color: _download)),
              _verticalDivider(theme),
              Expanded(child: _TrafficValue(label: 'UPLOAD', value: formatBytes(upload), icon: Symbols.north_rounded, color: _upload)),
              _verticalDivider(theme),
              Expanded(child: _TrafficValue(label: 'TOTAL', value: formatBytes(total), icon: Symbols.swap_vert_rounded, color: _total)),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _verticalDivider(ThemeData theme) => Container(
    width: 1, height: 48, margin: const EdgeInsets.symmetric(horizontal: 7),
    color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
  );
}

class _TrafficValue extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  const _TrafficValue({required this.label, required this.value, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(height: 7),
        Text(label, maxLines: 1, style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant, letterSpacing: 0.35, fontWeight: FontWeight.normal)),
        const SizedBox(height: 4),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: Text(value, style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.normal, fontFeatures: const [FontFeature.tabularFigures()]))),
      ],
    );
  }
}

class _WorkerRequestCard extends StatefulWidget {
  @override
  State<_WorkerRequestCard> createState() => _WorkerRequestCardState();
}
class _WorkerRequestCardState extends State<_WorkerRequestCard> {
  String? _selectedAccountId;
  static const _limit = 100000;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (_selectedAccountId == null) {
      final account = state.selected?.account ?? state.cfAccounts.firstOrNull;
      _selectedAccountId = account?.id;
      if (account != null && account.id != state.selected?.account.id) {
        unawaited(state.refreshUsageForAccount(account));
      }
    }
  }
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final accounts = state.cfAccounts.where((a) => a.isComplete).toList();
    final account = accounts.where((a) => a.id == _selectedAccountId).firstOrNull ?? state.selected?.account;
    final active = account != null && account.id == state.selected?.account.id;
    final usage = account == null ? null : active ? state.usage : state.usageByAccount[account.id];
    final loading = account != null && (active ? state.loadingUsage : state.loadingUsageAccounts.contains(account.id));
    final error = account == null ? null : active ? state.usageError : state.usageErrorsByAccount[account.id];
    return Card(
      margin: EdgeInsets.zero, elevation: 0,
      color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.9),
      shape: roundedShape(kHeroRadius,
        side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Symbols.data_usage_rounded, size: 21, color: _worker),
            const SizedBox(width: 9),
            Expanded(child: Text('Worker Request',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.normal))),
            IconButton(
              tooltip: 'Refresh Worker requests',
              onPressed: loading || account == null ? null : () {
                if (active) { unawaited(state.refreshUsage()); }
                else { unawaited(state.refreshUsageForAccount(account)); }
              },
              icon: loading ? const SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Symbols.refresh_rounded, size: 20),
            ),
          ]),
          const SizedBox(height: 8),
          if (account != null)
            Row(children: [
              Text('Account Name:', style: theme.textTheme.bodyMedium),
              const Spacer(),
              SizedBox(width: 210, child: ChipMenu<String>(
                values: [for (final item in accounts) item.id],
                selected: account.id,
                label: (id) => accounts.firstWhere((item) => item.id == id).label,
                width: 210,
                onSelected: (id) {
                  final next = accounts.firstWhere((a) => a.id == id);
                  setState(() => _selectedAccountId = id);
                  if (next.id == state.selected?.account.id) {
                    unawaited(state.refreshUsage());
                  } else {
                    unawaited(state.refreshUsageForAccount(next));
                  }
                },
                enabled: !state.isBusy,
              )),
            ]),
          const SizedBox(height: 12),
          if (usage != null) ...[
            _AccountUsage(total: usage.total, limit: _limit),
          ] else if (error != null)
            Text(error, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))
          else
            Text(loading ? 'Loading…' : '—',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}
class _KeyValue extends StatelessWidget {
  final String label;
  final Widget value;
  const _KeyValue(this.label, this.value);
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(children: [
      Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      const SizedBox(width: 12),
      Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: value)),
    ]);
  }
}
class _AccountUsage extends StatelessWidget {
  final int total;
  final int limit;
  const _AccountUsage({required this.total, required this.limit});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = limit <= 0 ? 0.0 : total / limit * 100;
    final ratio = (percent / 100).clamp(0.0, 1.0).toDouble();
    final color = percent > 90 ? const Color(0xFFDC3545)
        : percent > 75 ? const Color(0xFFF0B429) : const Color(0xFF16A34A);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(alignment: AlignmentDirectional.centerEnd,
        child: Text('${percent.toStringAsFixed(1)}%',
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800,
            color: color, fontFeatures: const [FontFeature.tabularFigures()]))),
      const SizedBox(height: 6),
      ClipRRect(borderRadius: BorderRadius.circular(20),
        child: LinearProgressIndicator(value: ratio, minHeight: 11,
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
          valueColor: AlwaysStoppedAnimation<Color>(color))),
      const SizedBox(height: 7),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(formatCount(total), style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
        Text(formatCount(limit), style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()])),
      ]),
    ]);
  }
}

class _FirefoxUsageCard extends StatefulWidget {
  const _FirefoxUsageCard();
  @override
  State<_FirefoxUsageCard> createState() => _FirefoxUsageCardState();
}
class _FirefoxUsageCardState extends State<_FirefoxUsageCard> {
  List<Map<String, dynamic>> _accounts = [];
  String? _selectedId;
  bool _loading = true;
  String? _error;
  @override
  void initState() { super.initState(); _loadAccounts(); }
  Future<void> _loadAccounts() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final result = await VpnChannel.firefoxCommand('accounts');
      final raw = result['accounts'];
      final accounts = raw is List ? raw.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      accounts.sort((a,b) => ((a['position'] as num?)?.toInt() ?? 999999)
          .compareTo((b['position'] as num?)?.toInt() ?? 999999));
      if (!mounted) return;
      final exists = accounts.any((a) => a['id']?.toString() == _selectedId);
      final active = accounts.where((a) => a['active'] == true).firstOrNull;
      setState(() {
        _accounts = accounts;
        if (!exists) _selectedId = active?['id']?.toString() ?? accounts.firstOrNull?['id']?.toString();
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }
  String _bytes(int value) {
    if (value >= (1 << 30)) return '${(value / (1 << 30)).toStringAsFixed(1)} GB';
    if (value >= (1 << 20)) return '${(value / (1 << 20)).toStringAsFixed(0)} MB';
    if (value >= (1 << 10)) return '${(value / (1 << 10)).toStringAsFixed(0)} KB';
    return '$value B';
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = _accounts.where((a) => a['id']?.toString() == _selectedId).firstOrNull;
    final usage = account?['usage'] is Map
        ? Map<String, dynamic>.from(account!['usage'] as Map) : null;
    final unlimited = usage?['unlimited'] == true;
    final limit = usage?['limit_bytes'] is num ? (usage!['limit_bytes'] as num).toInt() : 0;
    final remaining = usage?['remaining_bytes'] is num ? (usage!['remaining_bytes'] as num).toInt() : 0;
    final rawPercent = account?['used_percent'] is num
        ? (account!['used_percent'] as num).toDouble()
        : (limit > 0 ? (limit - remaining) / limit : 0.0);
    final percent = rawPercent > 1 ? rawPercent : rawPercent * 100;
    final ratio = (percent / 100).clamp(0.0, 1.0).toDouble();
    final used = usage?['used_bytes'] is num
        ? (usage!['used_bytes'] as num).toInt()
        : account?['used_bytes'] is num
            ? (account!['used_bytes'] as num).toInt()
            : (limit > 0 ? (limit - remaining).clamp(0, limit).toInt() : 0);
    final color = percent > 90 ? const Color(0xFFDC3545)
        : percent > 75 ? const Color(0xFFF0B429) : const Color(0xFF16A34A);
    return Card(
      margin: EdgeInsets.zero, elevation: 0,
      color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.9),
      shape: roundedShape(kHeroRadius, side: BorderSide(
        color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65))),
      child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Symbols.data_usage_rounded, size: 21, color: Color(0xFF4285D4)),
            const SizedBox(width: 9),
            Expanded(child: Text('Firefox VPN Usage',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
            IconButton(tooltip: 'Refresh Firefox account usage',
              onPressed: _loading ? null : _loadAccounts,
              icon: _loading ? const SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Symbols.refresh_rounded, size: 20)),
          ]),
          if (account != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              Text('Account Name:', style: theme.textTheme.bodyMedium),
              const Spacer(),
              SizedBox(width: 260, child: DropdownButtonFormField<String>(
                initialValue: _selectedId,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                items: [for (final item in _accounts) DropdownMenuItem<String>(
                  value: item['id']?.toString(),
                  child: Text(item['email']?.toString() ?? 'Mozilla account',
                    maxLines: 1, overflow: TextOverflow.ellipsis))],
                onChanged: _loading ? null : (value) => setState(() => _selectedId = value),
              )),
            ]),
          ],
          const SizedBox(height: 12),
          if (_error != null)
            Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))
          else if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator()))
          else if (account == null)
            Text('No Firefox accounts added yet.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else if (usage == null && !unlimited)
            Text('Usage data is not available for this account.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else if (unlimited) ...[
            Row(children: [
              Expanded(child: Text(
                used > 0 ? '${_bytes(used)} used' : 'Usage reported by Firefox',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              )),
              const Text('∞', style: TextStyle(fontSize: 22, height: 1, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 7),
            const ClipRRect(
              borderRadius: BorderRadius.all(Radius.circular(20)),
              child: LinearProgressIndicator(minHeight: 11),
            ),
            const SizedBox(height: 7),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(used > 0 ? _bytes(used) : '—', style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
              Text('Unlimited', style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ]
          else if (limit <= 0)
            Text('Usage data is not available for this account.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))
          else ...[
            Row(children: [
              Expanded(child: Text(account['email']?.toString() ?? 'Mozilla account',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
              Text('${percent.toStringAsFixed(1)}%', style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800, color: color,
                fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
            const SizedBox(height: 7),
            ClipRRect(borderRadius: BorderRadius.circular(20),
              child: LinearProgressIndicator(value: ratio, minHeight: 11,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(color))),
            const SizedBox(height: 7),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('${_bytes(used)} used', style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
              Text(_bytes(limit), style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ],
        ])),
    );
  }
}
