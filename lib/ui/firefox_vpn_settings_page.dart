import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:material_symbols_icons/material_symbols_icons.dart';

import '../services/vpn_channel.dart';
import '../services/cloudflare_client.dart';
import '../models/settings.dart';
import '../state/app_state.dart';
import 'app_toast.dart';
import 'firefox_signin_dialog.dart';
import 'flag_text.dart';
import 'prefs.dart';
import 'theme.dart';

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

class FirefoxVpnSettingsPage extends StatefulWidget {
  final void Function(String? title, IconData? icon, VoidCallback? back)? onSubpageChanged;
  const FirefoxVpnSettingsPage({super.key, this.onSubpageChanged});
  @override
  State<FirefoxVpnSettingsPage> createState() => _FirefoxVpnSettingsPageState();
}

class _FirefoxVpnSettingsPageState extends State<FirefoxVpnSettingsPage> {
  Widget? _activePage;
  void _back() {
    setState(() => _activePage = null);
    widget.onSubpageChanged?.call(null, null, null);
  }
  void _open(Widget page, String title, IconData icon) {
    setState(() => _activePage = page);
    widget.onSubpageChanged?.call(title, icon, _back);
  }

  @override
  Widget build(BuildContext context) {
    if (_activePage != null) return _activePage!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FirefoxSettingsCard(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          clipBehavior: Clip.antiAlias,
          child: _FirefoxNavigationTile(
            icon: Icons.tune_rounded,
            color: const Color(0xFF8B5CF6),
            title: 'Connection & DNS',
            subtitle: 'Dashboard port, DNS resolvers, and TLS fragmentation',
            onTap: () => _open(_FirefoxDnsPage(), 'Connection & DNS', Icons.tune_rounded),
          ),
        ),
        _FirefoxSettingsCard(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          clipBehavior: Clip.antiAlias,
          child: _FirefoxNavigationTile(
            icon: Icons.person_outline_rounded,
            color: const Color(0xFF4285D4),
            title: 'Account',
            subtitle: 'Mozilla accounts and account switching',
            onTap: () => _open(_FirefoxAccountPage(), 'Account', Icons.person_outline_rounded),
          ),
        ),
        _FirefoxSettingsCard(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          clipBehavior: Clip.antiAlias,
          child: _FirefoxNavigationTile(
            icon: Symbols.location_on_rounded,
            color: const Color(0xFF62B878),
            title: 'Region',
            subtitle: 'Fastest location and supported countries',
            onTap: () => _open(_FirefoxLocationPage(), 'Region', Icons.location_on_rounded),
          ),
        ),
        _FirefoxSettingsCard(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          clipBehavior: Clip.antiAlias,
          child: _FirefoxNavigationTile(
            icon: Icons.cloud_outlined,
            color: const Color(0xFFF28C28),
            title: 'Cloudflare Relay',
            subtitle: 'Create, deploy, and test your private Mozilla relay',
            onTap: () => _open(_FirefoxRelayPage(), 'Cloudflare Relay', Icons.cloud_outlined),
          ),
        ),
        const SizedBox(height: 12),
        _FirefoxSettingsCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('💡Note :'),
                const SizedBox(height: 5),
                Padding(
                  padding: const EdgeInsets.only(left: 58),
                  child: Text(
                    'Firefox VPN runs as a separate local core. NotDev continues to manage TUN, Proxy mode, DNS policy, and routing.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FirefoxSettingsCard extends StatelessWidget {
  const _FirefoxSettingsCard({
    // ignore: unused_element_parameter
    super.key,
    this.margin,
    this.color,
    this.clipBehavior,
    required this.child,
  });

  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Clip? clipBehavior;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = context
            .dependOnInheritedWidgetOfExactType<AppScope>()
            ?.notifier
            ?.device ??
        const DeviceSettings();
    return Padding(
      padding: margin ?? const EdgeInsets.all(4),
      child: CardBorderStyleOverlay(
        style: device.settingsCardBorderStyle,
        glowColor: cardGlowColor(device.settingsCardGlowColor, scheme.primary),
        radius: kCardRadius,
        strokeWidth: 0.75,
        child: Card(
          margin: EdgeInsets.zero,
          shape: roundedShape(
            kCardRadius,
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.75),
              width: 0.75,
            ),
          ),
          elevation: 0,
          color: color ??
              scheme.surfaceContainer.withValues(
                alpha: device.settingsCardsGlass ? 0.58 : 0.80,
              ),
          clipBehavior: clipBehavior ?? Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}

class _FirefoxNavigationTile extends StatelessWidget {
  const _FirefoxNavigationTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      mouseCursor: WidgetStateMouseCursor.clickable,
      borderRadius: BorderRadius.circular(13),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(child: Icon(icon, color: color, size: 22)),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.normal)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _FirefoxSubPage extends StatelessWidget {
  const _FirefoxSubPage({
    required this.child,
    this.wrapChildInCard = true,
  });

  final Widget child;
  final bool wrapChildInCard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = defaultTargetPlatform == TargetPlatform.android ? 1.1 : 1.0;
    final themedChild = Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(
          titleLarge: theme.textTheme.titleLarge?.copyWith(fontSize: 18 * f),
          titleMedium: theme.textTheme.titleMedium?.copyWith(fontSize: 14 * f),
          titleSmall: theme.textTheme.titleSmall?.copyWith(fontSize: 13 * f),
          bodyLarge: theme.textTheme.bodyLarge?.copyWith(fontSize: 13 * f),
          bodyMedium: theme.textTheme.bodyMedium?.copyWith(fontSize: 12.5 * f),
          bodySmall: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5 * f),
          labelLarge: theme.textTheme.labelLarge?.copyWith(fontSize: 12.5 * f),
          labelMedium: theme.textTheme.labelMedium?.copyWith(fontSize: 11.5 * f),
        ),
        listTileTheme: theme.listTileTheme.copyWith(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          visualDensity: VisualDensity.compact,
          mouseCursor: WidgetStateMouseCursor.clickable,
        ),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            enabledMouseCursor: WidgetStateMouseCursor.clickable,
            disabledMouseCursor: SystemMouseCursors.basic,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            enabledMouseCursor: WidgetStateMouseCursor.clickable,
            disabledMouseCursor: SystemMouseCursors.basic,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            enabledMouseCursor: WidgetStateMouseCursor.clickable,
            disabledMouseCursor: SystemMouseCursors.basic,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            enabledMouseCursor: WidgetStateMouseCursor.clickable,
            disabledMouseCursor: SystemMouseCursors.basic,
          ),
        ),
        switchTheme: theme.switchTheme.copyWith(
          mouseCursor: WidgetStateMouseCursor.clickable,
        ),
        visualDensity: VisualDensity.compact,
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: wrapChildInCard
                ? _FirefoxSettingsCard(
                    margin: EdgeInsets.fromLTRB(
                      isNarrowSettings(context) ? 8 : 12,
                      0,
                      isNarrowSettings(context) ? 8 : 12,
                      12,
                    ),
                    color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.80),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: EdgeInsets.all(
                        isNarrowSettings(context) ? 12 : 16,
                      ),
                      child: themedChild,
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: themedChild,
                  ),
          ),
        ),
      ],
    );
  }
}

class _FirefoxAccountPage extends StatefulWidget {
  const _FirefoxAccountPage();
  @override
  State<_FirefoxAccountPage> createState() => _FirefoxAccountPageState();
}

String _formatFirefoxBytes(int bytes) {
  if (bytes >= (1 << 30)) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= (1 << 20)) return '${(bytes / (1 << 20)).toStringAsFixed(0)} MB';
  return '${(bytes / (1 << 10)).toStringAsFixed(0)} KB';
}

class _FirefoxAccountPageState extends State<_FirefoxAccountPage> {
  List<Map<String, dynamic>> _accounts = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts({bool showLoading = true}) async {
    if (mounted && showLoading) setState(() { _loading = true; _error = null; });
    try {
      final result = await VpnChannel.firefoxCommand('accounts');
      final list = result['accounts'];
      final accounts = list is List
          ? list.whereType<Map>().map((e) => _normalizeFirefoxAccount(Map<String, dynamic>.from(e))).toList()
          : <Map<String, dynamic>>[];
      accounts.sort((a, b) {
        final ap = a['position'] is num ? (a['position'] as num).toInt() : 999999;
        final bp = b['position'] is num ? (b['position'] as num).toInt() : 999999;
        return ap.compareTo(bp);
      });
      if (!mounted) return;
      setState(() { _accounts = accounts; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _accountAction(String action, String id, {Map<String, dynamic>? data}) async {
    if (id.isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await VpnChannel.firefoxCommand(action, data: {'id': id, ...?data});
      await _loadAccounts(showLoading: false);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activateAccount(String id) => _accountAction('activateAccount', id);

  Future<void> _setAccountEnabled(String id, bool enabled) =>
      _accountAction('setAccountEnabled', id, data: {'enabled': enabled});

  Future<void> _refreshAccountQuota(String id) => _accountAction('refreshAccountQuota', id);

  Future<void> _moveAccount(String id, int direction) =>
      _accountAction('moveAccount', id, data: {'direction': direction});

  Future<void> _deleteAccount(String id, String email) async {
    if (_busy || id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Mozilla account?'),
        content: Text('Remove $email from Firefox VPN on this device?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE05252), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _accountAction('deleteAccount', id);
  }

  Future<void> _signInAgain(String email) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final added = await showFirefoxDirectSignInDialog(context, email: email);
      if (!mounted) return;
      await _loadAccounts();
      if (added == true && mounted) AppToast.show(context, 'Mozilla account re-authenticated successfully.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addAccount() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final added = await showFirefoxDirectSignInDialog(context);
      if (!mounted) return;
      await _loadAccounts();
      // The core may persist the new account a moment after sign-in
      // completes; retry briefly so its details actually appear.
      for (var i = 0; added == true && _accounts.isEmpty && i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        if (!mounted) return;
        await _loadAccounts(showLoading: false);
      }
      if (added == true && mounted) AppToast.show(context, 'Mozilla Account Successfully Added.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _FirefoxSubPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) _FirefoxMessage(text: _error!, error: true),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else if (_accounts.isEmpty)
            const _FirefoxMessage(text: 'No Mozilla account is connected yet.')
          else ...[
            Text('Connected accounts', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.normal)),
            const SizedBox(height: 8),
            for (var index = 0; index < _accounts.length; index++)
              _FirefoxAccountCard(
                account: _accounts[index],
                busy: _busy,
                first: index == 0,
                last: index == _accounts.length - 1,
                onActivate: () => _activateAccount(_accounts[index]['id']?.toString() ?? ''),
                onToggleEnabled: (value) => _setAccountEnabled(_accounts[index]['id']?.toString() ?? '', value),
                onMoveUp: () => _moveAccount(_accounts[index]['id']?.toString() ?? '', -1),
                onMoveDown: () => _moveAccount(_accounts[index]['id']?.toString() ?? '', 1),
                onRefresh: () => _refreshAccountQuota(_accounts[index]['id']?.toString() ?? ''),
                onSignInAgain: () => _signInAgain(_accounts[index]['email']?.toString() ?? ''),
                onDelete: () => _deleteAccount(_accounts[index]['id']?.toString() ?? '', _accounts[index]['email']?.toString() ?? 'this account'),
              ),
            const SizedBox(height: 16),
          ],
          Text('Add Mozilla account', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.normal)),
          const SizedBox(height: 8),
          Center(
            child: SizedBox(
              width: isNarrowSettings(context) ? double.infinity : 220,
              child: FilledButton.icon(
                onPressed: _busy ? null : _addAccount,
                icon: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.person_add_alt_1_rounded),
                label: Text(_busy ? 'Please wait…' : 'Add account'),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Enter your email and password in the secure in-app sign-in window. Verification stays in that window too.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          _FirefoxSettingsCard(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Need a New Account?',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text('To use Firefox VPN, you need a Firefox account.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 10),
                  Center(
                    child: SizedBox(
                      width: isNarrowSettings(context) ? double.infinity : 220,
                      child: FilledButton.icon(
                        onPressed: () => VpnChannel.openUrl('https://accounts.firefox.com'),
                        icon: const Icon(Icons.open_in_browser_rounded),
                        label: const Text('Create Account'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FirefoxAccountCard extends StatelessWidget {
  const _FirefoxAccountCard({
    required this.account,
    required this.busy,
    required this.first,
    required this.last,
    required this.onActivate,
    required this.onToggleEnabled,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRefresh,
    required this.onSignInAgain,
    required this.onDelete,
  });

  final Map<String, dynamic> account;
  final bool busy;
  final bool first;
  final bool last;
  final VoidCallback onActivate;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onRefresh;
  final VoidCallback onSignInAgain;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final email = account['email']?.toString() ?? 'Mozilla account';
    final active = account['active'] == true;
    final enabled = account['enabled'] != false;
    final status = account['status']?.toString() ?? 'unknown';
    final needsSignIn = status == 'reauth_required';
    final canActivate = enabled && status == 'ready' && !active;
    final reason = account['reason']?.toString() ?? '';
    final usage = account['usage'] is Map
        ? Map<String, dynamic>.from(account['usage'] as Map)
        : null;
    final unlimited = usage?['unlimited'] == true;
    final limit = usage?['limit_bytes'] is num ? (usage!['limit_bytes'] as num).toInt() : 0;
    final remaining = usage?['remaining_bytes'] is num ? (usage!['remaining_bytes'] as num).toInt() : 0;
    final usedPercentValue = account['used_percent'] is num
        ? (account['used_percent'] as num).toDouble()
        : (limit > 0 ? (limit - remaining) / limit : 0.0);
    final usedRatio = (usedPercentValue > 1 ? usedPercentValue / 100 : usedPercentValue).clamp(0.0, 1.0).toDouble();
    final resetAt = DateTime.tryParse(usage?['reset_at']?.toString() ?? '');
    return Opacity(
      opacity: enabled ? 1 : 0.62,
      child: _FirefoxSettingsCard(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 3),
                        Text(status.replaceAll('_', ' '), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  if (active)
                    const Chip(
                      avatar: Icon(Icons.check_rounded, size: 15),
                      label: Text('Active'),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    )
                  else if (needsSignIn)
                    TextButton(onPressed: busy ? null : onSignInAgain, child: const Text('Sign in again'))
                  else if (canActivate)
                    TextButton(onPressed: busy ? null : onActivate, child: const Text('Use now')),
                ],
              ),
              if (reason.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(reason, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
              if (unlimited)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text('Unlimited quota', style: theme.textTheme.bodySmall),
                )
              else if (usage != null && limit > 0) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: usedRatio,
                    minHeight: 6,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    valueColor: const AlwaysStoppedAnimation(Color(0xFF16A34A)),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${_formatFirefoxBytes(limit - remaining)} used of ${_formatFirefoxBytes(limit)}'
                  '${resetAt == null ? '' : ' · Resets ${resetAt.toLocal().toString().substring(0, 10)}'}',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Tooltip(
                    message: enabled ? 'Disable account' : 'Enable account',
                    child: CompactSwitchSlot(
                      alignment: Alignment.centerLeft,
                      child: Transform.scale(
                        scale: 0.5,
                        alignment: Alignment.centerLeft,
                        child: Switch(
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          value: enabled,
                          activeTrackColor: const Color(0xFF16A34A),
                          activeThumbColor: Colors.white,
                          onChanged: busy ? null : onToggleEnabled,
                        ),
                      ),
                    ),
                  ),
                  Text(enabled ? 'Enabled' : 'Disabled', style: theme.textTheme.bodySmall),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Move up',
                    visualDensity: VisualDensity.compact,
                    onPressed: busy || first ? null : onMoveUp,
                    icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    visualDensity: VisualDensity.compact,
                    onPressed: busy || last ? null : onMoveDown,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                  ),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: PopupMenuButton<String>(
                      tooltip: 'More account actions',
                      enabled: !busy,
                      onSelected: (value) {
                        if (value == 'refresh') onRefresh();
                        if (value == 'delete') onDelete();
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'refresh',
                          height: 40,
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          child: ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            contentPadding: EdgeInsets.symmetric(horizontal: 8),
                            minLeadingWidth: 24,
                            leading: Icon(Icons.sync_rounded, size: 18),
                            title: Text('Refresh quota', style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          height: 40,
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          child: ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            contentPadding: EdgeInsets.symmetric(horizontal: 8),
                            minLeadingWidth: 24,
                            leading: Icon(Icons.delete_outline_rounded, color: Color(0xFFE05252), size: 18),
                            title: Text('Delete account', style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FirefoxLocationPage extends StatefulWidget {
  const _FirefoxLocationPage();

  @override
  State<_FirefoxLocationPage> createState() => _FirefoxLocationPageState();
}

class _FirefoxLocationPageState extends State<_FirefoxLocationPage> {
  List<Map<String, dynamic>> _locations = [];
  String _selected = 'fastest';
  bool _loading = true;
  bool _saving = false;
  bool _pingLoading = false;
  String? _hoveredQuickPick;
  final ValueNotifier<Map<String, Map<String, dynamic>>> _pingResults = ValueNotifier({});
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pingResults.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        VpnChannel.firefoxCommand('locations'),
        VpnChannel.firefoxCommand('settings'),
      ]);
      final rawLocations = results[0]['locations'];
      final config = results[1]['config'] is Map
          ? Map<String, dynamic>.from(results[1]['config'] as Map)
          : <String, dynamic>{};
      final proxy = config['proxy'] is Map
          ? Map<String, dynamic>.from(config['proxy'] as Map)
          : <String, dynamic>{};
      final selected = (proxy['country']?.toString() ?? 'fastest').trim().toLowerCase();
      final locations = rawLocations is List
          ? rawLocations
              .whereType<Map>()
              .map((e) => _normalizeFirefoxAccount(Map<String, dynamic>.from(e)))
              .where((e) {
                final code = e['code']?.toString().toUpperCase() ?? '';
                return code.length == 2 && code != 'REC';
              })
              .toList()
          : <Map<String, dynamic>>[];
      locations.sort((a, b) =>
          (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? ''));
      final selectionExists = selected == 'fastest' ||
          locations.any((e) => e['code']?.toString().toLowerCase() == selected);
      if (!mounted) return;
      setState(() {
        _locations = locations;
        _selected = selectionExists ? selected : 'fastest';
        _pingResults.value = {
          for (final location in locations)
            if (location['ping_ms'] is num || location['ping_error'] != null)
              location['code'].toString().toUpperCase(): location,
        };
        _loading = false;
      });
      unawaited(_loadPings());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _loadPings() async {
    if (_pingLoading) return;
    setState(() => _pingLoading = true);
    try {
      final result = await VpnChannel.firefoxCommand('locationPings');
      final raw = result['locations'];
      if (raw is List) {
        final measured = <String, Map<String, dynamic>>{};
        for (final item in raw.whereType<Map>()) {
          final location = Map<String, dynamic>.from(item);
          final code = location['code']?.toString().toUpperCase() ?? '';
          if (code.length == 2) measured[code] = location;
        }
        if (!mounted) return;
        _pingResults.value = measured;
        setState(() {
          final merged = _locations.map((location) {
            final code = location['code']?.toString().toUpperCase() ?? '';
            final ping = measured[code];
            return ping == null ? location : {...location, ...ping};
          }).toList();
          num? latency(Map<String, dynamic> item) {
            final value = item['ping_ms'];
            return value is num && value > 0 ? value : null;
          }
          merged.sort((a, b) {
            final ap = latency(a);
            final bp = latency(b);
            if (ap != null && bp != null) return ap.compareTo(bp);
            if (ap != null) return -1;
            if (bp != null) return 1;
            return (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? '');
          });
          _locations = merged;
        });
      }
    } catch (error) {
      if (mounted) AppToast.show(context, error.toString());
    } finally {
      if (mounted) setState(() => _pingLoading = false);
    }
  }

  Future<void> _select(String selection) async {
    if (_saving) return;
    final country = selection.toLowerCase() == 'fastest'
        ? 'fastest'
        : selection.toUpperCase();
    final appState = AppScope.read(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final changed = _selected != selection.toLowerCase();
      await VpnChannel.firefoxCommand('setLocation', data: {'country': country});
      if (changed) appState.markFirefoxRegionChanged();
      if (!mounted) return;
      setState(() {
        _selected = selection.toLowerCase();
        _saving = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString();
      });
    }
  }

  Widget _quickPickTile(String code, String fallbackName, ThemeData theme) {
    final matchingLocations = _locations.where((item) => item['code']?.toString().toUpperCase() == code).toList();
    final location = matchingLocations.isEmpty ? null : matchingLocations.first;
    final name = location?['name']?.toString() ?? fallbackName;
    final selected = _selected == code.toLowerCase();
    final hovered = _hoveredQuickPick == code;
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredQuickPick = code),
      onExit: (_) => setState(() { if (_hoveredQuickPick == code) _hoveredQuickPick = null; }),
      child: Container(
        decoration: BoxDecoration(
          color: selected || hovered ? theme.colorScheme.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          borderRadius: BorderRadius.circular(9),
          onTap: _saving ? null : () => _select(code.toLowerCase()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                CountryFlagImage(countryCode: code, width: 26, height: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                ValueListenableBuilder<Map<String, Map<String, dynamic>>>(
                  valueListenable: _pingResults,
                  builder: (context, pings, _) {
                    final ping = pings[code]?['ping_ms'] ?? location?['ping_ms'];
                    final error = pings[code]?['ping_error'] ?? location?['ping_error'];
                    if (_pingLoading) {
                      return const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.7));
                    }
                    return Text(
                      ping is num && ping > 0 ? '${ping.toInt()} ms' : error != null ? 'Timeout' : '—',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: ping is num && ping > 0 ? const Color(0xFF16A34A) : theme.colorScheme.onSurfaceVariant,
                      ),
                    );
                  },
                ),

              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final regionValues = [
      'fastest',
      ..._locations.map(
        (location) => location['code'].toString().toLowerCase(),
      ),
    ];

    Widget regionOption(BuildContext optionContext, String value) {
      if (value == 'fastest') {
        return const Row(
          children: [
            Icon(Icons.speed_rounded, color: Color(0xFF0D9488), size: 21),
            SizedBox(width: 10),
            Text('Fastest', style: TextStyle(fontSize: 12.5)),
          ],
        );
      }

      final location = _locations.firstWhere(
        (entry) => entry['code'].toString().toLowerCase() == value,
      );
      final code = location['code'].toString().toUpperCase();
      final name = location['name']?.toString() ?? code;
      return Row(
        children: [
          CountryFlagImage(countryCode: code, width: 26, height: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              name,
              style: Theme.of(optionContext).textTheme.bodyMedium?.copyWith(fontSize: 12.5),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<Map<String, Map<String, dynamic>>>(
            valueListenable: _pingResults,
            builder: (context, pings, _) {
              final measured = pings[code];
              final ping = measured?['ping_ms'] ?? location['ping_ms'];
              final error = measured?['ping_error'] ?? location['ping_error'];
              if (_pingLoading) {
                return const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 1.7),
                );
              }
              final pingText = ping is num && ping > 0
                  ? '${ping.toInt()} ms'
                  : error != null
                      ? 'Timeout'
                      : '—';
              return Text(
                pingText,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: ping is num && ping > 0
                      ? const Color(0xFF16A34A)
                      : theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.normal,
                ),
              );
            },
          ),
        ],
      );
    }

    return _FirefoxSubPage(
      wrapChildInCard: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _FirefoxMessage(
            text: 'Countries are loaded dynamically from Mozilla Remote Settings. Fastest chooses the lowest-latency available location when Firefox VPN connects.',
          ),
          const SizedBox(height: 14),
          if (_error != null) _FirefoxMessage(text: _error!, error: true),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else ...[
            _FirefoxSettingsCard(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CompactDialogDropdown<String>(
                      value: _selected,
                      values: regionValues,
                      labelBuilder: (value) {
                        if (value == 'fastest') return 'Fastest';
                        final location = _locations.firstWhere(
                          (entry) => entry['code'].toString().toLowerCase() == value,
                        );
                        return location['name']?.toString() ??
                            location['code'].toString().toUpperCase();
                      },
                      optionBuilder: regionOption,
                      selectedBuilder: regionOption,
                      decoration: const InputDecoration(
                        labelText: 'Region',
                        prefixIcon: Icon(Symbols.location_on_rounded, color: Color(0xFF62B878)),
                        border: OutlineInputBorder(),
                      ),
                      enabled: !_saving,
                      onChanged: _select,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_locations.length} countries currently available from Mozilla',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _FirefoxSettingsCard(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Popular locations', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.normal)),
                    const SizedBox(height: 6),
                    _quickPickTile('DE', 'Germany', theme),
                    _quickPickTile('FR', 'France', theme),
                    _quickPickTile('NL', 'Netherlands', theme),
                    _quickPickTile('US', 'United States', theme),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Center(
            child: SizedBox(
              width: isNarrowSettings(context) ? double.infinity : 200,
              child: OutlinedButton.icon(
                onPressed: _loading || _saving ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reload locations'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FirefoxRelayPage extends StatefulWidget {
  const _FirefoxRelayPage();

  @override
  State<_FirefoxRelayPage> createState() => _FirefoxRelayPageState();
}

class _FirefoxRelayPageState extends State<_FirefoxRelayPage> {
  final _token = TextEditingController();
  final _relay = TextEditingController();
  String _relaySecret = '';
  bool _loading = true;
  bool _deploying = false;
  bool _testing = false;
  bool _deployed = false;
  bool _relayEnabled = false;
  bool _showToken = false;
  String? _message;
  bool _messageError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _token.dispose();
    _relay.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await VpnChannel.firefoxCommand('settings');
      final config = result['config'] is Map
          ? Map<String, dynamic>.from(result['config'] as Map)
          : <String, dynamic>{};
      final network = config['network'] is Map
          ? Map<String, dynamic>.from(config['network'] as Map)
          : <String, dynamic>{};
      final relay = network['api_relay']?.toString() ?? '';
      final secret = network['api_relay_secret']?.toString() ?? '';
      if (!mounted) return;
      setState(() {
        _relay.text = relay;
        _relaySecret = secret;
        _deployed = _isGeneratedRelayUrl(relay) && secret.length >= 32;
        _relayEnabled = network["api_relay_enabled"] == true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _message = error.toString();
        _messageError = true;
      });
    }
  }

  bool _isGeneratedRelayUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.host.toLowerCase().endsWith('.workers.dev') &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (!uri.hasPort || uri.port == 443) &&
        RegExp(r'^/r/(?:[a-f0-9]{16}|[a-f0-9]{64})$').hasMatch(uri.path);
  }

  Uri _tokenTemplate() {
    final permissions = jsonEncode([
      {'key': 'workers_scripts', 'type': 'edit'},
      {'key': 'account_settings', 'type': 'read'},
    ]);
    return Uri.https('dash.cloudflare.com', '/profile/api-tokens', {
      'permissionGroupKeys': permissions,
      'accountId': '*',
      'zoneId': 'all',
      'name': 'NotDev VPN Worker Deploy',
    });
  }

  Future<void> _createToken() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.windows) {
        await Process.start(
          'rundll32.exe',
          ['url.dll,FileProtocolHandler', _tokenTemplate().toString()],
          mode: ProcessStartMode.detached,
        );
      } else {
        await VpnChannel.openUrl(_tokenTemplate().toString());
      }
      if (!mounted) return;
      setState(() {
        _message = null;
        _messageError = false;
      });
      AppToast.show(context, 'Cloudflare token creation page opened. Create it, then paste it here.');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = 'Could not open Cloudflare: $error';
        _messageError = true;
      });
    }
  }

  String _randomHex(int byteCount) {
    final random = Random.secure();
    return List<int>.generate(byteCount, (_) => random.nextInt(256))
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Map<String, dynamic> _decodeCloudflareResponse(http.Response response) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      throw StateError('Cloudflare returned an unreadable response (HTTP ${response.statusCode}).');
    }
    if (decoded is! Map) {
      throw StateError('Cloudflare returned an unexpected response (HTTP ${response.statusCode}).');
    }
    final result = Map<String, dynamic>.from(decoded);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        result['success'] != true) {
      var detail = 'HTTP ${response.statusCode}';
      final errors = result['errors'];
      if (errors is List && errors.isNotEmpty && errors.first is Map) {
        detail = (errors.first as Map)['message']?.toString() ?? detail;
      }
      throw StateError('Cloudflare: $detail');
    }
    return result;
  }

  Future<Map<String, dynamic>> _cloudflareJson(
    http.Client client,
    String token,
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
  }) async {
    final request = http.Request(method, uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final streamed = await client.send(request).timeout(const Duration(seconds: 35));
    final response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 35));
    return _decodeCloudflareResponse(response);
  }

  Future<Map<String, dynamic>> _uploadWorker(
    http.Client client,
    String token,
    Uri uri,
    String source,
  ) async {
    final request = http.MultipartRequest('PUT', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    request.files.add(http.MultipartFile.fromString(
      'metadata',
      jsonEncode({
        'main_module': 'worker.mjs',
        'compatibility_date': DateTime.now().toUtc().toIso8601String().substring(0, 10),
        'bindings': <Map<String, dynamic>>[],
      }),
      contentType: MediaType('application', 'json'),
    ));
    request.files.add(http.MultipartFile.fromString(
      'worker.mjs',
      source,
      filename: 'worker.mjs',
      contentType: MediaType('application', 'javascript+module'),
    ));
    final streamed = await client.send(request).timeout(const Duration(seconds: 60));
    final response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 60));
    return _decodeCloudflareResponse(response);
  }

  Future<void> _deployWorker() async {
    final token = _token.text.trim();
    if (token.isEmpty) {
      setState(() {
        _message = 'First create an API Token in Cloudflare and paste it here.';
        _messageError = true;
      });
      return;
    }
    setState(() {
      _deploying = true;
      _message = null;
      _messageError = false;
      _relay.text = '';
      _deployed = false;
    });

    // Android: direct api.cloudflare.com times out; use the same
    // tunnel/ECH fallback routes as the Worker deploy. Windows unchanged.
    final http.Client client =
        defaultTargetPlatform == TargetPlatform.android
        ? CloudflareClient(preferTunnel: true)
        : http.Client();
    String? accountId;
    String? scriptName;
    var uploaded = false;
    try {
      final verify = await _cloudflareJson(
        client,
        token,
        'GET',
        Uri.https('api.cloudflare.com', '/client/v4/user/tokens/verify'),
      );
      final verifyResult = verify['result'] is Map
          ? Map<String, dynamic>.from(verify['result'] as Map)
          : <String, dynamic>{};
      if (verifyResult['status'] != 'active') {
        throw StateError('The Cloudflare API Token is not active.');
      }

      
      final accountsResponse = await _cloudflareJson(
        client,
        token,
        'GET',
        Uri.https('api.cloudflare.com', '/client/v4/accounts', {'per_page': '50'}),
      );
      final accounts = accountsResponse['result'];
      if (accounts is! List || accounts.isEmpty) {
        throw StateError('No Cloudflare account is accessible with this token. Check its account scope and permissions.');
      }
      if (accounts.length != 1) {
        throw StateError('More than one Cloudflare account is accessible. In the Cloudflare token form, restrict the token resource scope to the single account where you want NotDev to deploy, then retry.');
      }
      final account = Map<String, dynamic>.from(accounts.first as Map);
      accountId = account['id']?.toString();
      if (accountId == null || !RegExp(r'^[a-f0-9]{32}$').hasMatch(accountId)) {
        throw StateError('Cloudflare returned an invalid account identifier.');
      }

      final suffix = _randomHex(6);
      scriptName = 'firefox-$suffix';
      final relayPath = _randomHex(8);
      final relaySecret = _randomHex(32);

      
      final accountSubdomainUri = Uri.https(
        'api.cloudflare.com',
        '/client/v4/accounts/$accountId/workers/subdomain',
      );
      String accountSubdomain;
      try {
        final subdomainResponse = await _cloudflareJson(
          client, token, 'GET', accountSubdomainUri,
        );
        final subdomainResult = subdomainResponse['result'] is Map
            ? Map<String, dynamic>.from(subdomainResponse['result'] as Map)
            : <String, dynamic>{};
        accountSubdomain = subdomainResult['subdomain']?.toString() ?? '';
      } catch (error) {
        // A 404 means this account has no workers.dev subdomain yet.
        // Other failures (permissions, network, invalid token) must not be
        // hidden by trying a second API call.
        if (!error.toString().contains('HTTP 404')) rethrow;
        accountSubdomain = '';
      }
      if (accountSubdomain.isEmpty) {
        if (mounted) {
          
        }
        accountSubdomain = 'vpn-$suffix';
        final createdSubdomain = await _cloudflareJson(
          client,
          token,
          'PUT',
          accountSubdomainUri,
          body: {'subdomain': accountSubdomain},
        );
        final createdResult = createdSubdomain['result'] is Map
            ? Map<String, dynamic>.from(createdSubdomain['result'] as Map)
            : <String, dynamic>{};
        accountSubdomain = createdResult['subdomain']?.toString() ?? '';
        if (accountSubdomain.isEmpty) {
          throw StateError('Cloudflare did not confirm creation of the workers.dev subdomain.');
        }
      }
      if (!RegExp(r'^[a-z0-9-]{3,63}$').hasMatch(accountSubdomain)) {
        throw StateError('Cloudflare did not return a valid workers.dev subdomain.');
      }

      
      final workerSource = await rootBundle.loadString('worker/firefox-vpn/worker.js');
      final scriptUri = Uri.https(
        'api.cloudflare.com',
        '/client/v4/accounts/$accountId/workers/scripts/$scriptName',
      );
      await _uploadWorker(client, token, scriptUri, workerSource);
      uploaded = true;

      final secretsUri = Uri.https(
        'api.cloudflare.com',
        '/client/v4/accounts/$accountId/workers/scripts/$scriptName/secrets',
      );
      
      await _cloudflareJson(client, token, 'PUT', secretsUri, body: {
        'name': 'RELAY_PATH',
        'text': relayPath,
        'type': 'secret_text',
      });
      await _cloudflareJson(client, token, 'PUT', secretsUri, body: {
        'name': 'RELAY_SECRET',
        'text': relaySecret,
        'type': 'secret_text',
      });

      
      final scriptSubdomainUri = Uri.https(
        'api.cloudflare.com',
        '/client/v4/accounts/$accountId/workers/scripts/$scriptName/subdomain',
      );
      await _cloudflareJson(client, token, 'POST', scriptSubdomainUri, body: {
        'enabled': true,
        'previews_enabled': false,
      });

      final workerUrl = 'https://$scriptName.$accountSubdomain.workers.dev/r/$relayPath';
      await VpnChannel.firefoxCommand('saveSettings', data: {
        'apiRelay': workerUrl,
        'apiRelaySecret': relaySecret,
        'apiRelayEnabled': false,
      });

      if (!mounted) return;
      setState(() {
        _relay.text = workerUrl;
        _relaySecret = relaySecret;
        _deployed = true;
        _relayEnabled = false;
        _message = null;
        _messageError = false;
      });
      AppToast.show(context, 'Worker deployed successfully\nThe API Token was not saved');
    } catch (error) {
      if (uploaded && accountId != null && scriptName != null) {
        try {
          await _cloudflareJson(
            client,
            token,
            'DELETE',
            Uri.https(
              'api.cloudflare.com',
              '/client/v4/accounts/$accountId/workers/scripts/$scriptName',
              {'force': 'true'},
            ),
          );
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _deployed = false;
        _message = null;
        _messageError = true;
      });
      AppToast.show(context, error.toString());
    } finally {
      if (mounted) _token.clear();
      client.close();
      if (mounted) setState(() => _deploying = false);
    }
  }

  Future<void> _saveRelayEnabled(bool enabled) async {
    try {
      await VpnChannel.firefoxCommand("saveSettings", data: {"apiRelayEnabled": enabled});
      if (!mounted) return;
      setState(() { _relayEnabled = enabled; _message = null; _messageError = false; });
      AppToast.show(context, enabled ? "Cloudflare Relay enabled." : "Cloudflare Relay disabled.");
    } catch (error) {
      if (!mounted) return;
      setState(() { _message = error.toString(); _messageError = true; });
    }
  }

  Future<void> _test() async {
    if (!_isGeneratedRelayUrl(_relay.text) || _relaySecret.length < 32) {
      setState(() {
        _message = 'Deploy the Worker first. Its generated URL and credentials are not configured.';
        _messageError = true;
      });
      return;
    }
    setState(() {
      _testing = true;
      _message = null;
      _messageError = false;
    });
    final client = http.Client();
    try {
      final base = Uri.parse(_relay.text);
      final healthUri = base.replace(path: '${base.path}/health');
      final healthRequest = http.Request('GET', healthUri)
        ..followRedirects = false
        ..headers['X-Relay-Secret'] = _relaySecret;
      final healthStream = await client.send(healthRequest).timeout(const Duration(seconds: 12));
      final healthResponse = await http.Response.fromStream(healthStream).timeout(const Duration(seconds: 12));
      Map? health;
      if (healthResponse.statusCode == 200) {
        try {
          final decoded = jsonDecode(healthResponse.body);
          if (decoded is Map) health = decoded;
        } catch (_) {}
      }
      final healthOk = healthResponse.statusCode == 200 &&
          (health?['relay'] == 'firefox-vpn' || health?['relay'] == 'notdev-firefox') &&
          health?['version'] == 1 &&
          health?['ready'] == true;
      if (!healthOk) {
        throw StateError('Worker health check failed (HTTP ${healthResponse.statusCode}). Check the deployed Worker and its Secret bindings.');
      }

      final relayUri = base.replace(path: '${base.path}/v1/relay');
      final relayRequest = http.Request('GET', relayUri)
        ..followRedirects = false
        ..headers['X-Relay-Secret'] = _relaySecret
        ..headers['X-Relay-Target'] = 'https://accounts.firefox.com/';
      final relayStream = await client.send(relayRequest).timeout(const Duration(seconds: 15));
      final relayResponse = await http.Response.fromStream(relayStream).timeout(const Duration(seconds: 15));
      final upstreamOk = relayResponse.headers['x-notdev-relay'] == '1' &&
          relayResponse.statusCode < 500;
      if (!upstreamOk) {
        throw StateError('Worker authentication passed, but the Mozilla upstream check failed (HTTP ${relayResponse.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = null;
        _messageError = false;
      });
      AppToast.show(context, 'Connection test passed: Cloudflare Worker and Mozilla upstream are reachable.');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = null;
        _messageError = true;
      });
      AppToast.show(context, error.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget relayCard(Widget child) => _FirefoxSettingsCard(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(isNarrowSettings(context) ? 12 : 16),
        child: child,
      ),
    );

    return _FirefoxSubPage(
      wrapChildInCard: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          relayCard(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(child: Text('Cloudflare Relay', style: TextStyle(fontWeight: FontWeight.normal))),
                    CompactSwitchSlot(
                      child: Transform.scale(
                        scale: 0.5,
                        alignment: Alignment.centerRight,
                        child: Switch(
                          mouseCursor: WidgetStateMouseCursor.clickable,
                          value: _relayEnabled,
                          activeTrackColor: const Color(0xFF16A34A),
                          activeThumbColor: Colors.white,
                          onChanged: !_deployed || _loading ? null : _saveRelayEnabled,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_message != null) _FirefoxMessage(text: _message!, error: _messageError),
                if (_loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else ...[
                  TextField(
                    controller: _token,
                    obscureText: !_showToken,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Cloudflare API Token',
                      hintText: 'Paste the token generated by Cloudflare',
                      prefixIcon: const Icon(Icons.key_rounded),
                      suffixIcon: IconButton(
                        tooltip: _showToken ? 'Hide token' : 'Show token',
                        onPressed: () => setState(() => _showToken = !_showToken),
                        icon: Icon(_showToken ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _deploying ? null : _createToken,
                          icon: const Icon(Icons.open_in_new_rounded),
                          label: const Text('Create Token'),
                        ),
                        FilledButton.icon(
                          onPressed: _deploying || _token.text.trim().isEmpty ? null : _deployWorker,
                          icon: _deploying
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.rocket_launch_rounded),
                          label: Text(_deploying ? 'Deploying…' : 'Deploy Worker'),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!_loading)
            relayCard(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _relay,
                    readOnly: true,
                    enableInteractiveSelection: true,
                    decoration: InputDecoration(
                      labelText: 'Your private Worker URL',
                      hintText: 'After deployment, the link will appear here. Please wait…',
                      helperText: 'Generated automatically. This address cannot be edited.',
                      prefixIcon: const Icon(Icons.link_rounded),
                      suffixIcon: IconButton(
                        tooltip: 'Copy Worker URL',
                        onPressed: _relay.text.isEmpty
                            ? null
                            : () => Clipboard.setData(ClipboardData(text: _relay.text)),
                        icon: const Icon(Icons.copy_rounded),
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: OutlinedButton.icon(
                      onPressed: _testing || !_deployed ? null : _test,
                      icon: _testing
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.health_and_safety_rounded),
                      label: Text(_testing ? 'Testing…' : 'Test Connection'),
                    ),
                  ),
                ],
              ),
            ),
          relayCard(
            Column(
              children: [
                const ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('How the private Relay works'),
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(12, 0, 12, 14),
                      child: Text('A separate Cloudflare Worker is deployed in your account. The API Token is used only for deployment and is not saved. The Worker relays Mozilla control-plane requests only; it never carries normal VPN browsing traffic.'),
                    ),
                  ],
                ),
                const Divider(height: 1),
                const ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Required Cloudflare permissions'),
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(12, 0, 12, 14),
                      child: Text('Workers Scripts Write and Account Settings Read. Restrict the token to the single Cloudflare account where you want to deploy.'),
                    ),
                  ],
                ),
                const Divider(height: 1),
                const ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('Security and stored credentials'),
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(12, 0, 12, 14),
                      child: Text('The random path and relay password are stored as Cloudflare Secret bindings. The app protects the relay password with Windows DPAPI. The Cloudflare API Token is never stored.'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FirefoxDnsPage extends StatefulWidget {
  const _FirefoxDnsPage();
  @override
  State<_FirefoxDnsPage> createState() => _FirefoxDnsPageState();
}

class _FirefoxDnsPageState extends State<_FirefoxDnsPage> {
  final _remoteDns = TextEditingController(text: 'https://8.8.8.8/dns-query');
  final _port = TextEditingController(text: '11820');
  bool _loading = true;
  bool _saving = false;
  String _helloSplit = 'auto';

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _remoteDns.dispose(); _port.dispose(); super.dispose(); }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        VpnChannel.firefoxCommand('settings'),
        VpnChannel.firefoxCommand('dashboardPort'),
      ]);
      final config = results[0]['config'] is Map
          ? Map<String, dynamic>.from(results[0]['config'] as Map)
          : <String, dynamic>{};
      final dns = config['dns'] is Map
          ? Map<String, dynamic>.from(config['dns'] as Map)
          : <String, dynamic>{};
      final network = config['network'] is Map
          ? Map<String, dynamic>.from(config['network'] as Map)
          : <String, dynamic>{};
      final servers = dns['servers'];
      if (!mounted) return;
      setState(() {
        _remoteDns.text = servers is List && servers.isNotEmpty
            ? servers.first.toString()
            : 'https://8.8.8.8/dns-query';
        _helloSplit = network['hello_split']?.toString() ?? 'auto';
        _port.text = results[1]['port']?.toString() ?? '11820';
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      AppToast.show(context, error.toString());
    }
  }

  Future<void> _save() async {
    final dns = _remoteDns.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (dns.isEmpty) {
      AppToast.show(context, 'Enter a Remote DNS server.');
      return;
    }
    if (port == null || port < 1024 || port > 65535) {
      AppToast.show(context, 'Enter a dashboard port between 1024 and 65535.');
      return;
    }
    setState(() => _saving = true);
    try {
      await VpnChannel.firefoxCommand('setDashboardPort', data: {'port': port});
      await VpnChannel.firefoxCommand('saveSettings', data: {
        'dnsServers': [dns],
        'helloSplit': _helloSplit,
      });
      if (!mounted) return;
      AppToast.show(context, 'Firefox VPN settings saved.');
    } catch (error) {
      if (!mounted) return;
      AppToast.show(context, error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editTextValue(
    TextEditingController controller,
    String title, {
    String? hint,
    bool numeric = false,
  }) async {
    final editController = TextEditingController(text: controller.text);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        insetPadding: isNarrowSettings(dialogContext)
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
            : null,
        title: Text(title),
        content: SizedBox(
          width: isNarrowSettings(dialogContext)
              ? MediaQuery.sizeOf(dialogContext).width - 64
              : 400,
          child: TextField(
            controller: editController,
          autofocus: true,
          autocorrect: false,
          keyboardType: numeric ? TextInputType.number : TextInputType.text,
          inputFormatters: numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
          decoration: InputDecoration(
            hintText: hint,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
            onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(editController.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (defaultTargetPlatform == TargetPlatform.android) {
      // Disposing now crashes ('_dependents.isEmpty'): the dialog's
      // TextField is still in the tree during the pop animation.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => editController.dispose(),
      );
    } else {
      editController.dispose();
    }
    if (value == null || !mounted) return;
    setState(() => controller.text = value.trim());
    await _save();
  }

  Future<void> _editHelloSplit() async {
    const choices = {
      'off': 'Off',
      'auto': 'Auto',
      'sni': 'SNI',
      'first-byte': 'First byte',
      'record': 'TLS record',
    };
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('TLS ClientHello fragmentation'),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final entry in choices.entries)
            HoverableDialogOption(
              selected: _helloSplit == entry.key,
              onTap: () => Navigator.of(dialogContext).pop(entry.key),
              child: Row(
                children: [
                  Expanded(child: Text(entry.value, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 12.5))),
                  if (_helloSplit == entry.key)
                    const Icon(Icons.check_rounded, color: Color(0xFF16A36A)),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    setState(() => _helloSplit = selected);
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      wrapChildInCard: false,
      child: _loading
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          : SettingsCard(
              children: [
                ListTile(
                  leading: const Icon(Icons.dns_rounded),
                  title: const Text('Remote DNS'),
                  subtitle: Text(_remoteDns.text.isEmpty ? 'Not set' : _remoteDns.text),
                  onTap: _saving ? null : () => _editTextValue(
                    _remoteDns,
                    'Remote DNS',
                    hint: 'https://8.8.8.8/dns-query',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.settings_ethernet_rounded),
                  title: const Text('Local dashboard port'),
                  subtitle: Text(_port.text),
                  onTap: _saving ? null : () => _editTextValue(
                    _port,
                    'Local dashboard port',
                    hint: '11820',
                    numeric: true,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text('TLS ClientHello fragmentation'),
                  subtitle: Text(switch (_helloSplit) {
                    'off' => 'Off',
                    'sni' => 'SNI',
                    'first-byte' => 'First byte',
                    'record' => 'TLS record',
                    _ => 'Auto',
                  }),
                  onTap: _saving ? null : _editHelloSplit,
                ),
                if (_saving)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
              ],
            ),
    );
  }
}
class _FirefoxMessage extends StatefulWidget {
  const _FirefoxMessage({required this.text, this.error = false});

  final String text;
  final bool error;

  @override
  State<_FirefoxMessage> createState() => _FirefoxMessageState();
}

class _FirefoxMessageState extends State<_FirefoxMessage> {
  @override
  void initState() {
    super.initState();
    _notifyIfError();
  }

  @override
  void didUpdateWidget(covariant _FirefoxMessage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.error != widget.error) {
      _notifyIfError();
    }
  }

  void _notifyIfError() {
    if (!widget.error) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppToast.show(context, widget.text);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.error) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        widget.text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
