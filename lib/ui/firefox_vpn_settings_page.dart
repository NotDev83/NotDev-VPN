import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../services/vpn_channel.dart';
import 'app_toast.dart';

class FirefoxVpnSettingsPage extends StatefulWidget {
  const FirefoxVpnSettingsPage({super.key});
  @override
  State<FirefoxVpnSettingsPage> createState() => _FirefoxVpnSettingsPageState();
}

class _FirefoxVpnSettingsPageState extends State<FirefoxVpnSettingsPage> {
  Widget? _activePage;
  void _back() => setState(() => _activePage = null);
  void _open(Widget page) => setState(() => _activePage = page);

  @override
  Widget build(BuildContext context) {
    if (_activePage != null) return _activePage!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Text(
            'Firefox VPN runs as a separate local core. NotDev continues to manage TUN, Proxy mode, DNS policy, and routing.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _FirefoxNavigationTile(
                icon: Icons.tune_rounded,
                color: const Color(0xFF8B5CF6),
                title: 'Connection & DNS',
                subtitle: 'Dashboard port, DNS resolvers, and TLS fragmentation',
                onTap: () => _open(_FirefoxDnsPage(onBack: _back)),
              ),
              const Divider(height: 1, indent: 62),
              _FirefoxNavigationTile(
                icon: Icons.person_outline_rounded,
                color: const Color(0xFF4285D4),
                title: 'Account',
                subtitle: 'Mozilla accounts and account switching',
                onTap: () => _open(_FirefoxAccountPage(onBack: _back)),
              ),
              const Divider(height: 1, indent: 62),
              _FirefoxNavigationTile(
                icon: Icons.public_rounded,
                color: const Color(0xFFFF7139),
                title: 'Region',
                subtitle: 'Fastest location and supported countries',
                onTap: () => _open(_FirefoxLocationPage(onBack: _back)),
              ),
              const Divider(height: 1, indent: 62),
              _FirefoxNavigationTile(
                icon: Icons.cloud_outlined,
                color: const Color(0xFFF28C28),
                title: 'Cloudflare Relay',
                subtitle: 'Create, deploy, and test your private Mozilla relay',
                onTap: () => _open(_FirefoxRelayPage(onBack: _back)),
              ),
            ],
          ),
        ),
      ],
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
    return ListTile(
      minTileHeight: 68,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 21),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

class _FirefoxSubPage extends StatelessWidget {
  const _FirefoxSubPage({
    required this.onBack,
    required this.title,
    required this.icon,
    required this.color,
    required this.child,
  });

  final VoidCallback onBack;
  final String title;
  final IconData icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 12),
          child: Row(children: [
            IconButton(tooltip: 'Back to Firefox VPN', onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
            Icon(icon, color: color, size: 21),
            const SizedBox(width: 9),
            Expanded(child: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          ]),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Card(
              margin: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Theme(
                  data: theme.copyWith(
                    listTileTheme: theme.listTileTheme.copyWith(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FirefoxAccountPage extends StatefulWidget {
  const _FirefoxAccountPage({required this.onBack});
  final VoidCallback onBack;

  @override
  State<_FirefoxAccountPage> createState() => _FirefoxAccountPageState();
}

class _FirefoxAccountPageState extends State<_FirefoxAccountPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _answer = TextEditingController();
  List<Map<String, dynamic>> _accounts = [];
  Map<String, dynamic>? _session;
  Timer? _pollTimer;
  bool _loading = true;
  bool _busy = false;
  bool _polling = false;
  bool _showPassword = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _email.dispose();
    _password.dispose();
    _answer.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await VpnChannel.firefoxCommand('accounts');
      final list = result['accounts'];
      if (!mounted) return;
      setState(() {
        _accounts = list is List
            ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _activateAccount(String id) async {
    if (id.isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await VpnChannel.firefoxCommand("activateAccount", data: {"id": id});
      await _loadAccounts();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startSignIn() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your Mozilla account email and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await VpnChannel.firefoxCommand(
        'signInStart',
        data: {'email': _email.text.trim(), 'password': _password.text},
      );
      _password.clear();
      if (!mounted) return;
      setState(() {
        _session = result;
        _busy = false;
      });
      _startPolling();
    } catch (error) {
      _password.clear();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollSignIn());
  }

  Future<void> _pollSignIn() async {
    final session = _session;
    final id = session?['id'] as String?;
    if (id == null || _polling) return;
    _polling = true;
    try {
      final result = await VpnChannel.firefoxCommand('signInPoll', data: {'id': id});
      if (!mounted) return;
      setState(() => _session = result);
      final step = result['step']?.toString();
      if (step == 'done') {
        _pollTimer?.cancel();
        await _loadAccounts();
      } else if (step == 'failed' || step == 'cancelled') {
        _pollTimer?.cancel();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      _polling = false;
    }
  }

  Future<void> _submitAnswer() async {
    final id = _session?['id'] as String?;
    if (id == null || _answer.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final result = await VpnChannel.firefoxCommand(
        'signInAnswer',
        data: {'id': id, 'value': _answer.text.trim()},
      );
      _answer.clear();
      if (!mounted) return;
      setState(() {
        _session = result;
        _busy = false;
      });
      _startPolling();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _cancelSignIn() async {
    final id = _session?['id'] as String?;
    if (id == null) return;
    _pollTimer?.cancel();
    try {
      await VpnChannel.firefoxCommand('signInCancel', data: {'id': id});
    } catch (_) {}
    if (!mounted) return;
    setState(() => _session = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final step = _session?['step']?.toString() ?? '';
    final needsAnswer = step.startsWith('need_') && step != 'need_email_link';
    final captcha = _session?['captcha']?.toString();

    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Firefox VPN Account',
      icon: Icons.person_outline_rounded,
      color: const Color(0xFF4285D4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) _FirefoxMessage(text: _error!, error: true),
          if (_loading)
            const Center(child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ))
          else if (_accounts.isNotEmpty) ...[
            Text('Connected accounts', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final account in _accounts)
              _FirefoxAccountCard(account: account, busy: _busy, onActivate: () => _activateAccount(account["id"]?.toString() ?? "")),
            const SizedBox(height: 16),
          ] else ...[
            const _FirefoxMessage(text: 'No Mozilla account is connected yet. Sign in below to enable Firefox VPN.'),
            const SizedBox(height: 12),
          ],
          Text('Sign in to Mozilla', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            decoration: const InputDecoration(
              labelText: 'Email address',
              prefixIcon: Icon(Icons.email_outlined),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _password,
            obscureText: !_showPassword,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Password',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(_showPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded),
              ),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _busy ? null : _startSignIn(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _startSignIn,
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.login_rounded),
            label: Text(_busy ? 'Please wait…' : 'Sign in'),
          ),
          if (_session != null) ...[
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(Icons.verified_user_outlined, color: Color(0xFF0D9488)),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Mozilla verification', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
                    ]),
                    const SizedBox(height: 8),
                    Text(_session?['message']?.toString() ?? 'Waiting for Mozilla…'),
                    if (_session?['error'] != null) ...[
                      const SizedBox(height: 6),
                      Text(_session!['error'].toString(), style: TextStyle(color: theme.colorScheme.error)),
                    ],
                    if (captcha != null && captcha.startsWith('data:image/')) ...[
                      const SizedBox(height: 10),
                      Image.memory(base64Decode(captcha.substring(captcha.indexOf(',') + 1)), height: 110, fit: BoxFit.contain),
                    ],
                    if (needsAnswer) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _answer,
                        decoration: InputDecoration(
                          labelText: step == 'need_captcha' ? 'CAPTCHA answer' : 'Verification code',
                          border: const OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _busy ? null : _submitAnswer(),
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: _busy ? null : _submitAnswer,
                        child: const Text('Continue'),
                      ),
                    ],
                    if (step == 'need_email_link')
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('Open the verification link sent by Mozilla, then return here. This page will keep checking the sign-in status.'),
                      ),
                    if (step != 'done' && step != 'failed' && step != 'cancelled')
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _cancelSignIn,
                          icon: const Icon(Icons.close_rounded),
                          label: const Text('Cancel'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          const _FirefoxMessage(
            text: 'Firefox account tokens and stored credentials are protected with Windows DPAPI in the bundled core.',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _loading ? null : _loadAccounts,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Refresh accounts'),
          ),
        ],
      ),
    );
  }
}

class _FirefoxAccountCard extends StatelessWidget {
  const _FirefoxAccountCard({required this.account, required this.onActivate, required this.busy});
  final Map<String, dynamic> account;
  final VoidCallback onActivate;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final email = account['email']?.toString() ?? 'Mozilla account';
    final status = account['status']?.toString() ?? 'unknown';
    final active = account['active'] == true;
    final enabled = account['enabled'] != false;
    final canActivate = enabled && status == 'ready';
    final usage = account['usage'] is Map
        ? Map<String, dynamic>.from(account['usage'] as Map)
        : <String, dynamic>{};
    final remaining = usage['remaining_bytes'];
    final limit = usage['limit_bytes'];
    final unlimited = usage['unlimited'] == true;
    final usageText = unlimited
        ? 'Unlimited'
        : remaining is num && limit is num && limit > 0
            ? '${_formatBytes((limit - remaining).clamp(0, limit))} / ${_formatBytes(limit)}'
            : 'Usage not available';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          status == 'ready' ? Icons.check_circle_rounded : Icons.info_outline_rounded,
          color: status == 'ready' ? const Color(0xFF16A34A) : theme.colorScheme.secondary,
        ),
        title: Text(email, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${active ? 'Active · ' : ''}${status.replaceAll('_', ' ')}'),
              const Divider(height: 12),
              Text(usageText, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        trailing: active
            ? const Chip(avatar: Icon(Icons.check_rounded, size: 16), label: Text('Active'), visualDensity: VisualDensity.compact)
            : TextButton.icon(
                onPressed: busy || !canActivate ? null : onActivate,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('Switch'),
              ),
      ),
    );
  }
}

String _formatBytes(num value) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var amount = value.toDouble();
  var index = 0;
  while (amount >= 1024 && index < units.length - 1) {
    amount /= 1024;
    index++;
  }
  return '${amount.toStringAsFixed(index == 0 ? 0 : 1)} ${units[index]}';
}

class _FirefoxLocationPage extends StatefulWidget {
  const _FirefoxLocationPage({required this.onBack});
  final VoidCallback onBack;

  @override
  State<_FirefoxLocationPage> createState() => _FirefoxLocationPageState();
}

class _FirefoxLocationPageState extends State<_FirefoxLocationPage> {
  List<Map<String, dynamic>> _locations = [];
  String _selected = 'fastest';
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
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
              .map((e) => Map<String, dynamic>.from(e))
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
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _select(String selection) async {
    if (_saving) return;
    final country = selection.toLowerCase() == 'fastest'
        ? 'fastest'
        : selection.toUpperCase();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await VpnChannel.firefoxCommand('setLocation', data: {'country': country});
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem<String>(
        value: 'fastest',
        child: Row(
          children: [
            Icon(Icons.speed_rounded, color: Color(0xFF0D9488), size: 21),
            SizedBox(width: 10),
            Text('Fastest'),
          ],
        ),
      ),
      ..._locations.map((location) {
        final code = location['code'].toString().toUpperCase();
        final name = location['name']?.toString() ?? code;
        return DropdownMenuItem<String>(
          value: code.toLowerCase(),
          child: Row(
            children: [
              CountryFlag.fromCountryCode(
                code,
                theme: const ImageTheme(width: 28, height: 19),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              Text(
                code,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      }),
    ];

    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Firefox VPN Region',
      icon: Icons.public_rounded,
      color: const Color(0xFF0D9488),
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
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Region',
                prefixIcon: Icon(Icons.public_rounded),
                border: OutlineInputBorder(),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _selected,
                  isExpanded: true,
                  menuMaxHeight: 420,
                  items: items,
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) _select(value);
                        },
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${_locations.length} countries currently available from Mozilla',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (_saving) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
            ],
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _loading || _saving ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Reload locations'),
          ),
        ],
      ),
    );
  }
}

class _FirefoxRelayPage extends StatefulWidget {
  const _FirefoxRelayPage({required this.onBack});
  final VoidCallback onBack;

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
        RegExp(r'^/r/[a-f0-9]{16}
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
      await Process.start(
        'rundll32.exe',
        ['url.dll,FileProtocolHandler', _tokenTemplate().toString()],
        mode: ProcessStartMode.detached,
      );
      if (!mounted) return;
      setState(() {
        _message = 'Cloudflare token creation page opened. Create the token, copy it, and paste it below.';
        _messageError = false;
      });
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

    final client = http.Client();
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
      final accountName = account['name']?.toString() ?? 'Cloudflare account';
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
      AppToast.show(context, 'Worker deployed successfully in $accountName. The API Token was not saved.');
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
      setState(() { _relayEnabled = enabled; _message = enabled ? "Cloudflare Relay enabled." : "Cloudflare Relay disabled."; _messageError = false; });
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
      _message = 'Testing the private path, authentication, and Mozilla upstream…';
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
          health?['relay'] == 'notdev-firefox' &&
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
        _message = 'Connection test passed: private path, Secret authentication, Cloudflare Worker, and Mozilla upstream are reachable.';
        _messageError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _messageError = true;
      });
    } finally {
      client.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Firefox VPN Cloudflare Relay',
      icon: Icons.cloud_outlined,
      color: const Color(0xFFF28C28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Cloudflare Relay', style: TextStyle(fontWeight: FontWeight.w800))),
              Switch(value: _relayEnabled, onChanged: !_deployed || _loading ? null : _saveRelayEnabled),
            ],
          ),
          const SizedBox(height: 8),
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
            const SizedBox(height: 12),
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
            const SizedBox(height: 14),
            TextField(
              controller: _relay,
              readOnly: true,
              enableInteractiveSelection: true,
              decoration: InputDecoration(
                labelText: 'Your NotDev Worker URL',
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
            const SizedBox(height: 10),
            Center(
              child: OutlinedButton.icon(
                onPressed: _testing || !_deployed ? null : _test,
                icon: _testing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.health_and_safety_rounded),
                label: Text(_testing ? 'Testing…' : 'Test Connection'),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 14),
          const _FirefoxMessage(
            text: 'NotDev creates a separate Cloudflare Worker in your account. The API Token is used only to deploy the Worker and install its secrets; it is not saved. After deployment, you may revoke it. NotDev automatically creates a workers.dev subdomain if needed. The Worker relays Mozilla control-plane requests only, never normal VPN browsing traffic.',
          ),
          const SizedBox(height: 8),
          const _FirefoxMessage(
            text: 'Required token permissions: Workers Scripts Write and Account Settings Read. Restrict the token to the single Cloudflare account where you want to deploy.',
          ),
          const SizedBox(height: 8),
          const _FirefoxMessage(
            text: 'The random path and relay password are generated automatically and stored as Cloudflare Secret bindings. The app protects the relay password with Windows DPAPI. The Cloudflare API Token is never stored.',
          ),
        ],
      ),
    );
  }
}

class _FirefoxDnsPage extends StatefulWidget {
  const _FirefoxDnsPage({required this.onBack});
  final VoidCallback onBack;
  @override
  State<_FirefoxDnsPage> createState() => _FirefoxDnsPageState();
}

class _FirefoxDnsPageState extends State<_FirefoxDnsPage> {
  static const _dnsPresets = <String, String>{
    'Cloudflare · 1.1.1.1': '1.1.1.1',
    'Google · 8.8.8.8': '8.8.8.8',
    'Quad9 · 9.9.9.9': '9.9.9.9',
    'AdGuard · 94.140.14.14': '94.140.14.14',
  };
  final _servers = TextEditingController();
  final _port = TextEditingController(text: '11820');
  bool _fallback = true;
  bool _loading = true;
  bool _saving = false;
  bool _savingPort = false;
  bool _testingDns = false;
  String _helloSplit = 'auto';
  String? _message;
  bool _messageError = false;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _servers.dispose(); _port.dispose(); super.dispose(); }

  Future<void> _load() async {
    try {
      final settingsResult = await VpnChannel.firefoxCommand('settings');
      final portResult = await VpnChannel.firefoxCommand('dashboardPort');
      final config = settingsResult['config'] is Map
          ? Map<String, dynamic>.from(settingsResult['config'] as Map) : <String, dynamic>{};
      final dns = config['dns'] is Map
          ? Map<String, dynamic>.from(config['dns'] as Map) : <String, dynamic>{};
      final network = config['network'] is Map
          ? Map<String, dynamic>.from(config['network'] as Map) : <String, dynamic>{};
      final raw = dns['servers'];
      final servers = raw is List ? raw.map((e) => e.toString()).toList() : <String>[];
      if (servers.isEmpty) servers.addAll(['1.1.1.1', '8.8.8.8', '9.9.9.9']);
      if (!mounted) return;
      setState(() {
        _servers.text = servers.join('\n');
        _fallback = dns['fallback_to_system'] != false;
        _helloSplit = network['hello_split']?.toString() ?? 'auto';
        _port.text = portResult['port']?.toString() ?? '11820';
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _message = error.toString(); _messageError = true; });
    }
  }

  List<String> _serverValues() => _servers.text
      .split(RegExp(r'[\r\n,;]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  void _addPreset(String? value) {
    if (value == null) return;
    final values = _serverValues();
    if (!values.contains(value)) values.add(value);
    setState(() => _servers.text = values.join('\n'));
  }

  Future<void> _savePort() async {
    final port = int.tryParse(_port.text.trim());
    if (port == null || port < 1024 || port > 65535) {
      setState(() { _message = 'Enter a port between 1024 and 65535.'; _messageError = true; });
      return;
    }
    setState(() { _savingPort = true; _message = null; });
    try {
      await VpnChannel.firefoxCommand('setDashboardPort', data: {'port': port});
      if (!mounted) return;
      setState(() { _port.text = '$port'; _message = 'Dashboard port saved. Firefox Core will restart on this port when next needed.'; _messageError = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _message = error.toString(); _messageError = true; });
    } finally { if (mounted) setState(() => _savingPort = false); }
  }

  Future<void> _testDns() async {
    final values = _serverValues();
    if (values.isEmpty) {
      setState(() { _message = 'Add at least one DNS server before testing.'; _messageError = true; });
      return;
    }
    setState(() { _testingDns = true; _message = 'Testing configured DNS servers…'; _messageError = false; });
    final passed = <String>[];
    final failed = <String>[];
    for (final server in values) {
      try {
        await VpnChannel.firefoxCommand('testDns', data: {'server': server});
        passed.add(server);
      } catch (_) { failed.add(server); }
    }
    if (!mounted) return;
    setState(() {
      _testingDns = false;
      _message = [
        if (passed.isNotEmpty) 'Working: ${passed.join(', ')}',
        if (failed.isNotEmpty) 'Failed: ${failed.join(', ')}',
      ].join(' · ');
      _messageError = passed.isEmpty;
    });
  }

  Future<void> _save() async {
    final values = _serverValues();
    setState(() { _saving = true; _message = null; });
    try {
      await VpnChannel.firefoxCommand('saveSettings', data: {
        'dnsServers': values, 'dnsFallback': _fallback, 'helloSplit': _helloSplit,
      });
      if (!mounted) return;
      setState(() { _saving = false; _message = 'Connection & DNS settings saved.'; _messageError = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _saving = false; _message = error.toString(); _messageError = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Connection & DNS',
      icon: Icons.tune_rounded,
      color: const Color(0xFF8B5CF6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_message != null) _FirefoxMessage(text: _message!, error: _messageError),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else ...[
            Text('Local dashboard port', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: TextField(
                controller: _port, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Dashboard port', hintText: '11820', border: OutlineInputBorder()),
              )),
              const SizedBox(width: 8),
              FilledButton(onPressed: _savingPort ? null : _savePort, child: Text(_savingPort ? 'Saving…' : 'Save port')),
            ]),
            const SizedBox(height: 18),
            Text('DNS resolvers', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: null, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Quick add a DNS provider', border: OutlineInputBorder()),
              items: _dnsPresets.entries.map((entry) => DropdownMenuItem(value: entry.value, child: Text(entry.key))).toList(),
              onChanged: _addPreset,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _servers, minLines: 3, maxLines: 7, autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'DNS resolvers (manual or selected)',
                hintText: '1.1.1.1\n8.8.8.8\nhttps://1.1.1.1/dns-query\ntls://1.1.1.1',
                helperText: 'One resolver per line. Supports HTTPS, TLS, or IP[:port]. You can edit or remove any entry.',
                border: OutlineInputBorder(), alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero, title: const Text('Fallback to system DNS'),
              subtitle: const Text('Use Windows DNS only if every configured resolver fails'),
              value: _fallback, onChanged: (value) => setState(() => _fallback = value),
            ),
            const SizedBox(height: 8),
            Text('TLS Fragment', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _helloSplit, isExpanded: true,
              decoration: const InputDecoration(labelText: 'TLS ClientHello fragmentation', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'off', child: Text('Off')),
                DropdownMenuItem(value: 'auto', child: Text('Auto')),
                DropdownMenuItem(value: 'sni', child: Text('SNI')),
                DropdownMenuItem(value: 'first-byte', child: Text('First byte')),
                DropdownMenuItem(value: 'record', child: Text('TLS record')),
              ],
              onChanged: (value) => setState(() => _helloSplit = value ?? 'auto'),
            ),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _testingDns ? null : _testDns,
                icon: _testingDns ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.network_check_rounded),
                label: Text(_testingDns ? 'Testing DNS…' : 'Test DNS'),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_rounded),
                label: Text(_saving ? 'Saving…' : 'Save settings'),
              ),
            ]),
          ],
          const SizedBox(height: 10),
          const _FirefoxMessage(
            text: 'These DNS resolvers apply only to Firefox VPN Core and do not change NotDev global DNS. DNS-over-HTTPS, DNS-over-TLS, and UDP DNS can all be tested here.',
          ),
        ],
      ),
    );
  }
}

class _FirefoxMessage extends StatelessWidget {
  const _FirefoxMessage({required this.text, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = error ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error
            ? theme.colorScheme.errorContainer.withValues(alpha: 0.42)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(color: error ? theme.colorScheme.onErrorContainer : color),
      ),
    );
  }
}
).hasMatch(uri.path);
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
      await Process.start(
        'rundll32.exe',
        ['url.dll,FileProtocolHandler', _tokenTemplate().toString()],
        mode: ProcessStartMode.detached,
      );
      if (!mounted) return;
      setState(() {
        _message = 'Cloudflare token creation page opened. Create the token, copy it, and paste it below.';
        _messageError = false;
      });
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
      _message = 'Checking token and preparing your private Worker…';
      _messageError = false;
      _relay.text = '';
      _deployed = false;
    });

    final client = http.Client();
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

      if (mounted) setState(() => _message = 'Finding the authorized Cloudflare account…');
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
      final accountName = account['name']?.toString() ?? 'Cloudflare account';
      if (accountId == null || !RegExp(r'^[a-f0-9]{32}$').hasMatch(accountId)) {
        throw StateError('Cloudflare returned an invalid account identifier.');
      }

      final suffix = _randomHex(6);
      scriptName = 'firefox-$suffix';
      final relayPath = _randomHex(8);
      final relaySecret = _randomHex(32);

      if (mounted) setState(() => _message = 'Preparing the workers.dev address…');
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
          setState(() => _message = 'Creating your workers.dev subdomain automatically…');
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

      if (mounted) setState(() => _message = 'Uploading the NotDev Worker…');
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
      if (mounted) setState(() => _message = 'Applying encrypted Worker secrets…');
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

      if (mounted) setState(() => _message = 'Enabling the Worker endpoint…');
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
        _message = 'Worker deployed successfully in $accountName. The API Token was used only for deployment and is not saved.';
        _messageError = false;
      });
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
        _message = error.toString();
        _messageError = true;
      });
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
      setState(() { _relayEnabled = enabled; _message = enabled ? "Cloudflare Relay enabled." : "Cloudflare Relay disabled."; _messageError = false; });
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
      _message = 'Testing the private path, authentication, and Mozilla upstream…';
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
          health?['relay'] == 'notdev-firefox' &&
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
        _message = 'Connection test passed: private path, Secret authentication, Cloudflare Worker, and Mozilla upstream are reachable.';
        _messageError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _messageError = true;
      });
    } finally {
      client.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Firefox VPN Cloudflare Relay',
      icon: Icons.cloud_outlined,
      color: const Color(0xFFF28C28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Cloudflare Relay', style: TextStyle(fontWeight: FontWeight.w800))),
              Switch(value: _relayEnabled, onChanged: !_deployed || _loading ? null : _saveRelayEnabled),
            ],
          ),
          const SizedBox(height: 8),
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
            const SizedBox(height: 12),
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
            const SizedBox(height: 14),
            TextField(
              controller: _relay,
              readOnly: true,
              enableInteractiveSelection: true,
              decoration: InputDecoration(
                labelText: 'Your NotDev Worker URL',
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
            const SizedBox(height: 10),
            Center(
              child: OutlinedButton.icon(
                onPressed: _testing || !_deployed ? null : _test,
                icon: _testing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.health_and_safety_rounded),
                label: Text(_testing ? 'Testing…' : 'Test Connection'),
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 14),
          const _FirefoxMessage(
            text: 'NotDev creates a separate Cloudflare Worker in your account. The API Token is used only to deploy the Worker and install its secrets; it is not saved. After deployment, you may revoke it. NotDev automatically creates a workers.dev subdomain if needed. The Worker relays Mozilla control-plane requests only, never normal VPN browsing traffic.',
          ),
          const SizedBox(height: 8),
          const _FirefoxMessage(
            text: 'Required token permissions: Workers Scripts Write and Account Settings Read. Restrict the token to the single Cloudflare account where you want to deploy.',
          ),
          const SizedBox(height: 8),
          const _FirefoxMessage(
            text: 'The random path and relay password are generated automatically and stored as Cloudflare Secret bindings. The app protects the relay password with Windows DPAPI. The Cloudflare API Token is never stored.',
          ),
        ],
      ),
    );
  }
}

class _FirefoxDnsPage extends StatefulWidget {
  const _FirefoxDnsPage({required this.onBack});
  final VoidCallback onBack;
  @override
  State<_FirefoxDnsPage> createState() => _FirefoxDnsPageState();
}

class _FirefoxDnsPageState extends State<_FirefoxDnsPage> {
  static const _dnsPresets = <String, String>{
    'Cloudflare · 1.1.1.1': '1.1.1.1',
    'Google · 8.8.8.8': '8.8.8.8',
    'Quad9 · 9.9.9.9': '9.9.9.9',
    'AdGuard · 94.140.14.14': '94.140.14.14',
  };
  final _servers = TextEditingController();
  final _port = TextEditingController(text: '11820');
  bool _fallback = true;
  bool _loading = true;
  bool _saving = false;
  bool _savingPort = false;
  bool _testingDns = false;
  String _helloSplit = 'auto';
  String? _message;
  bool _messageError = false;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _servers.dispose(); _port.dispose(); super.dispose(); }

  Future<void> _load() async {
    try {
      final settingsResult = await VpnChannel.firefoxCommand('settings');
      final portResult = await VpnChannel.firefoxCommand('dashboardPort');
      final config = settingsResult['config'] is Map
          ? Map<String, dynamic>.from(settingsResult['config'] as Map) : <String, dynamic>{};
      final dns = config['dns'] is Map
          ? Map<String, dynamic>.from(config['dns'] as Map) : <String, dynamic>{};
      final network = config['network'] is Map
          ? Map<String, dynamic>.from(config['network'] as Map) : <String, dynamic>{};
      final raw = dns['servers'];
      final servers = raw is List ? raw.map((e) => e.toString()).toList() : <String>[];
      if (servers.isEmpty) servers.addAll(['1.1.1.1', '8.8.8.8', '9.9.9.9']);
      if (!mounted) return;
      setState(() {
        _servers.text = servers.join('\n');
        _fallback = dns['fallback_to_system'] != false;
        _helloSplit = network['hello_split']?.toString() ?? 'auto';
        _port.text = portResult['port']?.toString() ?? '11820';
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _message = error.toString(); _messageError = true; });
    }
  }

  List<String> _serverValues() => _servers.text
      .split(RegExp(r'[\r\n,;]+')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  void _addPreset(String? value) {
    if (value == null) return;
    final values = _serverValues();
    if (!values.contains(value)) values.add(value);
    setState(() => _servers.text = values.join('\n'));
  }

  Future<void> _savePort() async {
    final port = int.tryParse(_port.text.trim());
    if (port == null || port < 1024 || port > 65535) {
      setState(() { _message = 'Enter a port between 1024 and 65535.'; _messageError = true; });
      return;
    }
    setState(() { _savingPort = true; _message = null; });
    try {
      await VpnChannel.firefoxCommand('setDashboardPort', data: {'port': port});
      if (!mounted) return;
      setState(() { _port.text = '$port'; _message = 'Dashboard port saved. Firefox Core will restart on this port when next needed.'; _messageError = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _message = error.toString(); _messageError = true; });
    } finally { if (mounted) setState(() => _savingPort = false); }
  }

  Future<void> _testDns() async {
    final values = _serverValues();
    if (values.isEmpty) {
      setState(() { _message = 'Add at least one DNS server before testing.'; _messageError = true; });
      return;
    }
    setState(() { _testingDns = true; _message = 'Testing configured DNS servers…'; _messageError = false; });
    final passed = <String>[];
    final failed = <String>[];
    for (final server in values) {
      try {
        await VpnChannel.firefoxCommand('testDns', data: {'server': server});
        passed.add(server);
      } catch (_) { failed.add(server); }
    }
    if (!mounted) return;
    setState(() {
      _testingDns = false;
      _message = [
        if (passed.isNotEmpty) 'Working: ${passed.join(', ')}',
        if (failed.isNotEmpty) 'Failed: ${failed.join(', ')}',
      ].join(' · ');
      _messageError = passed.isEmpty;
    });
  }

  Future<void> _save() async {
    final values = _serverValues();
    setState(() { _saving = true; _message = null; });
    try {
      await VpnChannel.firefoxCommand('saveSettings', data: {
        'dnsServers': values, 'dnsFallback': _fallback, 'helloSplit': _helloSplit,
      });
      if (!mounted) return;
      setState(() { _saving = false; _message = 'Connection & DNS settings saved.'; _messageError = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _saving = false; _message = error.toString(); _messageError = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Connection & DNS',
      icon: Icons.tune_rounded,
      color: const Color(0xFF8B5CF6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_message != null) _FirefoxMessage(text: _message!, error: _messageError),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else ...[
            Text('Local dashboard port', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: TextField(
                controller: _port, keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Dashboard port', hintText: '11820', border: OutlineInputBorder()),
              )),
              const SizedBox(width: 8),
              FilledButton(onPressed: _savingPort ? null : _savePort, child: Text(_savingPort ? 'Saving…' : 'Save port')),
            ]),
            const SizedBox(height: 18),
            Text('DNS resolvers', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: null, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Quick add a DNS provider', border: OutlineInputBorder()),
              items: _dnsPresets.entries.map((entry) => DropdownMenuItem(value: entry.value, child: Text(entry.key))).toList(),
              onChanged: _addPreset,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _servers, minLines: 3, maxLines: 7, autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'DNS resolvers (manual or selected)',
                hintText: '1.1.1.1\n8.8.8.8\nhttps://1.1.1.1/dns-query\ntls://1.1.1.1',
                helperText: 'One resolver per line. Supports HTTPS, TLS, or IP[:port]. You can edit or remove any entry.',
                border: OutlineInputBorder(), alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero, title: const Text('Fallback to system DNS'),
              subtitle: const Text('Use Windows DNS only if every configured resolver fails'),
              value: _fallback, onChanged: (value) => setState(() => _fallback = value),
            ),
            const SizedBox(height: 8),
            Text('TLS Fragment', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              initialValue: _helloSplit, isExpanded: true,
              decoration: const InputDecoration(labelText: 'TLS ClientHello fragmentation', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'off', child: Text('Off')),
                DropdownMenuItem(value: 'auto', child: Text('Auto')),
                DropdownMenuItem(value: 'sni', child: Text('SNI')),
                DropdownMenuItem(value: 'first-byte', child: Text('First byte')),
                DropdownMenuItem(value: 'record', child: Text('TLS record')),
              ],
              onChanged: (value) => setState(() => _helloSplit = value ?? 'auto'),
            ),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _testingDns ? null : _testDns,
                icon: _testingDns ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.network_check_rounded),
                label: Text(_testingDns ? 'Testing DNS…' : 'Test DNS'),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_rounded),
                label: Text(_saving ? 'Saving…' : 'Save settings'),
              ),
            ]),
          ],
          const SizedBox(height: 10),
          const _FirefoxMessage(
            text: 'These DNS resolvers apply only to Firefox VPN Core and do not change NotDev global DNS. DNS-over-HTTPS, DNS-over-TLS, and UDP DNS can all be tested here.',
          ),
        ],
      ),
    );
  }
}

class _FirefoxMessage extends StatelessWidget {
  const _FirefoxMessage({required this.text, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = error ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: error
            ? theme.colorScheme.errorContainer.withValues(alpha: 0.42)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(color: error ? theme.colorScheme.onErrorContainer : color),
      ),
    );
  }
}
