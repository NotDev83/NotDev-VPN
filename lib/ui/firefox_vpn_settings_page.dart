import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:material_symbols_icons/material_symbols_icons.dart';
import 'package:webview_windows/webview_windows.dart' as ww;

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
                icon: Symbols.location_on_rounded,
                color: const Color(0xFF62B878),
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
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              '💡Note : Firefox VPN runs as a separate local core. NotDev continues to manage TUN, Proxy mode, DNS policy, and routing.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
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
      minTileHeight: 44,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 18),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.normal)),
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
    this.wrapChildInCard = true,
  });

  final VoidCallback onBack;
  final String title;
  final IconData icon;
  final Color color;
  final Widget child;
  final bool wrapChildInCard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final themedChild = Theme(
      data: theme.copyWith(
        listTileTheme: theme.listTileTheme.copyWith(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          visualDensity: VisualDensity.compact,
        ),
      ),
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 12),
          child: Row(children: [
            IconButton(tooltip: 'Back to Firefox VPN', onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
            Icon(icon, color: color, size: 21),
            const SizedBox(width: 9),
            Expanded(child: Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.normal))),
          ]),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: wrapChildInCard
                ? Card(
                    margin: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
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

class _FxaWebChannel {
  _FxaWebChannel({required this.reply, required this.onSession});
  final void Function(String js) reply;
  final void Function(String email, String token) onSession;
  String _token = '';
  static final _tokenPattern = RegExp(r'^[0-9a-f]{64}$');

  static String hookJs(String post) => '''
(function () {
  if (window.__notdevFxaHooked) return;
  window.__notdevFxaHooked = true;
  var send = function (o) { try { $post } catch (e) {} };
  var onChannel = function (e) {
    var d = e.detail;
    if (typeof d === 'string') { try { d = JSON.parse(d); } catch (e) { return; } }
    if (d && d.message) send({ kind: 'webchannel', detail: d });
  };
  window.addEventListener('WebChannelMessageToChrome', onChannel);
  document.addEventListener('WebChannelMessageToChrome', onChannel);
  window.__notdevFxaReply = function (id, messageId, command, data) {
    var detail = { id: id, message: { messageId: messageId, command: command, data: data } };
    window.dispatchEvent(new CustomEvent('WebChannelMessageToContent', { detail: detail }));
    document.dispatchEvent(new CustomEvent('WebChannelMessageToContent', { detail: detail }));
  };
})();
''';

  void handle(Object? raw) {
    Object? value = raw;
    if (value is String) {
      try { value = jsonDecode(value); } on FormatException { return; }
    }
    if (value is! Map || value['kind'] != 'webchannel') return;
    final detail = value['detail'];
    if (detail is! Map) return;
    final id = detail['id'];
    final message = detail['message'];
    if (id is! String || message is! Map) return;
    final command = message['command'];
    final messageId = message['messageId'];
    if (command == 'fxaccounts:fxa_status') {
      _reply(id, messageId, command.toString(), {
        'capabilities': <String, Object?>{},
        'signedInUser': null,
      });
    } else if (command == 'fxaccounts:can_link_account') {
      _reply(id, messageId, command.toString(), {'ok': true});
    } else if (command == 'fxaccounts:login' || command == 'fxaccounts:oauth_login') {
      final data = message['data'];
      if (data is! Map) return;
      final token = data['sessionToken'] ?? data['token'];
      if (token is! String || !_tokenPattern.hasMatch(token) || token == _token) return;
      _token = token;
      final email = data['email'];
      onSession(email is String ? email : '', token);
    }
  }

  void _reply(String id, Object? messageId, String command, Object data) {
    reply('window.__notdevFxaReply(${jsonEncode(id)}, ${jsonEncode(messageId)}, '
        '${jsonEncode(command)}, ${jsonEncode(data)})');
  }
}

class _FirefoxBrowserSignInPage extends StatefulWidget {
  const _FirefoxBrowserSignInPage({required this.email});
  final String email;
  @override
  State<_FirefoxBrowserSignInPage> createState() => _FirefoxBrowserSignInPageState();
}

class _FirefoxBrowserSignInPageState extends State<_FirefoxBrowserSignInPage> {
  static bool _environmentReady = false;
  static int _proxyPort = 0;
  ww.WebviewController? _controller;
  StreamSubscription<Object?>? _messages;
  StreamSubscription<ww.LoadingState>? _loadingEvents;
  Timer? _pollTimer;
  String? _sessionId;
  String? _error;
  bool _loading = true;
  bool _proxyOpen = false;
  bool _processingSession = false;
  bool _polling = false;
  late final _channel = _FxaWebChannel(reply: _runJs, onSession: _gotSession);

  @override
  void initState() {
    super.initState();
    _initializeBrowser();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    final id = _sessionId;
    if (id != null) {
      unawaited(VpnChannel.firefoxCommand('signInCancel', data: {'id': id}).then<void>((_) {}, onError: (_) {}));
    }
    _messages?.cancel();
    _loadingEvents?.cancel();
    final controller = _controller;
    if (controller != null) unawaited(controller.dispose());
    if (_proxyOpen) {
      unawaited(VpnChannel.firefoxCommand('signInBrowserProxyClose').then<void>((_) {}, onError: (_) {}));
    }
    super.dispose();
  }

  String _loginUrl() => Uri.https('accounts.firefox.com', '/', {
    'context': 'fx_desktop_v3',
    'service': 'sync',
    'action': 'email',
    if (widget.email.trim().isNotEmpty) 'email': widget.email.trim(),
  }).toString();

  Future<void> _initializeBrowser() async {
    try {
      final proxyResult = await VpnChannel.firefoxCommand(
        'signInBrowserProxyOpen',
        data: {'port': _proxyPort},
      );
      final address = proxyResult['address']?.toString() ?? '';
      if (address.isEmpty) throw StateError('Mozilla sign-in proxy could not be started.');
      _proxyOpen = true;
      if (!_environmentReady) {
        try {
          await ww.WebviewController.initializeEnvironment(
            additionalArguments: '--proxy-server=$address',
          );
        } on PlatformException {
          // WebView2 environment may already exist after a hot restart.
        }
        _proxyPort = int.tryParse(address.substring(address.lastIndexOf(':') + 1)) ?? 0;
        _environmentReady = true;
      }
      final controller = ww.WebviewController();
      await controller.initialize();
      await controller.setBackgroundColor(Colors.white);
      await controller.setPopupWindowPolicy(ww.WebviewPopupWindowPolicy.sameWindow);
      await controller.setUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:145.0) Gecko/20100101 Firefox/145.0',
      );
      await controller.addScriptToExecuteOnDocumentCreated(
        _FxaWebChannel.hookJs('window.chrome.webview.postMessage(o);'),
      );
      _messages = controller.webMessage.listen(_channel.handle);
      _loadingEvents = controller.loadingState.listen((value) {
        if (mounted && value == ww.LoadingState.navigationCompleted) {
          setState(() => _loading = false);
        }
      });
      if (mounted) setState(() => _controller = controller);
      await controller.loadUrl(_loginUrl());
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  void _runJs(String js) {
    final controller = _controller;
    if (controller != null) unawaited(controller.executeScript(js));
  }

  Future<void> _gotSession(String email, String token) async {
    if (_processingSession || _sessionId != null) return;
    _processingSession = true;
    try {
      final result = await VpnChannel.firefoxCommand(
        'signInBrowser',
        data: {'email': email.isNotEmpty ? email : widget.email.trim(), 'session_token': token},
      );
      final id = result['id']?.toString();
      if (id == null || id.isEmpty) throw StateError('Mozilla sign-in session was not created.');
      if (!mounted) {
        await VpnChannel.firefoxCommand('signInCancel', data: {'id': id});
        return;
      }
      _sessionId = id;
      _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) => _pollSignIn());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
      _processingSession = false;
    }
  }

  Future<void> _pollSignIn() async {
    final id = _sessionId;
    if (id == null || _polling) return;
    _polling = true;
    try {
      final result = await VpnChannel.firefoxCommand('signInPoll', data: {'id': id});
      final step = result['step']?.toString() ?? '';
      if (step == 'done') {
        _pollTimer?.cancel();
        _sessionId = null;
        if (mounted) Navigator.of(context).pop(true);
      } else if (step == 'failed' || step == 'cancelled') {
        _pollTimer?.cancel();
        if (mounted) setState(() => _error = result['error']?.toString() ?? result['message']?.toString() ?? 'Mozilla sign-in failed.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: const Text('Mozilla Account Sign In')),
      body: Stack(
        children: [
          if (controller != null) Positioned.fill(child: ww.Webview(controller)),
          if (_loading)
            const Positioned(left: 0, right: 0, top: 0, child: LinearProgressIndicator()),
          if (_sessionId != null)
            const Positioned(
              left: 16, right: 16, bottom: 16,
              child: Card(child: Padding(
                padding: EdgeInsets.all(12),
                child: Row(children: [
                  SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 10),
                  Expanded(child: Text('Confirming your Mozilla account…')),
                ]),
              )),
            ),
          if (_error != null)
            Positioned(
              left: 12, right: 12, bottom: 12,
              child: Card(color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
            ),
        ],
      ),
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
  List<Map<String, dynamic>> _accounts = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await VpnChannel.firefoxCommand('accounts');
      final list = result['accounts'];
      final accounts = list is List
          ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      accounts.sort((a, b) {
        final activeOrder = (b['active'] == true ? 1 : 0).compareTo(a['active'] == true ? 1 : 0);
        if (activeOrder != 0) return activeOrder;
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

  Future<void> _activateAccount(String id) async {
    if (id.isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await VpnChannel.firefoxCommand('activateAccount', data: {'id': id});
      await _loadAccounts();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
    if (confirmed != true || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await VpnChannel.firefoxCommand('deleteAccount', data: {'id': id});
      await _loadAccounts();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startBrowserSignIn() async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'Enter your Mozilla account email.');
      return;
    }
    if (_busy) return;
    final existingIds = _accounts.map((e) => e['id']?.toString() ?? '').where((e) => e.isNotEmpty).toSet();
    setState(() { _busy = true; _error = null; });
    try {
      final added = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => _FirefoxBrowserSignInPage(email: email)),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      if (added == true) {
        await _loadAccounts();
        final addedAccounts = _accounts.where((account) {
          final id = account['id']?.toString() ?? '';
          return id.isNotEmpty && !existingIds.contains(id);
        }).toList();
        final addedAccount = addedAccounts.isEmpty ? null : addedAccounts.first;
        if (addedAccount != null && addedAccount['active'] != true) {
          await _activateAccount(addedAccount['id'].toString());
        }
        await _loadAccounts();
        if (mounted) AppToast.show(context, 'Mozilla Account Successfully Added.');
      } else {
        await _loadAccounts();
      }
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
      onBack: widget.onBack,
      title: 'Account',
      icon: Icons.person_outline_rounded,
      color: const Color(0xFF4285D4),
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
            for (final account in _accounts)
              _FirefoxAccountCard(
                account: account,
                busy: _busy,
                onActivate: () => _activateAccount(account['id']?.toString() ?? ''),
                onDelete: () => _deleteAccount(account['id']?.toString() ?? '', account['email']?.toString() ?? 'this account'),
              ),
            const SizedBox(height: 16),
          ],
          Text('Add Mozilla account', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.normal)),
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
            onSubmitted: (_) => _busy ? null : _startBrowserSignIn(),
          ),
          const SizedBox(height: 12),
          Center(
            child: SizedBox(
              width: 220,
              child: FilledButton.icon(
                onPressed: _busy ? null : _startBrowserSignIn,
                icon: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.open_in_browser_rounded),
                label: Text(_busy ? 'Please wait…' : 'Continue in Browser'),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your password and any verification are entered on Mozilla’s own sign-in page.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _FirefoxAccountCard extends StatelessWidget {
  const _FirefoxAccountCard({
    required this.account,
    required this.onActivate,
    required this.onDelete,
    required this.busy,
  });
  final Map<String, dynamic> account;
  final VoidCallback onActivate;
  final VoidCallback onDelete;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final email = account['email']?.toString() ?? 'Mozilla account';
    final active = account['active'] == true;
    final status = account['status']?.toString() ?? 'unknown';
    final canActivate = account['enabled'] != false && status == 'ready';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        dense: true,
        title: Text(email, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(status.replaceAll('_', ' ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (active)
              const Chip(
                avatar: Icon(Icons.check_rounded, size: 15),
                label: Text('Active'),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              )
            else
              TextButton(
                onPressed: busy || !canActivate ? null : onActivate,
                child: const Text('Switch'),
              ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Delete account',
              visualDensity: VisualDensity.compact,
              onPressed: busy ? null : onDelete,
              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFE05252), size: 20),
            ),
          ],
        ),
      ),
    );
  }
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

  Widget _quickPickTile(String code, String fallbackName, ThemeData theme) {
    final matchingLocations = _locations.where((item) => item['code']?.toString().toUpperCase() == code).toList();
    final location = matchingLocations.isEmpty ? null : matchingLocations.first;
    final name = location?['name']?.toString() ?? fallbackName;
    final selected = _selected == code.toLowerCase();
    final hovered = _hoveredQuickPick == code;
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredQuickPick = code),
      onExit: (_) => setState(() { if (_hoveredQuickPick == code) _hoveredQuickPick = null; }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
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
                CountryFlag.fromCountryCode(code, theme: const ImageTheme(width: 26, height: 18)),
                const SizedBox(width: 10),
                Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ValueListenableBuilder<Map<String, Map<String, dynamic>>>(
                  valueListenable: _pingResults,
                  builder: (context, pings, _) {
                    final ping = pings[code]?['ping_ms'] ?? location?['ping_ms'];
                    final error = pings[code]?['ping_error'] ?? location?['ping_error'];
                    if (_pingLoading && !(ping is num && ping > 0) && error == null) {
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
                if (selected) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 18),
                ],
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
              ValueListenableBuilder<Map<String, Map<String, dynamic>>>(
                valueListenable: _pingResults,
                builder: (context, pings, _) {
                  final measured = pings[code];
                  final ping = measured?['ping_ms'] ?? location['ping_ms'];
                  final error = measured?['ping_error'] ?? location['ping_error'];
                  if (_pingLoading && !(ping is num && ping > 0) && error == null) {
                    return const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 1.8));
                  }
                  final pingText = ping is num && ping > 0
                      ? '${ping.toInt()} ms'
                      : error != null ? 'Timeout' : '—';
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
          ),
        );
      }),
    ];

    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Region',
      icon: Symbols.location_on_rounded,
      wrapChildInCard: false,
      color: const Color(0xFF62B878),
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Region',
                        prefixIcon: Icon(Symbols.location_on_rounded, color: Color(0xFF62B878)),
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
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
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
              width: 200,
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
      await Process.start(
        'rundll32.exe',
        ['url.dll,FileProtocolHandler', _tokenTemplate().toString()],
        mode: ProcessStartMode.detached,
      );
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
    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Cloudflare Relay',
      icon: Icons.cloud_outlined,
      color: const Color(0xFFF28C28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Cloudflare Relay', style: TextStyle(fontWeight: FontWeight.normal))),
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
  final _remoteDns = TextEditingController(text: '1.1.1.1');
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
            : '1.1.1.1';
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

  @override
  Widget build(BuildContext context) {
    return _FirefoxSubPage(
      onBack: widget.onBack,
      title: 'Connection & DNS',
      icon: Icons.tune_rounded,
      color: const Color(0xFF8B5CF6),
      child: _loading
          ? const Center(child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _remoteDns,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Remote DNS',
                    hintText: '1.1.1.1',
                    prefixIcon: Icon(Icons.dns_rounded),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _port,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Local dashboard port',
                    hintText: '11820',
                    prefixIcon: Icon(Icons.settings_ethernet_rounded),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _helloSplit,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'TLS ClientHello fragmentation',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'off', child: Text('Off')),
                    DropdownMenuItem(value: 'auto', child: Text('Auto')),
                    DropdownMenuItem(value: 'sni', child: Text('SNI')),
                    DropdownMenuItem(value: 'first-byte', child: Text('First byte')),
                    DropdownMenuItem(value: 'record', child: Text('TLS record')),
                  ],
                  onChanged: (value) => setState(() => _helloSplit = value ?? 'auto'),
                ),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.save_rounded),
                    label: Text(_saving ? 'Saving…' : 'Save'),
                  ),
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
