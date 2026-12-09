import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../services/proxy_uri.dart';
import '../state/app_state.dart';
import 'app_toast.dart';
import 'prefs.dart';

/// Editor for VLESS share links, including transport, TLS and Reality parameters.
class V2rayConfigEditorPage extends StatefulWidget {
  final String subscriptionId;
  final ChainProxy config;

  const V2rayConfigEditorPage({
    super.key,
    required this.subscriptionId,
    required this.config,
  });

  @override
  State<V2rayConfigEditorPage> createState() => _V2rayConfigEditorPageState();
}

class _V2rayConfigEditorPageState extends State<V2rayConfigEditorPage> {
  late final ProxyUri _parsed;
  late final Map<String, TextEditingController> _fields;
  late String _transport;
  late String _security;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _parsed = ProxyUri.parse(widget.config.link);
    final rawTransport = (_parsed['type'] ?? 'tcp').toLowerCase();
    _transport = switch (rawTransport) {
      'splithttp' => 'xhttp',
      'tcp' || 'raw' || 'ws' || 'grpc' || 'xhttp' || 'httpupgrade' => rawTransport,
      _ => 'tcp',
    };
    final rawSecurity = (_parsed['security'] ?? 'none').toLowerCase();
    _security = rawSecurity == 'tls' || rawSecurity == 'reality' ? rawSecurity : 'none';
    _fields = {
      'name': TextEditingController(text: widget.config.name),
      'server': TextEditingController(text: _parsed.server),
      'port': TextEditingController(text: '${_parsed.port}'),
      'uuid': TextEditingController(text: _parsed['uuid'] ?? ''),
      'encryption': TextEditingController(text: _parsed['encryption'] ?? 'none'),
      'flow': TextEditingController(text: _parsed['flow'] ?? ''),
      'sni': TextEditingController(text: _parsed['sni'] ?? ''),
      'fingerprint': TextEditingController(text: _parsed['fp'] ?? 'chrome'),
      'alpn': TextEditingController(text: _parsed['alpn'] ?? ''),
      'minVersion': TextEditingController(text: _parsed['minVersion'] ?? 'default'),
      'maxVersion': TextEditingController(text: _parsed['maxVersion'] ?? 'default'),
      'ech': TextEditingController(text: _parsed['ech'] ?? ''),
      'pcs': TextEditingController(text: _parsed['pcs'] ?? ''),
      'publicKey': TextEditingController(text: _parsed['pbk'] ?? ''),
      'shortId': TextEditingController(text: _parsed['sid'] ?? ''),
      'spiderX': TextEditingController(text: _parsed['spx'] ?? ''),
      'host': TextEditingController(text: _parsed['host'] ?? ''),
      'path': TextEditingController(text: _parsed['path'] ?? '/'),
      'headerType': TextEditingController(text: _parsed['headerType'] ?? 'none'),
      'authority': TextEditingController(text: _parsed['authority'] ?? ''),
      'serviceName': TextEditingController(text: _parsed['serviceName'] ?? ''),
      'transportMode': TextEditingController(text: _parsed['mode'] ?? 'auto'),
    };
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _value(String key) => _fields[key]!.text.trim();

  void _save() {
    final server = _value('server');
    final port = int.tryParse(_value('port'));
    final uuid = _value('uuid');
    if (server.isEmpty || port == null || port < 1 || port > 65535 ||
        uuid.isEmpty) {
      AppToast.showSnackBar(context, const SnackBar(
        content: Text('Enter a valid server, port and VLESS UUID.'),
      ));
      return;
    }
    final params = Map<String, String>.of(_parsed.params)
      ..remove('uuid')
      ..remove('security')
      ..remove('type')
      ..remove('encryption')
      ..remove('flow')
      ..remove('sni')
      ..remove('fp')
      ..remove('alpn')
      ..remove('pbk')
      ..remove('sid')
      ..remove('spx')
      ..remove('host')
      ..remove('path')
      ..remove('headerType')
      ..remove('authority')
      ..remove('serviceName')
      ..remove('mode')
      ..remove('minVersion')
      ..remove('maxVersion')
      ..remove('ech')
      ..remove('pcs');

    void put(String key, String value) {
      if (value.isEmpty) {
        params.remove(key);
      } else {
        params[key] = value;
      }
    }

    put('type', _transport);
    put('security', _security == 'none' ? '' : _security);
    put('encryption', _value('encryption'));
    put('flow', _value('flow'));
    put('sni', _value('sni'));
    put('fp', _value('fingerprint'));
    put('alpn', _value('alpn'));
    if (_security == 'tls') {
      put('minVersion', _value('minVersion') == 'default' ? '' : _value('minVersion'));
      put('maxVersion', _value('maxVersion') == 'default' ? '' : _value('maxVersion'));
      put('ech', _value('ech'));
      put('pcs', _value('pcs'));
    }
    put('pbk', _value('publicKey'));
    put('sid', _value('shortId'));
    put('spx', _value('spiderX'));
    put('host', _value('host'));
    put('path', _value('path'));
    put('headerType', _value('headerType'));
    put('authority', _value('authority'));
    put('serviceName', _value('serviceName'));
    put('mode', _value('transportMode'));

    final link = Uri(
      scheme: 'vless',
      userInfo: uuid,
      host: server,
      port: port,
      queryParameters: params,
      fragment: _value('name'),
    ).toString();
    final updated = ChainProxy(
      id: widget.config.id,
      name: _value('name').isEmpty ? server : _value('name'),
      link: link,
    );
    setState(() => _saving = true);
    AppScope.read(context).updateV2rayConfig(widget.subscriptionId, updated);
    if (mounted) Navigator.of(context).pop();
  }

  static const _fingerprints = {
    'chrome': 'Chrome', 'firefox': 'Firefox', 'safari': 'Safari',
    'ios': 'iOS', 'android': 'Android', 'edge': 'Edge',
    '360': '360', 'qq': 'QQ', 'random': 'Random',
    'randomized': 'Randomized', 'unsafe': 'Unsafe',
  };
  static const _tlsVersions = {
    'default': 'Default', '1.0': 'TLS 1.0', '1.1': 'TLS 1.1',
    '1.2': 'TLS 1.2', '1.3': 'TLS 1.3',
  };

  Future<void> _selectOption(String key, String title, Map<String, String> options) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(title),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final entry in options.entries)
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
              onPressed: () => Navigator.of(dialogContext).pop(entry.key),
              child: Row(children: [
                Expanded(child: Text(entry.value, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 12.5))),
                if (_value(key) == entry.key)
                  const Icon(Icons.check_rounded, color: Color(0xFF16A36A), size: 18),
              ]),
            ),
        ],
      ),
    );
    if (selected != null && mounted) setState(() => _fields[key]!.text = selected);
  }

  Widget _choiceField(String key, String label, Map<String, String> options) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _selectOption(key, label, options),
          child: InputDecorator(
            decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.arrow_drop_down_rounded)),
            child: Text(options[_value(key)] ?? _value(key), style: Theme.of(context).textTheme.bodyMedium),
          ),
        ),
      );

  Widget _field(String key, String label, {
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _fields[key],
      maxLines: maxLines,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.48)),
        prefixIcon: const Icon(Symbols.tune_rounded),
      ),
    ),
  );

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SettingsCard(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: Column(children: children),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_parsed.protocol != 'vless') {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit config')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'The detailed editor currently supports VLESS links. Other protocols remain available for connection and will keep their original link unchanged.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit VLESS config'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            style: TextButton.styleFrom(foregroundColor: const Color(0xFF16A34A)),
            icon: const Icon(Symbols.save_rounded),
            label: const Text('Save'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          _section('General', [
            _field('name', 'Config Name'),
            _field('server', 'Server Address'),
            _field('port', 'Port', keyboardType: TextInputType.number),
            _field('uuid', 'UUID'),
            _field('encryption', 'Encryption', hint: 'none'),
            _field('flow', 'Flow', hint: 'xtls-rprx-vision'),
          ]),
          _section('Transport', [
            DropdownButtonFormField<String>(
              initialValue: _transport,
              decoration: const InputDecoration(labelText: 'Network'),
              items: const [
                DropdownMenuItem(value: 'tcp', height: 30, child: Text('TCP', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'raw', height: 30, child: Text('Raw', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'ws', height: 30, child: Text('WebSocket', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'grpc', height: 30, child: Text('gRPC', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'xhttp', height: 30, child: Text('XHTTP', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'httpupgrade', height: 30, child: Text('HTTP Upgrade', style: TextStyle(fontSize: 12.5))),
              ],
              onChanged: (value) => setState(() => _transport = value ?? 'tcp'),
            ),
            if (_transport == 'tcp' || _transport == 'raw') ...[
              DropdownButtonFormField<String>(
                initialValue: _value('headerType') == 'http' ? 'http' : 'none',
                decoration: const InputDecoration(labelText: 'Header Type'),
                items: const [
                  DropdownMenuItem(value: 'none', height: 30, child: Text('None', style: TextStyle(fontSize: 12.5))),
                  DropdownMenuItem(value: 'http', height: 30, child: Text('HTTP', style: TextStyle(fontSize: 12.5))),
                ],
                onChanged: (value) => setState(() {
                  _fields['headerType']!.text = value ?? 'none';
                }),
              ),
              if (_value('headerType') == 'http') ...[
                _field('host', 'HTTP Host'),
                _field('path', 'HTTP Path'),
              ],
            ],
            if (_transport == 'ws' || _transport == 'httpupgrade') ...[
              _field('host', 'Host'),
              _field('path', 'Path'),
            ],
            if (_transport == 'grpc') ...[
              _field('authority', 'Authority'),
              _field('serviceName', 'Service Name'),
              _field('transportMode', 'gRPC Mode', hint: 'gun or multi'),
            ],
            if (_transport == 'xhttp') ...[
              _field('host', 'Host'),
              _field('path', 'Path'),
              _field('transportMode', 'XHTTP Mode', hint: 'auto, packet-up or stream-up'),
            ],
          ]),
          _section('TLS & Reality', [
            DropdownButtonFormField<String>(
              initialValue: _security,
              decoration: const InputDecoration(labelText: 'Security'),
              items: const [
                DropdownMenuItem(
          height: 30,value: 'none', child: Text('None')),
                DropdownMenuItem(value: 'tls', height: 30, child: Text('TLS', style: TextStyle(fontSize: 12.5))),
                DropdownMenuItem(value: 'reality', height: 30, child: Text('Reality', style: TextStyle(fontSize: 12.5))),
              ],
              onChanged: (value) => setState(() => _security = value ?? 'none'),
            ),
            if (_security != 'none') ...[
              const SizedBox(height: 12),
              _field('sni', 'Server Name (SNI)'),
              _choiceField('fingerprint', 'Fingerprint', _fingerprints),
            ],
            if (_security == 'tls') ...[
              _field('alpn', 'ALPN', hint: 'h2,http/1.1'),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                title: const Text('Advanced Settings'),
                leading: const Icon(Icons.tune_rounded),
                children: [
                  _choiceField('minVersion', 'Minimum TLS Version', _tlsVersions),
                  _choiceField('maxVersion', 'Maximum TLS Version', _tlsVersions),
                  _field('ech', 'ECH Config List', hint: 'udp://1.1.1.1 or Base64 ECHConfig', maxLines: 2),
                  _field('pcs', 'Certificate Pinning (SHA-256)', hint: 'SHA-256 certificate hash · comma-separated for multiple pins', maxLines: 2),
                ],
              ),
            ],
            if (_security == 'reality') ...[
              _field('publicKey', 'Reality Public Key'),
              _field('shortId', 'Reality Short ID'),
              _field('spiderX', 'Reality SpiderX', hint: '/'),
            ],
          ]),
          const SizedBox(height: 8),
          Center(
            child: SizedBox(
              width: 140,
              height: 40,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                onPressed: _saving ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
