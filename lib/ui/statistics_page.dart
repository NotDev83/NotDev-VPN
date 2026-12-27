import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';
import '../models/traffic_usage.dart';
import '../models/settings.dart' show ExitNode;
import '../services/xray_config.dart' show ConnectionMode;
import '../services/vpn_channel.dart';
import '../product.dart';
import 'format.dart';
import 'theme.dart';
import 'chip_menu.dart';
import 'prefs.dart' show isNarrowSettings;

/// Core versions differ in field names; normalize so account details
/// (email/status/usage) always display instead of strange blanks.
Map<String, dynamic> _normalizeFirefoxAccount(Map<String, dynamic> a) {
  final out = Map<String, dynamic>.from(a);
  out['email'] ??= a['username'] ?? a['name'] ?? a['account_email'] ??
      a['user_email'] ?? a['display_name'];
  if (out['status'] == null || out['status'].toString().isEmpty) {
    out['status'] = (a['active'] == true || a['enabled'] != false)
        ? 'ready'
        : 'disabled';
  }
  out['enabled'] ??= a['is_enabled'] ?? true;
  out['active'] ??= a['is_active'] ?? a['selected'] ?? false;
  final usage = a['usage'] is Map
      ? Map<String, dynamic>.from(a['usage'] as Map)
      : <String, dynamic>{};
  usage['limit_bytes'] ??= a['limit_bytes'] ?? a['quota_bytes'] ?? a['limit'];
  usage['remaining_bytes'] ??=
      a['remaining_bytes'] ?? a['quota_remaining_bytes'] ?? a['remaining'];
  usage['used_bytes'] ??= a['used_bytes'] ?? a['quota_used_bytes'];
  usage['unlimited'] ??= a['unlimited'] ?? a['is_unlimited'];
  usage['reset_at'] ??= a['reset_at'] ?? a['quota_reset_at'];
  if (usage.isNotEmpty) out['usage'] = usage;
  return out;
}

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
  final bool settingsContext;
  const StatisticsPanel({super.key, this.settingsContext = false});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final borderStyle = settingsContext
        ? state.device.settingsCardBorderStyle
        : state.device.homeCardBorderStyle;
    Widget styledCard(Widget child) => Padding(
      padding: EdgeInsets.symmetric(
        horizontal: settingsContext ? (isNarrowSettings(context) ? 8 : 12) : 0,
      ),
      child: CardBorderStyleOverlay(
        style: borderStyle,
        radius: kHeroRadius,
        strokeWidth: 0.75,
        child: child,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        styledCard(_TrafficCard(state: state)),
        const SizedBox(height: 12),
        styledCard(_WorkerRequestCard()),
        const SizedBox(height: 12),
        // Android: don't start the Firefox core just to show statistics;
        // only when Firefox is the selected connection/exit.
        if (firefoxAvailableOn(defaultTargetPlatform) &&
            (defaultTargetPlatform != TargetPlatform.android ||
                state.mode == ConnectionMode.firefox ||
                state.exitNode == ExitNode.firefox))
          styledCard(const _FirefoxUsageCard()),
      ],
    );
  }
}

/// Traffic history is recorded locally from the current revision onward.
class _TrafficCard extends StatefulWidget {
  final AppState state;
  const _TrafficCard({required this.state});

  @override
  State<_TrafficCard> createState() => _TrafficCardState();
}

class _TrafficCardState extends State<_TrafficCard> {
  int _range = 0;
  bool _showBreakdown = false;

  int _sum(Iterable<int> values) => values.fold(0, (total, value) => total + value);

  List<MapEntry<String, TrafficUsageDay>> _days() {
    final today = DateTime.now();
    final start = _range == 0
        ? null
        : DateTime(today.year, today.month, today.day).subtract(Duration(days: _range - 1));
    final entries = widget.state.trafficDays.entries.where((entry) {
      final date = DateTime.tryParse(entry.key);
      return date != null && (start == null || !date.isBefore(start));
    }).toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    return entries;
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.delete_sweep_rounded, color: Color(0xFFE05A67)),
        title: const Text('Reset traffic history?'),
        content: const Text('This clears the saved traffic totals and daily history on this device. This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Keep data')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC94352), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reset usage'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await widget.state.resetTrafficUsage();
  }

  String _dateLabel(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    final now = DateTime.now();
    if (date.year == now.year && date.month == now.month && date.day == now.day) return 'Today';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Widget _metric({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 13, 13, 14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.085),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 7),
            Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            )),
          ),
        ]),
      ),
    );
  }

  Widget _trafficSplit({
    required String title,
    required String subtitle,
    required int down,
    required int up,
    required Color color,
    required IconData icon,
    bool expanded = true,
  }) {
    final theme = Theme.of(context);
    final card = Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 7),
            Expanded(child: Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600))),
          ]),
          const SizedBox(height: 3),
          Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 10),
          Text(formatBytes(down + up), style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          )),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('↓ ${formatBytes(down)}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
            Expanded(child: Text('↑ ${formatBytes(up)}', textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
          ]),
        ]),
    );
    return expanded ? Expanded(child: card) : card;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final days = _days();
    final vpnDown = _sum(days.map((e) => e.value.vpnDown));
    final vpnUp = _sum(days.map((e) => e.value.vpnUp));
    final directDown = _sum(days.map((e) => e.value.directDown));
    final directUp = _sum(days.map((e) => e.value.directUp));
    final recordedDown = vpnDown + directDown;
    final recordedUp = vpnUp + directUp;
    final olderDown = _range == 0 && state.allTimeDown > recordedDown ? state.allTimeDown - recordedDown : 0;
    final olderUp = _range == 0 && state.allTimeUp > recordedUp ? state.allTimeUp - recordedUp : 0;
    final download = _range == 0 ? state.allTimeDown : recordedDown;
    final upload = _range == 0 ? state.allTimeUp : recordedUp;
    final total = download + upload;
    final rangeLabel = switch (_range) {
      7 => 'Last 7 days',
      30 => 'Last 30 days',
      _ => 'All time',
    };

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainer.withValues(alpha: 0.80),
      shape: roundedShape(kHeroRadius,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.65))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 17),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 39, height: 39,
              decoration: BoxDecoration(color: _total.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
              child: const Icon(Symbols.swap_vert_rounded, color: _total),
            ),
            const SizedBox(width: 11),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Traffic Usage', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              Text(rangeLabel, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ])),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('TOTAL', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 0.5)),
              Text(formatBytes(total), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(width: 5),
            IconButton(
              tooltip: 'Reset traffic usage',
              visualDensity: VisualDensity.compact,
              onPressed: _confirmReset,
              icon: const Icon(Symbols.restart_alt_rounded, color: Color(0xFFE05A67)),
            ),
          ]),
          const SizedBox(height: 17),
          SegmentedButton<int>(
            expandedInsets: isNarrowSettings(context) ? EdgeInsets.zero : null,
            segments: const [
              ButtonSegment(value: 0, label: Text('All')),
              ButtonSegment(value: 7, label: Text('7 days')),
              ButtonSegment(value: 30, label: Text('30 days')),
            ],
            selected: {_range},
            showSelectedIcon: false,
            onSelectionChanged: (value) => setState(() => _range = value.first),
            style: ButtonStyle(
              textStyle: WidgetStatePropertyAll(theme.textTheme.labelMedium),
              visualDensity: VisualDensity.compact,
              padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            _metric(label: 'Download', value: formatBytes(download), icon: Symbols.south_rounded, color: const Color(0xFF83CF9A)),
            const SizedBox(width: 10),
            _metric(label: 'Upload', value: formatBytes(upload), icon: Symbols.north_rounded, color: const Color(0xFFE58B8B)),
          ]),
          const SizedBox(height: 18),
          InkWell(
            onTap: () => setState(() => _showBreakdown = !_showBreakdown),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text('Traffic breakdown', style: theme.textTheme.titleSmall?.copyWith(
                  color: const Color(0xFFFFA34D),
                  fontWeight: FontWeight.w600,
                ))),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Container(
                    width: 27,
                    height: 27,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFA34D),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _showBreakdown ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: Color(0xFF292929),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          if (_showBreakdown) ...[
          const SizedBox(height: 9),
          if (isNarrowSettings(context)) ...[
            _trafficSplit(
              title: 'VPN Traffic',
              subtitle: 'Through the active connection',
              down: vpnDown, up: vpnUp,
              color: const Color(0xFF8B7CFF),
              icon: Symbols.shield_rounded,
              expanded: false,
            ),
            const SizedBox(height: 10),
            _trafficSplit(
              title: 'Direct Traffic',
              subtitle: 'Outside the VPN tunnel',
              down: directDown, up: directUp,
              color: const Color(0xFF16B887),
              icon: Symbols.route_rounded,
              expanded: false,
            ),
          ] else
            Row(children: [
              _trafficSplit(
                title: 'VPN Traffic',
                subtitle: 'Through the active connection',
                down: vpnDown, up: vpnUp,
                color: const Color(0xFF8B7CFF),
                icon: Symbols.shield_rounded,
              ),
              const SizedBox(width: 10),
              _trafficSplit(
                title: 'Direct Traffic',
                subtitle: 'Outside the VPN tunnel',
                down: directDown, up: directUp,
                color: const Color(0xFF16B887),
                icon: Symbols.route_rounded,
              ),
            ]),
          if (olderDown > 0 || olderUp > 0) ...[
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.36),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
              ),
              child: Row(children: [
                Icon(Icons.history_rounded, color: scheme.onSurfaceVariant, size: 17),
                const SizedBox(width: 8),
                Expanded(child: Text('Previously recorded · category not available',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant))),
                Text(formatBytes(olderDown + olderUp), style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
              ]),
            ),
          ],
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: Text('Daily activity', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600))),
            Text('${days.length} day${days.length == 1 ? '' : 's'}',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ]),
          const SizedBox(height: 7),
          if (days.isEmpty)
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Detailed daily history will appear here as NotDev VPN records traffic from this update onward.',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 270),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.55)),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: days.length,
                    separatorBuilder: (_, _) => Divider(height: 1, thickness: 0.6,
                      color: scheme.outlineVariant.withValues(alpha: 0.45)),
                    itemBuilder: (context, index) {
                      final entry = days[index];
                      final day = entry.value;
                      return Theme(
                        data: theme.copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                          dense: true,
                          title: isNarrowSettings(context)
                              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(_dateLabel(entry.key), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Wrap(spacing: 12, runSpacing: 2, children: [
                                    Text('↓ ${formatBytes(day.download)}', style: theme.textTheme.labelMedium?.copyWith(color: const Color(0xFF22B8C7))),
                                    Text('↑ ${formatBytes(day.upload)}', style: theme.textTheme.labelMedium?.copyWith(color: const Color(0xFFB7C94B))),
                                    Text(formatBytes(day.total), style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                                  ]),
                                ])
                              : Row(children: [
                                  Expanded(child: Text(_dateLabel(entry.key), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                                  Text('↓ ${formatBytes(day.download)}', style: theme.textTheme.labelMedium?.copyWith(color: const Color(0xFF22B8C7))),
                                  const SizedBox(width: 12),
                                  Text('↑ ${formatBytes(day.upload)}', style: theme.textTheme.labelMedium?.copyWith(color: const Color(0xFFB7C94B))),
                                  const SizedBox(width: 12),
                                  Text(formatBytes(day.total), style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                                ]),
                          children: [
                            _dailyBreakdownRow('VPN traffic', day.vpnDown, day.vpnUp, const Color(0xFF8B7CFF)),
                            const SizedBox(height: 5),
                            _dailyBreakdownRow('Direct traffic', day.directDown, day.directUp, const Color(0xFF16B887)),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _dailyBreakdownRow(String label, int down, int up, Color color) {
    final theme = Theme.of(context);
    return Row(children: [
      Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
      Text('↓ ${formatBytes(down)}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      const SizedBox(width: 12),
      Text('↑ ${formatBytes(up)}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    ]);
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
    final percent = usage == null ? 0.0 : usage.total / _limit * 100;
    final color = _usageColor(percent);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.80),
      shape: roundedShape(kHeroRadius, side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Builder(builder: (context) {
            final accountColumn = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Symbols.data_usage_rounded, size: 21, color: _worker),
                const SizedBox(width: 9),
                Expanded(child: Text('Worker Request', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.normal))),
                const SizedBox(width: 16),
                IconButton(
                  tooltip: 'Refresh Worker requests',
                  onPressed: loading || account == null ? null : () {
                    if (active) { unawaited(state.refreshUsage()); }
                    else { unawaited(state.refreshUsageForAccount(account)); }
                  },
                  icon: loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Symbols.refresh_rounded, size: 20),
                ),
              ]),
              const SizedBox(height: 8),
              Text('Account name:', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 7),
              if (accounts.length > 1 && account != null)
                ChipMenu<String>(
                  values: [for (final item in accounts) item.id],
                  selected: account.id,
                  label: (id) => accounts.firstWhere((item) => item.id == id).label,
                  width: 220,
                  expand: false,
                  onSelected: (id) {
                    final next = accounts.firstWhere((item) => item.id == id);
                    setState(() => _selectedAccountId = id);
                    if (next.id == state.selected?.account.id) { unawaited(state.refreshUsage()); }
                    else { unawaited(state.refreshUsageForAccount(next)); }
                  },
                  enabled: !state.isBusy,
                )
              else
                _AccountNamePill(label: account?.label ?? 'No account selected'),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
              ] else if (usage == null && account != null) ...[
                const SizedBox(height: 8),
                Text(loading ? 'Loading usage…' : 'Usage data unavailable',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ]);
            final gauge = usage != null ? _UsageGauge(
                ratio: (percent / 100).clamp(0.0, 1.0).toDouble(),
                percentLabel: '${percent.toStringAsFixed(1)}%',
                usedLabel: formatCount(usage.total),
                totalLabel: formatCount(_limit),
                color: color,
              )
            : isNarrowSettings(context)
                ? const SizedBox.shrink()
                : const SizedBox(width: 124, height: 108);
            // Like Windows: account selector left (not full width),
            // usage circle on the right — also on phones.
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: accountColumn),
              const SizedBox(width: 8),
              gauge,
            ]);
          }),
        ]),
      ),
    );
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
      final accounts = raw is List ? raw.whereType<Map>().map((e) => _normalizeFirefoxAccount(Map<String, dynamic>.from(e))).toList() : <Map<String, dynamic>>[];
      accounts.sort((a,b) => ((a['position'] as num?)?.toInt() ?? 999999).compareTo((b['position'] as num?)?.toInt() ?? 999999));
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
    final usage = account?['usage'] is Map ? Map<String, dynamic>.from(account!['usage'] as Map) : null;
    final unlimited = usage?['unlimited'] == true;
    final limit = usage?['limit_bytes'] is num ? (usage!['limit_bytes'] as num).toInt() : 0;
    final remaining = usage?['remaining_bytes'] is num ? (usage!['remaining_bytes'] as num).toInt() : 0;
    final rawPercent = account?['used_percent'] is num ? (account!['used_percent'] as num).toDouble() : (limit > 0 ? (limit - remaining) / limit : 0.0);
    final percent = rawPercent > 1 ? rawPercent : rawPercent * 100;
    final used = usage?['used_bytes'] is num ? (usage!['used_bytes'] as num).toInt()
        : account?['used_bytes'] is num ? (account!['used_bytes'] as num).toInt()
        : (limit > 0 ? (limit - remaining).clamp(0, limit).toInt() : 0);
    final color = _usageColor(percent);
    final accountName = account?['email']?.toString() ?? 'No account selected';
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.80),
      shape: roundedShape(kHeroRadius, side: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Builder(builder: (context) {
            final accountColumn = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Symbols.data_usage_rounded, size: 21, color: Color(0xFF4285D4)),
                const SizedBox(width: 9),
                Expanded(child: Text('Firefox VPN Usage', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.normal))),
                const SizedBox(width: 16),
                IconButton(
                  tooltip: 'Refresh Firefox account usage',
                  onPressed: _loading ? null : _loadAccounts,
                  icon: _loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Symbols.refresh_rounded, size: 20),
                ),
              ]),
              const SizedBox(height: 8),
              Text('Account name:', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 7),
              if (_accounts.length > 1 && account != null)
                ChipMenu<String>(
                  values: [for (final item in _accounts) item['id']?.toString() ?? ''],
                  selected: _selectedId,
                  label: (id) => _accounts.firstWhere((item) => item['id']?.toString() == id)['email']?.toString() ?? 'Mozilla account',
                  width: 240,
                  expand: false,
                  onSelected: (id) => setState(() => _selectedId = id),
                  enabled: !_loading,
                )
              else
                _AccountNamePill(label: accountName),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
              ] else if (_loading) ...[
                const SizedBox(height: 8),
                Text('Loading usage…', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ] else if (account == null) ...[
                const SizedBox(height: 8),
                Text('No Firefox accounts added yet.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ] else if (!unlimited && limit <= 0) ...[
                const SizedBox(height: 8),
                Text('Usage data is not available.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ]);
            final gauge = (account != null && (unlimited || limit > 0)) ? _UsageGauge(
                ratio: unlimited ? 0 : (percent / 100).clamp(0.0, 1.0).toDouble(),
                percentLabel: unlimited ? '∞' : '${percent.toStringAsFixed(1)}%',
                usedLabel: _bytes(used),
                totalLabel: unlimited ? 'Unlimited' : _bytes(limit),
                color: color,
              )
            : isNarrowSettings(context)
                ? const SizedBox.shrink()
                : const SizedBox(width: 124, height: 108);
            // Like Windows: account selector left (not full width),
            // usage circle on the right — also on phones.
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: accountColumn),
              const SizedBox(width: 8),
              gauge,
            ]);
          }),
        ]),
      ),
    );
  }
}

class _AccountNamePill extends StatelessWidget {
  final String label;
  const _AccountNamePill({required this.label});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
    );
  }
}

class _UsageGauge extends StatelessWidget {
  final double ratio;
  final String percentLabel;
  final String usedLabel;
  final String totalLabel;
  final Color color;
  const _UsageGauge({required this.ratio, required this.percentLabel, required this.usedLabel, required this.totalLabel, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasPercent = percentLabel.endsWith('%');
    final number = hasPercent ? percentLabel.substring(0, percentLabel.length - 1) : percentLabel;
    return SizedBox(
      width: 124,
      height: 108,
      child: Center(
        child: SizedBox(
          width: 108,
          height: 108,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: ratio,
                  strokeWidth: 8,
                  strokeCap: StrokeCap.round,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
              Positioned(
                top: 17,
                left: 12,
                right: 12,
                child: Text(
                  usedLabel,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                top: 53,
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      Colors.transparent,
                      theme.colorScheme.outlineVariant.withValues(alpha: 0.95),
                      Colors.transparent,
                    ]),
                  ),
                ),
              ),
              Positioned(
                bottom: 17,
                left: 12,
                right: 12,
                child: Text(
                  totalLabel,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Center(
                child: Text(
                  number,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 13,
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (hasPercent)
                Positioned(
                  left: 73,
                  top: 43,
                  child: Text(
                    '%',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _usageColor(double percent) {
  if (percent > 90) return const Color(0xFFDC3545);
  if (percent > 70) return const Color(0xFFF0B429);
  return const Color(0xFF16A34A);
}
