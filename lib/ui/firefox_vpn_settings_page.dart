import 'dart:async';
import 'dart:convert';

import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../services/vpn_channel.dart';

class FirefoxVpnSettingsPage extends StatelessWidget {
  const FirefoxVpnSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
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
                icon: Icons.person_outline_rounded,
                color: const Color(0xFF4285D4),
                title: 'Account',
                subtitle: 'Mozilla account sign-in and account status',
                onTap: () => _open(context, const _FirefoxAccountPage()),
              ),
              const Divider(height: 1, indent: 62),
              _FirefoxNavigationTile(
                icon: Icons.public_rounded,
                color: const Color(0xFF0D9488),
                title: 'Region',
                subtitle: 'Fastest location and supported countries',
                onTap: () => _open(context, const _FirefoxLocationPage()),
              ),
              const Divider(height: 1, indent: 62),
              _FirefoxNavigationTile(
                icon: Icons.cloud_outlined,
                color: const Color(0xFFF28C28),
                title: 'Cloudflare Worker',
                subtitle: 'Private relay for Mozilla control-plane requests',
                onTap: () => _open(context, const _FirefoxRelayPage()),
              ),
              const Divider(height: 1, indent: 62),
              _FirefoxNavigationTile(
                icon: Icons.dns_rounded,
                color: const Color(0xFF8B5CF6),
                title: 'DNS',
                subtitle: 'Resolvers used by the Firefox VPN core itself',
                onTap: () => _open(context, const _FirefoxDnsPage()),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => page),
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
    required this.title,
    required this.icon,
    required this.color,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        title: Row(
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(width: 9),
            Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Theme(
              data: theme.copyWith(
                listTileTheme: theme.listTileTheme.copyWith(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

class _FirefoxAccountPage extends StatefulWidget {
  const _FirefoxAccountPage();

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
            for (final account in _accounts) _FirefoxAccountCard(account: account),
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
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: const InputDecoration(
              labelText: 'Password',
              prefixIcon: Icon(Icons.lock_outline_rounded),
              border: OutlineInputBorder(),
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
  const _FirefoxAccountCard({required this.account});

  final Map<String, dynamic> account;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final email = account['email']?.toString() ?? 'Mozilla account';
    final status = account['status']?.toString() ?? 'unknown';
    final usage = account['usage'] is Map
        ? Map<String, dynamic>.from(account['usage'] as Map)
        : <String, dynamic>{};
    final remaining = usage['remaining_bytes'];
    final limit = usage['limit_bytes'];
    final unlimited = usage['unlimited'] == true;
    final usageText = unlimited
        ? 'Unlimited quota'
        : remaining is num && limit is num && limit > 0
            ? '${_formatBytes(limit - remaining)} used of ${_formatBytes(limit)}'
            : 'Usage not available';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          status == 'ready' ? Icons.check_circle_rounded : Icons.info_outline_rounded,
          color: status == 'ready' ? const Color(0xFF16A34A) : theme.colorScheme.secondary,
        ),
        title: Text(email, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${status.replaceAll('_', ' ')} · $usageText'),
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
  const _FirefoxLocationPage();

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
  const _FirefoxRelayPage();

  @override
  State<_FirefoxRelayPage> createState() => _FirefoxRelayPageState();
}

class _FirefoxRelayPageState extends State<_FirefoxRelayPage> {
  final _relay = TextEditingController();
  final _secret = TextEditingController();
  bool _enabled = false;
  bool _showSecret = false;
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  String? _message;
  bool _messageError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _relay.dispose();
    _secret.dispose();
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
      if (!mounted) return;
      setState(() {
        _relay.text = network['api_relay']?.toString() ?? '';
        _secret.text = network['api_relay_secret']?.toString() ?? '';
        _enabled = network['api_relay_enabled'] == true && _relay.text.isNotEmpty && _secret.text.isNotEmpty;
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

  Uri? _healthUri() {
    final uri = Uri.tryParse(_relay.text.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        (uri.hasPort && uri.port != 443)) {
      return null;
    }
    return uri.replace(path: '/health');
  }

  Future<void> _test() async {
    final uri = _healthUri();
    if (uri == null) {
      setState(() {
        _message = 'Enter a root HTTPS Worker URL without query parameters.';
        _messageError = true;
      });
      return;
    }
    setState(() {
      _testing = true;
      _message = null;
    });
    final client = http.Client();
    try {
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers['X-Relay-Secret'] = _secret.text.trim();
      final streamed = await client.send(request).timeout(const Duration(seconds: 12));
      final response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 12));
      Map? body;
      if (response.statusCode == 200) {
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map) body = decoded;
        } catch (_) {}
      }
      final ok = response.statusCode == 200 &&
          body?['relay'] == 'notdev-firefox' &&
          body?['version'] == 1 &&
          body?['ready'] == true;
      if (!mounted) return;
      setState(() {
        _testing = false;
        _message = ok
            ? 'Cloudflare Worker is reachable and its relay health check passed.'
            : response.statusCode != 200
                ? 'Worker returned HTTP ${response.statusCode}. Check the URL and secret.'
                : 'Worker health response did not match the expected relay protocol.';
        _messageError = !ok;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _message = 'Could not reach the Worker: $error';
        _messageError = true;
      });
    } finally {
      client.close();
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await VpnChannel.firefoxCommand(
        'saveSettings',
        data: {
          'apiRelay': _relay.text.trim(),
          'apiRelaySecret': _secret.text.trim(),
          'apiRelayEnabled': _enabled,
        },
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Cloudflare Worker settings saved.';
        _messageError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = error.toString();
        _messageError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      title: 'Firefox VPN Cloudflare Worker',
      icon: Icons.cloud_outlined,
      color: const Color(0xFFF28C28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _FirefoxMessage(
            text: 'The Worker relays only Mozilla account, Guardian, and server-list control-plane requests. VPN browsing traffic never passes through this Worker. The shared relay pool is disabled.',
          ),
          const SizedBox(height: 12),
          if (_message != null) _FirefoxMessage(text: _message!, error: _messageError),
          if (_loading)
            const Center(child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ))
          else ...[
            TextField(
              controller: _relay,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Cloudflare Worker URL',
                hintText: 'https://your-worker.workers.dev',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.link_rounded),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _secret,
              obscureText: !_showSecret,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Worker Secret',
                hintText: 'At least 32 random characters',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.key_rounded),
                suffixIcon: IconButton(
                  tooltip: _showSecret ? 'Hide secret' : 'Show secret',
                  icon: Icon(_showSecret ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showSecret = !_showSecret),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use Cloudflare Worker'),
              subtitle: const Text('Use the personal Worker for Firefox VPN control-plane requests'),
              value: _enabled,
              onChanged: (value) => setState(() => _enabled = value),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _testing ? null : _test,
              icon: _testing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.health_and_safety_rounded),
              label: Text(_testing ? 'Testing…' : 'Test Worker'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_rounded),
              label: Text(_saving ? 'Saving…' : 'Save Worker settings'),
            ),
            const SizedBox(height: 10),
            const _FirefoxMessage(
              text: 'The secret is stored in Firefox Core settings protected by Windows DPAPI and sent only in the X-Relay-Secret header. It is never included in the Worker URL or target URL. Use at least 32 random characters and never share it.',
            ),
          ],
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
  final _servers = TextEditingController();
  bool _fallback = true;
  bool _loading = true;
  bool _saving = false;
  String? _message;
  bool _messageError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _servers.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await VpnChannel.firefoxCommand('settings');
      final config = result['config'] is Map
          ? Map<String, dynamic>.from(result['config'] as Map)
          : <String, dynamic>{};
      final dns = config['dns'] is Map
          ? Map<String, dynamic>.from(config['dns'] as Map)
          : <String, dynamic>{};
      final raw = dns['servers'];
      if (!mounted) return;
      setState(() {
        _servers.text = raw is List ? raw.map((e) => e.toString()).join('\n') : '';
        _fallback = dns['fallback_to_system'] != false;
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

  Future<void> _save() async {
    final values = _servers.text
        .split(RegExp(r'[\r\n,;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await VpnChannel.firefoxCommand(
        'saveSettings',
        data: {
          'dnsServers': values,
          'dnsFallback': _fallback,
        },
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Firefox VPN DNS settings saved.';
        _messageError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = error.toString();
        _messageError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      title: 'Firefox VPN DNS',
      icon: Icons.dns_rounded,
      color: const Color(0xFF8B5CF6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _FirefoxMessage(
            text: 'These resolvers belong only to the Firefox VPN core and are separate from NotDev global DNS. Changing them does not alter NotDev DNS settings or other connection modes.',
          ),
          const SizedBox(height: 12),
          if (_message != null) _FirefoxMessage(text: _message!, error: _messageError),
          if (_loading)
            const Center(child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ))
          else ...[
            TextField(
              controller: _servers,
              minLines: 3,
              maxLines: 7,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'DNS resolvers',
                hintText: 'https://1.1.1.1/dns-query\ntls://1.1.1.1\n9.9.9.9',
                helperText: 'One resolver per line. Supports HTTPS, TLS, or IP[:port]. Leave empty to use the system resolver.',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Fallback to system DNS'),
              subtitle: const Text('Use Windows DNS only if every configured resolver fails'),
              value: _fallback,
              onChanged: (value) => setState(() => _fallback = value),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_rounded),
              label: Text(_saving ? 'Saving…' : 'Save DNS settings'),
            ),
          ],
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
