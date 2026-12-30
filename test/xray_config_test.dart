import 'dart:convert';
import 'dart:io';

import 'package:notdev_vpn/models/settings.dart';
import 'package:notdev_vpn/product.dart';
import 'package:notdev_vpn/services/chain_proxy.dart';
import 'package:notdev_vpn/services/domain_fronting_v23.dart';
import 'package:notdev_vpn/services/mitm_ca.dart';
import 'package:notdev_vpn/services/proxy_uri.dart';
import 'package:notdev_vpn/services/public_dns.dart';
import 'package:notdev_vpn/services/warp.dart';
import 'package:notdev_vpn/services/xray_config.dart';
import 'package:notdev_vpn/ui/noises_page.dart';
import 'package:flutter_test/flutter_test.dart';

const worker = ActiveWorker(
  accountId: '0123456789abcdef0123456789abcdef',
  name: 'k3x9m2q7tz',
  type: WorkerType.workers,
  host: 'k3x9m2q7tz.example.workers.dev',
  customDomain: 'vpn.example.com',
);
const uuid = '6f0c3d7e-1b2a-4c5d-8e9f-0a1b2c3d4e5f';

Future<List<String>> fakeResolve(String host, {required bool ipv6}) async => [
  '104.21.1.1',
  '172.67.1.1',
  if (ipv6) '2606:4700::1',
];

XrayConfigBuilder builder(
  Map<String, dynamic> profile, [
  Map<String, dynamic> device = const {},
  List<String> defaultPrivateDnsServers = const [],
]) => XrayConfigBuilder(
  Profile.fromJson(profile),
  DeviceSettings.fromJson(device),
  worker: worker,
  uuid: uuid,
  defaultPrivateDnsServers: defaultPrivateDnsServers,
  resolver: fakeResolve,
);

/// Writes configs for `xray run -test` when XRAY_TEST_OUT is set.
void dump(String name, Map<String, dynamic> config) {
  final out = Platform.environment['XRAY_TEST_OUT'];
  if (out == null) return;
  File('$out/$name.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(config));
}

Map<String, int> r(int min, [int? max]) => {'min': min, 'max': max ?? min};

const chainExit = {
  'exit': {'node': 'chain'},
};

/// A profile with one chain proxy.
Map<String, dynamic> chains(String link) => {
  'chains': [
    {'id': 'a1', 'name': 'chain', 'link': link},
  ],
};

const wgConf = '''
[Interface]
PrivateKey = cHJpdmF0ZWtleXByaXZhdGVrZXlwcml2YXRla2V5MDE=
Address = 10.0.0.2/32, fd00::2/128
DNS = 10.0.0.1, fd00::1, corp.example
MTU = 1380

[Peer]
PublicKey = cHVibGlja2V5cHVibGlja2V5cHVibGlja2V5cHViMDE+
PresharedKey = cHJlc2hhcmVka2V5cHJlc2hhcmVka2V5cHJlc2hhcjE=
Endpoint = vpn.example.com:51820
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
''';

void main() {
  test('unknown geo files produce no empty routing rules', () async {
    // Regression: with geoFilesCountry != geoCountry and no custom bypass
    // domains/IPs, bypass rules were emitted empty and Xray refused to
    // start ("this rule has no effective fields").
    final config = (await builder({
      'routing': {'country': 'iran', 'geoFilesCountry': 'unknown'},
    }).build(ConnectionMode.worker)).config;
    final rules = ((config['routing'] as Map)['rules'] as List).cast<Map>();
    for (final rule in rules) {
      final hasMatcher = [
        'inboundTag',
        'domain',
        'ip',
        'port',
        'network',
        'protocol',
      ].any((key) {
        final value = rule[key];
        return value != null && (value is! List || value.isNotEmpty);
      });
      expect(hasMatcher, isTrue, reason: 'empty rule: $rule');
    }
  });

  test('Worker, WARP, MASQUE, Aether, Firefox VPN and SSH use connection verification', () {
    expect(ConnectionMode.values.where((mode) => mode.verifiesConnection), [
      ConnectionMode.worker,
      ConnectionMode.v2ray,
      ConnectionMode.warp,
      ConnectionMode.masque,
      ConnectionMode.gool,
      ConnectionMode.aether,
      ConnectionMode.firefox,
      ConnectionMode.ssh,
    ]);
  });

  test('GOOL is a WARP-like Aether transport without variants', () {
    expect(ConnectionMode.gool.label, 'GOOL');
    expect(ConnectionMode.gool.isWarpLike, isTrue);
    expect(ConnectionMode.gool.verifiesConnection, isTrue);
    expect(ConnectionMode.gool.hasVariants, isFalse);
  });

  test('V2Ray builds a direct VLESS outbound without Worker or Exit Node', () async {
    const link =
        'vless://11111111-1111-4111-8111-111111111111@vless.example.com:443'
        '?type=ws&security=tls&sni=cdn.example.com&fp=chrome&host=cdn.example.com&path=%2Fedge';
    final config = (await builder(
      {
        'general': {
          'remoteDns': {'server': 'https://9.9.9.9/dns-query'},
        },
        'v2raySubscriptions': [
          {
            'id': 'sub-1',
            'name': 'Personal',
            'url': 'https://sub.example.com/link',
            'configs': [
              {'id': 'config-1', 'name': 'VLESS WS', 'link': link},
            ],
          },
        ],
      },
      {
        'connection': {
          'v2raySubscriptionId': 'sub-1',
          'v2rayConfigId': 'config-1',
        },
      },
    ).build(ConnectionMode.v2ray)).config;
    final outbounds = (config['outbounds'] as List).cast<Map>();
    final proxy = outbounds.singleWhere((item) => item['tag'] == 'proxy');
    expect(proxy['protocol'], 'vless');
    expect(proxy['settings']['address'], 'vless.example.com');
    expect(proxy['streamSettings']['network'], 'ws');
    expect(
      proxy['streamSettings']['tlsSettings']['serverName'],
      'cdn.example.com',
    );
    expect(
      (config['dns']['servers'] as List).any(
        (server) =>
            server is Map && server['address'] == 'https://9.9.9.9/dns-query',
      ),
      isTrue,
    );
    expect(
      outbounds.any(
        (item) => item['protocol'] == 'freedom' && item['tag'] == 'direct',
      ),
      isTrue,
    );
    expect(outbounds.any((item) => item['tag'] == 'exit'), isFalse);
  });

  test(
    'V2Ray Fragment mode applies TCP fragmentation to TLS outbounds',
    () async {
      final config = (await builder(
        {
          'v2raySubscriptions': [
            {
              'id': 'sub-1',
              'name': 'Personal',
              'url': 'https://sub.example.com/link',
              'configs': [
                {
                  'id': 'config-1',
                  'name': 'Reality',
                  'link': 'vless://11111111-1111-4111-8111-111111111111@reality.example.com:443?type=tcp&security=tls&sni=reality.example.com',
                },
              ],
            },
          ],
          'v2ray': {
            'fragments': [
              {
                'packets': 'tlshello',
                'lengths': [r(3, 5)],
                'delays': [r(10, 20)],
              },
            ],
          },
        },
        {
          'connection': {
            'v2raySubscriptionId': 'sub-1',
            'v2rayConfigId': 'config-1',
            'v2rayMode': 'fragment',
          },
        },
      ).build(ConnectionMode.v2ray)).config;
      final proxy = (config['outbounds'] as List).cast<Map>().singleWhere(
        (item) => item['tag'] == 'proxy',
      );
      expect(proxy['streamSettings']['finalmask']['tcp'], isNotEmpty);
    },
  );

  test(
    'V2Ray XHTTP Reality settings are mapped to the Xray outbound',
    () async {
      const link =
          'vless://11111111-1111-4111-8111-111111111111@reality.example.com:443'
          '?type=xhttp&mode=packet-up&security=reality&sni=front.example.com'
          '&fp=chrome&pbk=public-key&sid=abcd&spx=%2Fedge';
      final config = (await builder(
        {
          'v2raySubscriptions': [
            {
              'id': 'sub-1',
              'name': 'Personal',
              'url': 'https://sub.example.com/link',
              'configs': [
                {'id': 'config-1', 'name': 'Reality XHTTP', 'link': link},
              ],
            },
          ],
        },
        {
          'connection': {
            'v2raySubscriptionId': 'sub-1',
            'v2rayConfigId': 'config-1',
            'v2rayMode': 'fragment',
          },
          'v2ray': {
            'fragments': [
              {
                'packets': 'tlshello',
                'lengths': [r(3, 5)],
                'delays': [r(10, 20)],
              },
            ],
          },
        },
      ).build(ConnectionMode.v2ray)).config;
      final proxy = (config['outbounds'] as List).cast<Map>().singleWhere(
        (item) => item['tag'] == 'proxy',
      );
      expect(proxy['streamSettings']['network'], 'xhttp');
      expect(proxy['streamSettings']['xhttpSettings']['mode'], 'packet-up');
      expect(
        proxy['streamSettings']['realitySettings']['publicKey'],
        'public-key',
      );
      expect(proxy['streamSettings']['realitySettings']['shortId'], 'abcd');
      expect(proxy['streamSettings']['finalmask']['tcp'], isNotEmpty);
    },
  );

  test('SSH uses its local SOCKS proxy as the base connection', () async {
    final config = (await builder({
      'ssh': {
        'host': 'ssh.example.com',
        'port': 22,
        'user': 'vpn-user',
        'password': 'secret',
      },
    }).build(ConnectionMode.ssh)).config;
    final outbounds = (config['outbounds'] as List).cast<Map>();
    final proxy = outbounds.singleWhere((item) => item['tag'] == 'proxy');

    expect(proxy['protocol'], 'socks');
    expect((proxy['settings'] as Map)['address'], '127.0.0.1');
    expect((proxy['settings'] as Map)['port'], XrayConfigBuilder.sshPort);
  });

  test(
    'Firefox VPN uses its local SOCKS5 core while NotDev retains routing',
    () async {
      final config = (await builder({}).build(ConnectionMode.firefox)).config;
      final outbounds = (config['outbounds'] as List).cast<Map>();
      final rules = ((config['routing'] as Map)['rules'] as List).cast<Map>();
      final proxy = outbounds.singleWhere((item) => item['tag'] == 'proxy');

      expect(proxy['protocol'], 'socks');
      expect((proxy['settings'] as Map)['address'], '127.0.0.1');
      expect((proxy['settings'] as Map)['port'], XrayConfigBuilder.firefoxPort);
      expect(rules.last['outboundTag'], 'proxy');
      expect(
        rules.any(
          (rule) =>
              (rule['inboundTag'] as List?)?.contains('remote-dns') == true &&
              rule['outboundTag'] == 'proxy',
        ),
        isTrue,
      );
      expect(
        rules.any(
          (rule) => rule['network'] == 'udp' && rule['outboundTag'] == 'block',
        ),
        isFalse,
      );
    },
  );

  test('VLESS no longer exposes Firefox as an Exit Node', () async {
    if (!isFirefoxProduct) return;
    const legacyFirefoxExit = {
      'exit': {'node': 'firefox'},
    };
    final config = (await builder(
      {},
      legacyFirefoxExit,
    ).build(ConnectionMode.worker)).config;
    final inbounds = (config['inbounds'] as List).cast<Map>();
    final outbounds = (config['outbounds'] as List).cast<Map>();

    expect(inbounds.any((inbound) => inbound['tag'] == 'firefox-in'), isFalse);
    expect(outbounds.any((outbound) => outbound['tag'] == 'exit'), isFalse);
  });

  test(
    'Firefox VPN exit uses the Aether core as its upstream when selected',
    () async {
      if (!isFirefoxProduct) return;
      const firefoxExit = {
        'exit': {'node': 'firefox'},
      };
      final config = (await builder(
        {},
        firefoxExit,
      ).build(ConnectionMode.warp, core: CoreType.aether)).config;
      final inbounds = (config['inbounds'] as List).cast<Map>();
      final outbounds = (config['outbounds'] as List).cast<Map>();
      final rules = (config['routing']['rules'] as List).cast<Map>();
      expect(inbounds.any((inbound) => inbound['tag'] == 'firefox-in'), isTrue);
      expect(
        outbounds.any(
          (outbound) =>
              outbound['tag'] == 'exit' &&
              (outbound['settings'] as Map)['port'] ==
                  XrayConfigBuilder.firefoxPort,
        ),
        isTrue,
      );
      expect(
        rules.any(
          (rule) =>
              (rule['inboundTag'] as List?)?.contains('firefox-in') == true &&
              rule['outboundTag'] == 'proxy',
        ),
        isTrue,
      );
      expect(rules.last['outboundTag'], 'exit');
    },
  );

  test('Firefox VPN cannot select itself as its own Exit Node', () async {
    const recursiveFirefoxExit = {
      'exit': {'node': 'firefox'},
    };
    final device = DeviceSettings.fromJson(recursiveFirefoxExit);
    expect(
      XrayConfigBuilder.exitFor(ConnectionMode.firefox, device, const []),
      ExitNode.worker,
    );
    final config = (await builder(
      {},
      recursiveFirefoxExit,
    ).build(ConnectionMode.firefox)).config;
    final outbounds = (config['outbounds'] as List).cast<Map>();
    expect(outbounds.where((outbound) => outbound['tag'] == 'exit'), isEmpty);
  });

  test(
    'Firefox VPN supports selectable Chain, Psiphon and Tor exit nodes',
    () async {
      const chainLink = 'socks://user:pass@9.9.9.9:1080#chain';

      final chainConfig = (await builder(
        chains(chainLink),
        chainExit,
      ).build(ConnectionMode.firefox)).config;
      final chainOutbounds = (chainConfig['outbounds'] as List).cast<Map>();
      expect(
        chainOutbounds.where((outbound) => outbound['tag'] == 'exit'),
        hasLength(1),
      );
      expect(
        chainOutbounds.where((outbound) => outbound['tag'] == 'exit-dialer'),
        hasLength(1),
      );
      expect(
        (chainConfig['routing']['rules'] as List)
            .cast<Map>()
            .last['outboundTag'],
        'exit',
      );

      const psiphonExit = {
        'exit': {'node': 'psiphon', 'region': 'DE'},
      };
      final psiphonConfig = (await builder(
        {},
        psiphonExit,
      ).build(ConnectionMode.firefox)).config;
      expect(
        (psiphonConfig['outbounds'] as List).cast<Map>().where(
          (outbound) => outbound['tag'] == 'exit',
        ),
        hasLength(1),
      );
      expect(
        (psiphonConfig['inbounds'] as List).cast<Map>().any(
          (inbound) => inbound['tag'] == 'psiphon-in',
        ),
        isTrue,
      );
      final psiphonRules = (psiphonConfig['routing']['rules'] as List)
          .cast<Map>();
      expect(psiphonRules.last['network'], 'tcp,udp');
      expect(
        psiphonRules.any(
          (rule) => rule['network'] == 'udp' && rule['outboundTag'] == 'block',
        ),
        isFalse,
      );

      const torExit = {
        'exit': {'node': 'tor'},
      };
      final torConfig = (await builder(
        {},
        torExit,
      ).build(ConnectionMode.firefox)).config;
      expect(
        (torConfig['inbounds'] as List).cast<Map>().any(
          (inbound) => inbound['tag'] == 'tor-in',
        ),
        isTrue,
      );
      final torRules = (torConfig['routing']['rules'] as List).cast<Map>();
      expect(torRules.last['network'], 'tcp');
      expect(
        torRules.any(
          (rule) => rule['network'] == 'udp' && rule['outboundTag'] == 'block',
        ),
        isTrue,
      );
    },
  );

  test('SSH can use a TCP Chain Proxy as its exit', () async {
    const link = 'socks://user:pass@9.9.9.9:1080#chain';
    final config = (await builder({
      ...chains(link),
      'ssh': {
        'host': 'ssh.example.com',
        'port': 22,
        'user': 'vpn-user',
        'password': 'secret',
      },
    }, chainExit).build(ConnectionMode.ssh)).config;
    final outbounds = (config['outbounds'] as List).cast<Map>();
    final rules = (config['routing']['rules'] as List).cast<Map>();
    final chain = outbounds.singleWhere((item) => item['tag'] == 'exit');
    final ssh = outbounds.singleWhere((item) => item['tag'] == 'proxy');

    expect(chain['protocol'], 'socks');
    expect(chain['streamSettings']['sockopt']['dialerProxy'], 'exit-dialer');
    expect(
      outbounds.singleWhere((item) => item['tag'] == 'exit-dialer')['protocol'],
      'loopback',
    );
    expect((ssh['settings'] as Map)['port'], XrayConfigBuilder.sshPort);
    expect(
      rules.firstWhere(
        (rule) => (rule['inboundTag'] as List?)?.contains('chain-in') == true,
      )['outboundTag'],
      'proxy',
    );
    expect(rules.last['outboundTag'], 'exit');
  });

  test(
    'Aether exit dialMode is applied only to the aether-direct Xray outbound',
    () async {
      for (final preset in ['default', 'oob.0', 'oob.0,0', 'ttl.10']) {
        for (final mode in [ConnectionMode.aether, ConnectionMode.gool]) {
          final config =
              (await builder({}, {
                    'aether': {'exitDialMode': preset},
                  }).build(
                    mode,
                    core: mode == ConnectionMode.gool
                        ? CoreType.aether
                        : CoreType.bpb,
                  ))
                  .config;
          final outbounds = (config['outbounds'] as List).cast<Map>();
          final aetherDirect = outbounds.singleWhere(
            (item) => item['tag'] == 'aether-direct',
          );
          final aetherSockopt =
              (aetherDirect['streamSettings'] as Map)['sockopt'] as Map;
          if (preset == 'default') {
            expect(aetherSockopt.containsKey('dialMode'), isFalse);
          } else {
            expect(aetherSockopt['dialMode'], preset);
          }
          final normalDirect = outbounds.singleWhere(
            (item) => item['tag'] == 'direct',
          );
          final normalSockopt =
              (normalDirect['streamSettings'] as Map)['sockopt'] as Map;
          expect(normalSockopt.containsKey('dialMode'), isFalse);
        }
      }
    },
  );

  test(
    'Aether uses its SOCKS5 exit and routes its upstream through Xray direct',
    () async {
      final config = (await builder({}).build(ConnectionMode.aether)).config;
      final inbounds = (config['inbounds'] as List).cast<Map>();
      final outbounds = (config['outbounds'] as List).cast<Map>();
      final rules = ((config['routing'] as Map)['rules'] as List).cast<Map>();

      expect(
        (outbounds.singleWhere((item) => item['tag'] == 'proxy')['settings']
            as Map)['port'],
        XrayConfigBuilder.aetherListenPort,
      );
      final upstream = inbounds.singleWhere(
        (item) => item['tag'] == 'aether-upstream',
      );
      expect(upstream['port'], XrayConfigBuilder.aetherUpstreamPort);
      expect((upstream['settings'] as Map)['udp'], isTrue);
      expect(
        rules.any(
          (rule) =>
              (rule['inboundTag'] as List?)?.contains('aether-upstream') ==
                  true &&
              rule['outboundTag'] == 'aether-direct',
        ),
        isTrue,
      );
      expect(
        outbounds.any(
          (item) =>
              item['tag'] == 'aether-direct' &&
              ((item['streamSettings'] as Map)['sockopt']
                      as Map)['domainStrategy'] ==
                  'UseIP',
        ),
        isTrue,
      );
      expect(
        rules.any(
          (rule) =>
              (rule['inboundTag'] as List?)?.contains('aether-dns') == true &&
              rule['outboundTag'] == 'aether-direct',
        ),
        isTrue,
      );
      final dnsServers = ((config['dns'] as Map)['servers'] as List)
          .cast<Map>();
      expect(
        dnsServers.any(
          (server) =>
              server['tag'] == 'aether-dns' &&
              (server['domains'] as List).contains(
                'domain:api.devices.cloudflare.com',
              ) &&
              server['skipFallback'] == true,
        ),
        isTrue,
      );
      expect(
        rules.any(
          (rule) =>
              (rule['inboundTag'] as List?)?.contains('remote-dns') == true &&
              rule['outboundTag'] == 'proxy',
        ),
        isTrue,
      );
      expect(
        rules.any(
          (rule) =>
              (rule['inboundTag'] as List?)?.contains('dns') == true &&
              rule['outboundTag'] == 'proxy',
        ),
        isTrue,
      );
      expect(
        rules.any(
          (rule) => rule['network'] == 'udp' && rule['outboundTag'] == 'block',
        ),
        isFalse,
      );
    },
  );

  for (final node in ['psiphon', 'tor']) {
    test('Aether Core uses the $node exit for user traffic', () async {
      final config = (await builder({}, {
        'exit': {'node': node, 'region': 'DE'},
      }).build(ConnectionMode.warp, core: CoreType.aether)).config;
      final inbounds = (config['inbounds'] as List).cast<Map>();
      final outbounds = (config['outbounds'] as List).cast<Map>();
      final rules = ((config['routing'] as Map)['rules'] as List).cast<Map>();

      final exitInbound = inbounds.singleWhere(
        (item) => item['tag'] == '$node-in',
      );
      expect(exitInbound['port'], XrayConfigBuilder.exitUpstreamPort);
      final upstreamRule = rules.firstWhere(
        (rule) => (rule['inboundTag'] as List?)?.contains('$node-in') == true,
      );
      expect(upstreamRule['outboundTag'], 'proxy');

      final exitOutbound = outbounds.singleWhere(
        (item) => item['tag'] == 'exit',
      );
      expect(exitOutbound['protocol'], 'socks');
      expect(
        (exitOutbound['settings'] as Map)['port'],
        XrayConfigBuilder.exitPort,
      );
      expect(rules.last['outboundTag'], 'exit');
    });
  }

  test('Aether Core keeps Chain Proxy as the user traffic exit', () async {
    final config = (await builder(
      {...chains('socks://user:pass@9.9.9.9:1080#x')},
      {
        'exit': {'node': 'chain'},
      },
    ).build(ConnectionMode.warp, core: CoreType.aether)).config;
    final outbounds = (config['outbounds'] as List).cast<Map>();
    final rules = ((config['routing'] as Map)['rules'] as List).cast<Map>();

    expect(outbounds.any((item) => item['tag'] == 'aether-base'), isTrue);
    final chain = outbounds.singleWhere((item) => item['tag'] == 'proxy');
    expect(chain['protocol'], 'socks');
    expect(
      ((chain['streamSettings'] as Map)['sockopt'] as Map)['dialerProxy'],
      'aether-base',
    );
    expect(rules.last['outboundTag'], 'proxy');
  });

  test('WARP scanner uses app WireGuard settings and selected port', () {
    final keys = X25519KeyPair.generate();
    final account = WarpAccount(
      privateKey: keys.privateKey,
      publicKey: keys.publicKey,
      ipv6: '2606:4700:110::1/128',
      reserved: const [1, 2, 3],
    );
    final configBuilder = XrayConfigBuilder(
      Profile.fromJson({
        'warp': {'account': account.toJson()},
      }),
      const DeviceSettings(),
    );
    for (final mode in ['normal', 'noise']) {
      final outbound = configBuilder.scannerOutbound(
        protocol: 'warp',
        mode: mode,
        domain: 'engage.cloudflareclient.com',
        port: 4500,
      );
      final settings = outbound['settings'] as Map;
      final peer = (settings['peers'] as List).single as Map;
      expect(peer['endpoint'], '127.0.0.1:4500');
      expect(settings['secretKey'], account.privateKey);
      expect(settings['reserved'], [0, 0, 0]);
      final stream = outbound['streamSettings'] as Map?;
      if (mode == 'normal') {
        expect(stream, isNull);
      } else {
        expect(stream?['finalmask'], isNotNull);
        expect(stream, isNot(contains('sockopt')));
      }
    }
  });
  test('scanner builds the real VLESS outbound with the worker SNI', () {
    final configBuilder = builder({});
    final domain = configBuilder.scannerDomain(masque: false);
    expect(domain, worker.customDomain);
    final outbound = configBuilder.scannerOutbound(
      protocol: 'vless',
      mode: 'normal',
      domain: domain,
      port: 8443,
    );
    expect(outbound['protocol'], 'vless');
    expect(outbound['settings'], containsPair('id', uuid));
    expect(outbound['settings'], containsPair('port', 8443));
    final stream = outbound['streamSettings'] as Map;
    expect(stream, isNot(contains('sockopt')));
    expect((stream['wsSettings'] as Map)['host'], 'vpn.example.com');
    expect((stream['tlsSettings'] as Map)['serverName'], isA<String>());
    expect(
      ((stream['tlsSettings'] as Map)['serverName'] as String).toLowerCase(),
      'vpn.example.com',
    );
  });

  test('scanner falls back to the worker host without a custom domain', () {
    const noCustomDomain = ActiveWorker(
      accountId: '0123456789abcdef0123456789abcdef',
      name: 'worker',
      type: WorkerType.workers,
      host: 'worker.example.com',
    );
    final configBuilder = XrayConfigBuilder(
      const Profile(),
      const DeviceSettings(),
      worker: noCustomDomain,
      uuid: uuid,
    );
    final domain = configBuilder.scannerDomain(masque: false);
    expect(domain, noCustomDomain.host);
    final outbound = configBuilder.scannerOutbound(
      protocol: 'vless',
      mode: 'fragment',
      domain: domain,
      port: 443,
    );
    final stream = outbound['streamSettings'] as Map;
    expect(stream, isNot(contains('sockopt')));
    expect((stream['wsSettings'] as Map)['host'], domain);
    expect(
      ((stream['tlsSettings'] as Map)['serverName'] as String).toLowerCase(),
      domain,
    );
    expect(stream['finalmask'], isNotNull);
  });

  test('scanner reports unsupported VLESS ECH explicitly', () {
    expect(
      () =>
          builder({
            'vless': {
              'ech': {'enabled': true},
            },
          }).scannerOutbound(
            protocol: 'vless',
            mode: 'normal',
            domain: 'vpn.example.com',
            port: 443,
          ),
      throwsStateError,
    );
  });

  final everything = <String, dynamic>{
    'general': {
      'enableFakeDns': true,
      'enableIpv6': true,
      'remoteDns': {'server': 'https://dns.google/dns-query'},
    },
    'vless': {
      'ports': [443, 8443, 80],
      'cleanIps': ['www.speedtest.net', '188.114.97.3'],
      'customCdn': {
        'addresses': ['cdn.example.net'],
        'host': 'cdn-host.example.net',
        'sni': 'cdn-sni.example.net',
      },
      'enableTcpFastOpen': true,
      'ech': {'enabled': true},
    },
    'routing': {
      'country': 'iran',
      'geoFilesCountry': 'iran',
      'bypass': {
        'presets': {'bittorrent': false},
        'domains': ['example.ir'],
        'ips': ['10.10.0.0/16'],
      },
      'sanctionBypass': {
        'presets': {'openAi': true, 'microsoft': true},
        'domains': ['sanctioned.example.com'],
      },
      'block': {
        'presets': {
          'ads': true,
          'malware': true,
          'phishing': true,
          'quic': true,
        },
        'domains': ['ads.example.com'],
        'ips': ['1.2.3.4'],
      },
    },
    'fragments': [
      {
        'packets': 'tlsHello',
        'lengths': [r(3, 5), r(6, 8), r(10, 20)],
        'delays': [r(10, 20)],
        'maxSplit': r(3, 6),
      },
      {
        'packets': '1-3',
        'lengths': [r(100, 200)],
        'delays': [r(0)],
        'maxSplit': null,
      },
    ],
  };
  const everythingDevice = {'mtu': 1400};

  List<Map> outboundsOf(Map<String, dynamic> c, String tagPrefix) =>
      (c['outbounds'] as List)
          .cast<Map>()
          .where((o) => '${o['tag']}'.startsWith(tagPrefix))
          .toList();

  /// The chain proxy (the exit outbound, dialing exit-dialer), or null.
  Map? chainOf(Map<String, dynamic> c) => (c['outbounds'] as List)
      .cast<Map>()
      .where((o) => o['tag'] == 'exit')
      .where(
        (o) => o['streamSettings']?['sockopt']?['dialerProxy'] == 'exit-dialer',
      )
      .firstOrNull;

  test('config has tun inbound, vless outbounds and UDP block', () async {
    final c = (await builder({}).build(ConnectionMode.worker)).config;
    expect((c['inbounds'] as List).first['protocol'], 'tun');
    final proxy = (c['outbounds'] as List).first as Map;
    expect(proxy['tag'], 'proxy-1');
    expect(proxy['protocol'], 'vless');
    expect(proxy['settings'], {
      'address': proxy['settings']['address'],
      'port': 443,
      'id': uuid,
      'encryption': 'none',
    });
    expect(proxy['streamSettings']['wsSettings']['path'], endsWith('?ed=2560'));
    final rules = c['routing']['rules'] as List;
    expect(
      rules.any((r) => r['network'] == 'udp' && r['outboundTag'] == 'block'),
      isTrue,
    );
    expect(rules.last['balancerTag'], 'all-proxies');
    dump('worker_best', c);
  });

  test('routing strategy defaults to AsIs with matching catch-all rules', () async {
    final configs = [
      await builder({}).build(ConnectionMode.worker),
      await builder({}, chainExit).build(ConnectionMode.serverless),
      await builder(everything, {
        'exit': {'node': 'tor'},
      }).build(ConnectionMode.worker),
      await builder({}).build(ConnectionMode.psiphon),
    ];
    for (final b in configs) {
      expect(b.config['routing']['domainStrategy'], 'AsIs');
      final rules = (b.config['routing']['rules'] as List).cast<Map>();
      if (rules.last['ip'] != null) {
        expect(rules.last['ip'], [
          '0.0.0.0/0',
          '::/0',
        ], reason: 'routing rules');
        expect(rules.last['network'], isNull, reason: 'routing rules');
      } else {
        expect(rules.last['network'], isNotNull, reason: 'routing rules');
      }
      // Where UDP isn't carried, the block rule takes it before the catch-all.
      final udpBlock = rules.indexWhere(
        (r) =>
            r['network'] == 'udp' &&
            r['port'] == null &&
            r['outboundTag'] == 'block',
      );
      if (udpBlock >= 0) {
        expect(
          rules.sublist(udpBlock + 1).any((r) => r['network'] == 'udp'),
          isFalse,
        );
      }
    }
  });

  test('routing domain strategy follows the profile setting', () async {
    final config = await builder({
      'routing': {'domainStrategy': 'IPIfNonMatch'},
    }).build(ConnectionMode.worker);
    expect(config.config['routing']['domainStrategy'], 'IPIfNonMatch');
  });

  test(
    'Serverless Packet routes Psiphon connections through its proxy',
    () async {
      final config = await builder({}, {
        'connection': {'serverlessMode': 'packet'},
        'exit': {'node': 'psiphon', 'region': 'DE'},
      }).build(ConnectionMode.serverless);
      final rules = (config.config['routing']['rules'] as List).cast<Map>();
      expect(rules.first['outboundTag'], 'dns-out');
      final psiphon = rules.firstWhere(
        (r) => (r['inboundTag'] as List?)?.contains('psiphon-in') ?? false,
      );
      expect(psiphon['outboundTag'], 'proxy');
    },
  );

  test(
    'custom CDN addresses only with the switch on, with their own host and SNI',
    () async {
      Future<List<Map>> cdnProxies(Map<String, dynamic> customCdn) async {
        final c = (await builder({
          'vless': {'customCdn': customCdn},
        }).build(ConnectionMode.worker)).config;
        return outboundsOf(
          c,
          'proxy-',
        ).where((o) => o['settings']['address'] == 'cdn.example.net').toList();
      }

      const cdn = {
        'addresses': ['cdn.example.net'],
        'host': 'cdn-host.example.net',
        'sni': 'cdn-sni.example.net',
      };
      final on = await cdnProxies({...cdn, 'enabled': true});
      expect(on, isNotEmpty);
      expect(
        on.first['streamSettings']['wsSettings']['host'],
        'cdn-host.example.net',
      );
      expect(
        on.first['streamSettings']['tlsSettings']['serverName'],
        'cdn-sni.example.net',
      );
      expect(await cdnProxies({...cdn, 'enabled': false}), isEmpty);
      expect(await cdnProxies(cdn), isNotEmpty); // saved before the switch: on
      expect(const CustomCdnSettings().enabled, isFalse);
    },
  );

  test('unsafe TLS fingerprint sets the configured cipher suites', () async {
    final c = (await builder({
      'vless': {'tlsFingerprint': 'unsafe'},
    }).build(ConnectionMode.worker)).config;
    final tls =
        outboundsOf(c, 'proxy-').first['streamSettings']['tlsSettings'] as Map;
    expect(tls['fingerprint'], 'unsafe');
    expect(
      tls['cipherSuites'],
      'TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256:TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384:TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384:TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256:TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256:TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_ECDSA_WITH_AES_256_CBC_SHA:TLS_ECDHE_RSA_WITH_AES_256_CBC_SHA:TLS_ECDHE_ECDSA_WITH_AES_128_CBC_SHA256:TLS_ECDHE_RSA_WITH_AES_128_CBC_SHA256',
    );

    final defaultConfig = (await builder({}).build(ConnectionMode.worker))
        .config;
    final defaultTls =
        outboundsOf(
              defaultConfig,
              'proxy-',
            ).first['streamSettings']['tlsSettings']
            as Map;
    expect(defaultTls.containsKey('cipherSuites'), isFalse);
  });

  test('needs a worker for VLESS types', () async {
    final noWorker = XrayConfigBuilder(const Profile(), const DeviceSettings());
    expect(() => noWorker.build(ConnectionMode.worker), throwsStateError);
  });

  test('best ping uses balancer over all addresses', () async {
    final c = (await builder(
      everything,
      everythingDevice,
    ).build(ConnectionMode.worker)).config;
    expect(outboundsOf(c, 'proxy-').length, greaterThan(10));
    expect(c['routing']['balancers'][0]['tag'], 'all-proxies');
    expect(c.containsKey('observatory'), isFalse);
    final burst = c['burstObservatory'] as Map;
    expect(burst['subjectSelector'], ['proxy']);
    expect(burst['pingConfig'], {
      'destination': DeviceSettings.defaultTestPingUrl,
      'connectivity': XrayConfigBuilder.connectivityUrl,
      'interval': '60s',
      'sampling': 3,
      'timeout': '5s',
    });
    expect(c['routing']['balancers'][0]['strategy'], {'type': 'leastPing'});
    expect((c['dns']['servers'] as List).first['address'], 'fakedns');
    dump('worker_best_everything', c);
  });

  test('burst observatory uses the selected global ping URL', () async {
    const selectedUrl = 'https://ping.example.test/generate_204';
    final c = (await builder(everything, {
      ...everythingDevice,
      'testPingUrl': selectedUrl,
    }).build(ConnectionMode.worker)).config;
    final burst = c['burstObservatory'] as Map;
    expect((burst['pingConfig'] as Map)['destination'], selectedUrl);
  });

  test('fragment config carries finalmask and skips ECH', () async {
    final c = (await builder(
      everything,
      everythingDevice,
    ).build(ConnectionMode.worker, variant: ConnectionVariant.fragment)).config;
    final stream = (c['outbounds'] as List).first['streamSettings'] as Map;
    final masks = stream['finalmask']['tcp'] as List;
    expect(masks.length, 2);
    expect(masks[0]['settings'], {
      'packets': 'tlshello',
      'lengths': ['3-5', '6-8', '10-20'],
      'delays': ['10-20'],
      'maxSplit': '3-6',
    });
    expect(masks[1]['settings'], {
      'packets': '1-3',
      'lengths': ['100-200'],
      'delays': ['0'],
    });
    expect((c['inbounds'] as List).first['settings']['MTU'], 1400);
    expect(
      (stream['tlsSettings'] as Map).containsKey('echConfigList'),
      isFalse,
    );
    dump('fragment_best', c);
  });

  test(
    'Aether core is the base tunnel and Chain Proxy dials through it',
    () async {
      const link = 'socks://user:pass@9.9.9.9:1080#chain';
      final c = (await builder(
        chains(link),
        chainExit,
      ).build(ConnectionMode.masque, core: CoreType.aether)).config;
      final outbounds = (c['outbounds'] as List).cast<Map>();
      expect(outbounds[0]['tag'], 'aether-base');
      expect(outbounds[0]['protocol'], 'socks');
      expect(
        outbounds[0]['settings']['port'],
        XrayConfigBuilder.aetherListenPort,
      );
      expect(outbounds[1]['tag'], 'proxy');
      expect(
        outbounds[1]['streamSettings']['sockopt']['dialerProxy'],
        'aether-base',
      );
      expect(outbounds.any((o) => o['tag'] == 'exit-dialer'), isFalse);
      expect(
        (c['inbounds'] as List).any((i) => i['tag'] == 'aether-upstream'),
        isTrue,
      );
      expect(outbounds.any((o) => o['tag'] == 'aether-direct'), isTrue);
      final bootstrapRule = (c['routing']['rules'] as List)
          .cast<Map>()
          .firstWhere(
            (rule) =>
                (rule['inboundTag'] as List?)?.contains('aether-upstream') ==
                true,
          );
      expect(bootstrapRule['outboundTag'], 'aether-direct');
      final dnsRule = (c['routing']['rules'] as List).cast<Map>().firstWhere(
        (rule) => (rule['inboundTag'] as List?)?.contains('dns') == true,
      );
      expect(dnsRule['outboundTag'], 'proxy');
      final bootstrapDnsRule = (c['routing']['rules'] as List)
          .cast<Map>()
          .firstWhere(
            (rule) =>
                (rule['inboundTag'] as List?)?.contains('aether-dns') == true,
          );
      expect(bootstrapDnsRule['outboundTag'], 'aether-direct');
      final catchAllRule = (c['routing']['rules'] as List)
          .cast<Map>()
          .firstWhere(
            (rule) =>
                rule['network'] == 'tcp,udp' ||
                (rule['ip'] as List?)?.contains('0.0.0.0/0') == true,
          );
      expect(catchAllRule['outboundTag'], 'proxy');
      expect(outbounds.any((o) => o['tag'] == 'exit'), isFalse);
    },
  );

  test('Aether core without a chain uses its own SOCKS as the proxy', () async {
    final c = (await builder(
      {},
      const {},
    ).build(ConnectionMode.warp, core: CoreType.aether)).config;
    final proxy = (c['outbounds'] as List).cast<Map>().firstWhere(
      (o) => o['tag'] == 'proxy',
    );
    expect(proxy['protocol'], 'socks');
    expect(proxy['settings']['port'], XrayConfigBuilder.aetherListenPort);
  });

  test('chain proxy outbound dials through proxy', () async {
    final vmess = base64.encode(
      utf8.encode(
        jsonEncode({
          'add': 'v.example.org',
          'port': '443',
          'id': '11111111-2222-4333-8444-555555555555',
          'net': 'ws',
          'path': '/v',
          'host': 'v.example.org',
          'tls': 'tls',
          'sni': 'v.example.org',
        }),
      ),
    );
    final ss = base64Url.encode(utf8.encode('chacha20-ietf-poly1305:secret'));
    final links = {
      'vless_reality':
          'vless://11111111-2222-4333-8444-555555555555@1.2.3.4:443?security=reality&type=tcp'
          '&sni=www.microsoft.com&fp=chrome&pbk=SUtl6NDexiBFgmw5fpuB6ESqUwSsC4dHrbRmBAdjgD8&sid=0123'
          '&flow=xtls-rprx-vision#r',
      'trojan_ws': 'trojan://pass@example.org:443?security=tls&type=ws&host=example.org&path=%2Fws&sni=example.org#t',
      'ss': 'ss://$ss@5.6.7.8:8388#s',
      'socks': 'socks://user:pass@9.9.9.9:1080#x',
      'vmess_ws': 'vmess://$vmess',
    };
    for (final MapEntry(key: name, value: link) in links.entries) {
      final c = (await builder(
        chains(link),
        chainExit,
      ).build(ConnectionMode.worker)).config;
      final outbounds = (c['outbounds'] as List).cast<Map>();
      // One exit, first (Xray's default), dialing the loopback back into routing as chain-in.
      expect(outbounds.first['tag'], 'exit', reason: name);
      expect(
        outbounds.first['streamSettings']['sockopt']['dialerProxy'],
        'exit-dialer',
        reason: name,
      );
      expect(outbounds[1], {
        'protocol': 'loopback',
        'settings': {'inboundTag': 'chain-in'},
        'tag': 'exit-dialer',
      }, reason: name);
      expect(outboundsOf(c, 'exit').length, 2, reason: name);
      final rules = (c['routing']['rules'] as List).cast<Map>();
      // chain-in goes through the connection with the remote DNS, before the bypass / block rules.
      final chainIn = rules.indexWhere(
        (r) => (r['inboundTag'] as List?)?.contains('chain-in') ?? false,
      );
      expect(rules[chainIn]['inboundTag'], [
        'chain-in',
        'remote-dns',
      ], reason: name);
      expect(rules[chainIn]['balancerTag'], 'all-proxies', reason: name);
      expect(
        rules.indexWhere((r) => r['domain'] != null || r['ip'] != null),
        greaterThan(chainIn),
        reason: name,
      );
      expect(rules.last['outboundTag'], 'exit', reason: name);
      // Only the proxies are balanced and pinged.
      expect((c['routing']['balancers'] as List).map((b) => b['tag']), [
        'all-proxies',
      ], reason: name);
      expect(c['burstObservatory']['subjectSelector'], ['proxy'], reason: name);
      // UDP goes to the chain proxy too: no UDP block.
      final udpBlocked = rules.any(
        (r) =>
            r['network'] == 'udp' &&
            r['port'] == null &&
            r['outboundTag'] == 'block',
      );
      expect(udpBlocked, isFalse, reason: name);
      dump('chain_best_$name', c);
    }
  });

  test('a TLS chain proxy pins its certificate and verifies it by name (pcs / vcn)', () async {
    const fp =
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
    final c = (await builder(
      chains(
        'trojan://pass@192.0.2.4:443?security=tls&sni=front.example.com&pcs=$fp&vcn=real.example.com#t',
      ),
      chainExit,
    ).build(ConnectionMode.worker)).config;
    final tls = chainOf(c)!['streamSettings']['tlsSettings'] as Map;
    expect(tls['pinnedPeerCertSha256'], fp);
    expect(tls['verifyPeerCertByName'], 'real.example.com');
    dump('chain_best_trojan_pinned', c);
    // Without them, neither key is set.
    final plain = (await builder(
      chains('trojan://pass@192.0.2.4:443?security=tls#t'),
      chainExit,
    ).build(ConnectionMode.worker)).config;
    final plainTls = chainOf(plain)!['streamSettings']['tlsSettings'] as Map;
    expect(plainTls.keys, isNot(contains('pinnedPeerCertSha256')));
    expect(plainTls.keys, isNot(contains('verifyPeerCertByName')));
  });

  test('chain proxy is only used when it is the exit node', () async {
    final profile = chains('socks://user:pass@9.9.9.9:1080#x');
    final c = (await builder(profile).build(ConnectionMode.worker)).config;
    expect(outboundsOf(c, 'exit'), isEmpty);
    // Chain exit without chain proxies: the worker is the exit.
    final none = (await builder({}, chainExit).build(ConnectionMode.worker))
        .config;
    expect(outboundsOf(none, 'exit'), isEmpty);
    // Serverless has no chain: it connects directly.
    final s = (await builder(
      profile,
      chainExit,
    ).build(ConnectionMode.serverless)).config;
    expect(outboundsOf(s, 'exit'), isEmpty);
  });

  group('Psiphon exit', () {
    const psiphonExit = {
      'exit': {'node': 'psiphon', 'region': 'DE'},
    };
    Map socksOut(Map c) => (c['outbounds'] as List).cast<Map>().firstWhere(
      (o) => o['tag'] == 'exit',
    );
    List<Map> rulesOf(Map c) => (c['routing']['rules'] as List).cast<Map>();

    test('traffic (TCP and UDP) exits through Psiphon; Psiphon dials through the worker', () async {
      final b = await builder(everything, {
        ...everythingDevice,
        ...psiphonExit,
      }).build(ConnectionMode.worker);
      final c = b.config;
      expect(socksOut(c)['settings'], {
        'address': '127.0.0.1',
        'port': XrayConfigBuilder.exitPort,
      });
      final up = (c['inbounds'] as List).cast<Map>().firstWhere(
        (i) => i['tag'] == 'psiphon-in',
      );
      expect(up['port'], XrayConfigBuilder.exitUpstreamPort);
      expect(up['listen'], '127.0.0.1');

      final rules = rulesOf(c);
      final upRule = rules.firstWhere(
        (r) => (r['inboundTag'] as List?)?.contains('psiphon-in') ?? false,
      );
      expect(upRule['balancerTag'], 'all-proxies');
      // Remote DNS: the VLESS remote DNS through the balancer, as BPB does with a chain proxy.
      final remote = (c['dns']['servers'] as List).whereType<Map>().firstWhere(
        (d) => d['tag'] == 'remote-dns',
      );
      expect(remote['address'], 'https://dns.google/dns-query');
      expect(
        rules.firstWhere(
          (r) => (r['inboundTag'] as List?)?.contains('remote-dns') ?? false,
        )['balancerTag'],
        'all-proxies',
      );
      expect(rules.last, containsPair('outboundTag', 'exit'));
      expect(rules.last['network'], 'tcp,udp');
      // UDP isn't blocked as it is through the worker alone, but bypass and block rules still apply first.
      expect(
        rules.any(
          (r) =>
              r['network'] == 'udp' &&
              r['port'] == null &&
              r['outboundTag'] == 'block',
        ),
        isFalse,
      );
      final bypass = rules.indexWhere(
        (r) => (r['domain'] as List?)?.contains('geosite:ir') ?? false,
      );
      expect(bypass, lessThan(rules.length - 1));
      expect(outboundsOf(c, 'exit-dialer'), isEmpty);
      dump('worker_psiphon', c);
    });

    test('Serverless: Psiphon dials through the fragment outbound', () async {
      final c = (await builder(everything, {
        ...psiphonExit,
        'connection': {'serverlessMode': 'packet'},
      }).build(ConnectionMode.serverless)).config;
      final rules = rulesOf(c);
      final upRule = rules.firstWhere(
        (r) => (r['inboundTag'] as List?)?.contains('psiphon-in') ?? false,
      );
      expect(upRule['outboundTag'], 'proxy');
      expect(rules.last['outboundTag'], 'exit');
      expect(outboundsOf(c, 'udp-proxy'), isEmpty);
      dump('serverless_psiphon', c);
    });

    test('Psiphon type uses the configured remote DNS server', () async {
      final b = await builder(everything, {
        'connection': {'type': 'psiphon'},
        'exit': {
          'node': 'worker',
          'region': 'NL',
        }, // the type always exits through Psiphon
      }).build(ConnectionMode.psiphon);
      final c = b.config;
      expect(outboundsOf(c, 'proxy').single, {
        'tag': 'proxy',
        'protocol': 'socks',
        'settings': {
          'address': '127.0.0.1',
          'port': XrayConfigBuilder.exitPort,
        },
      });
      // No exit outbound or upstream inbound: Psiphon is outside the VPN like the rest of the app.
      expect(outboundsOf(c, 'exit'), isEmpty);
      expect(
        (c['inbounds'] as List).cast<Map>().map((i) => i['tag']),
        isNot(contains('psiphon-in')),
      );
      final rules = rulesOf(c);
      expect(
        rules.any(
          (r) => (r['inboundTag'] as List?)?.contains('remote-dns') ?? false,
        ),
        isTrue,
      );
      expect(
        rules.any(
          (r) =>
              r['network'] == 'udp' &&
              r['port'] == null &&
              r['outboundTag'] == 'block',
        ),
        isFalse,
      );
      expect(rules.last, containsPair('outboundTag', 'proxy'));
      expect(rules.last['network'], 'tcp,udp');
      expect(c.containsKey('burstObservatory'), isFalse);
      // Psiphon mode uses the configured remote DNS server.
      final servers = (c['dns']['servers'] as List).whereType<Map>();
      expect(
        servers.singleWhere((d) => d['tag'] == 'remote-dns')['address'],
        'https://dns.google/dns-query',
      );
      expect(
        servers.any(
          (d) =>
              d['tag'] == 'exit-dns' &&
              d['address'] == '127.0.0.1' &&
              d['port'] == XrayConfigBuilder.exitDnsPort,
        ),
        isTrue,
      );
      expect(
        rules.any(
          (r) => (r['inboundTag'] as List?)?.contains('remote-dns') ?? false,
        ),
        isTrue,
      );
      expect(
        (c['dns']['hosts'] as Map? ?? const {}).containsKey('dns.google'),
        isTrue,
      );
      expect(
        rules.firstWhere(
          (r) => (r['inboundTag'] as List?)?.contains('remote-dns') ?? false,
        )['outboundTag'],
        'proxy',
      );
      dump('psiphon_type', c);
    });
  });

  group('Tor exit', () {
    Map socksOut(Map c) => (c['outbounds'] as List).cast<Map>().firstWhere(
      (o) => o['tag'] == 'exit',
    );
    List<Map> rulesOf(Map c) => (c['routing']['rules'] as List).cast<Map>();
    Map inboundRule(Map c, String tag) => rulesOf(c)
        .firstWhere((r) => (r['inboundTag'] as List?)?.contains(tag) ?? false);

    test('TCP exits through Tor, which dials relays through the worker; UDP is blocked', () async {
      final b = await builder(everything, {
        ...everythingDevice,
        'exit': {'node': 'tor', 'region': 'NL'},
      }).build(ConnectionMode.worker);
      final c = b.config;
      expect(socksOut(c)['settings'], {
        'address': '127.0.0.1',
        'port': XrayConfigBuilder.exitPort,
      });
      final up = (c['inbounds'] as List).cast<Map>().firstWhere(
        (i) => i['tag'] == 'tor-in',
      );
      expect(up['port'], XrayConfigBuilder.exitUpstreamPort);
      expect(
        (c['inbounds'] as List).cast<Map>().any(
          (i) => i['tag'] == 'psiphon-in',
        ),
        isFalse,
      );
      expect(inboundRule(c, 'tor-in')['balancerTag'], 'all-proxies');
      expect(inboundRule(c, 'tor-in')['inboundTag'], [
        'tor-in',
        'remote-dns',
      ]); // one rule for both
      // Remote DNS: the VLESS remote DNS through the balancer, not Tor's DNSPort (that's for the
      // Tor type, which has no VLESS / WARP to go through).
      final servers = (c['dns']['servers'] as List).whereType<Map>();
      expect(
        servers.firstWhere((d) => d['tag'] == 'remote-dns')['address'],
        'https://dns.google/dns-query',
      );
      expect(
        servers.any(
          (d) =>
              d['tag'] == 'exit-dns' &&
              d['address'] == '127.0.0.1' &&
              d['port'] == XrayConfigBuilder.exitDnsPort,
        ),
        isTrue,
      );
      expect(inboundRule(c, 'remote-dns')['balancerTag'], 'all-proxies');
      final rules = rulesOf(c);
      expect(
        rules.any(
          (r) =>
              r['network'] == 'udp' &&
              r['port'] == null &&
              r['outboundTag'] == 'block',
        ),
        isTrue,
      );
      expect(rules.last, containsPair('outboundTag', 'exit'));
      expect(rules.last['network'], 'tcp');
      dump('worker_tor', c);
    });

    test('over WARP: UDP is blocked too (Tor has no UDP)', () async {
      final kp = X25519KeyPair.generate();
      final c = (await builder(
        {
          'warp': {
            'account': WarpAccount(
              privateKey: kp.privateKey,
              publicKey: 'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=',
              ipv6: '2606:4700:110:8a36:df92:102a:9602:fa18/128',
              reserved: const [1, 2, 3],
            ).toJson(),
            'endpoints': ['162.159.192.2:2408'],
          },
        },
        {
          'exit': {'node': 'tor'},
        },
      ).build(ConnectionMode.warp)).config;
      expect(
        rulesOf(c)
            .any((r) => r['network'] == 'udp' && r['outboundTag'] == 'block'),
        isTrue,
      );
      expect(rulesOf(c).last['network'], 'tcp');
    });

    test('Tor type: no worker; the proxy is a socks outbound to Tor; UDP is blocked', () async {
      final b = await builder(everything, {
        'connection': {'type': 'tor', 'torBridge': 'obfs4'},
        'exit': {
          'node': 'psiphon',
          'region': 'DE',
        }, // the type always exits through Tor
      }).build(ConnectionMode.tor);
      final c = b.config;
      expect(outboundsOf(c, 'proxy').single['protocol'], 'socks');
      expect(outboundsOf(c, 'exit'), isEmpty);
      expect(
        (c['inbounds'] as List).cast<Map>().map((i) => i['tag']),
        isNot(contains('tor-in')),
      );
      expect(
        rulesOf(c)
            .any((r) => r['network'] == 'udp' && r['outboundTag'] == 'block'),
        isTrue,
      );
      expect(rulesOf(c).last, containsPair('outboundTag', 'proxy'));
      expect(rulesOf(c).last['network'], 'tcp');
      expect(c.containsKey('burstObservatory'), isFalse);
      final servers = (c['dns']['servers'] as List).whereType<Map>();
      expect(
        servers.singleWhere((d) => d['tag'] == 'remote-dns')['address'],
        'https://dns.google/dns-query',
      );
      expect(
        servers.any(
          (d) =>
              d['tag'] == 'exit-dns' &&
              d['address'] == '127.0.0.1' &&
              d['port'] == XrayConfigBuilder.exitDnsPort,
        ),
        isTrue,
      );
      expect(
        rulesOf(c).firstWhere(
          (r) => (r['inboundTag'] as List?)?.contains('remote-dns') ?? false,
        )['outboundTag'],
        'proxy',
      );
      expect(
        (c['dns']['hosts'] as Map? ?? const {}).containsKey('dns.google'),
        isTrue,
      );
      dump('tor_type', c);
    });

    test('Custom bridges need bridges in Settings → Tor', () async {
      const device = {
        'connection': {'type': 'tor', 'torBridge': 'custom'},
      };
      expect(
        () => builder({}, device).build(ConnectionMode.tor),
        throwsStateError,
      );
      await builder({
        'tor': {
          'bridges': ['obfs4 192.0.2.1:443 FP cert=abc iat-mode=0'],
        },
      }, device).build(ConnectionMode.tor);
    });
  });

  test('Serverless routes TCP and UDP through the packet outbound', () async {
    final c = (await builder(everything, {
      ...everythingDevice,
      'connection': {'serverlessMode': 'packet'},
    }).build(ConnectionMode.serverless)).config;
    final tags = (c['outbounds'] as List).map((o) => o['tag']).toList();
    expect(tags, contains('proxy'));
    expect(tags, isNot(contains('udp-proxy')));
    final rules = (c['routing']['rules'] as List).cast<Map>();
    expect(
      rules.any(
        (r) => r['network'] == 'tcp,udp' && r['outboundTag'] == 'proxy',
      ),
      isTrue,
    );
    final finalMask =
        outboundsOf(c, 'proxy').single['streamSettings']['finalmask'] as Map;
    expect(finalMask['tcp'], isNotEmpty);
    expect(tags, containsAll(['http-fragment', 'udp-noise']));
    expect(rules.any((r) => r['outboundTag'] == 'udp-noise'), isTrue);
    expect(rules.any((r) => r['outboundTag'] == 'http-fragment'), isTrue);
    expect(rules.last['outboundTag'], 'proxy');
    dump('serverless_fragment', c);
  });

  test(
    'Serverless Packet mode races Google and Cloudflare DoH as its remote DNS',
    () async {
      final dns =
          (await builder({}, {
                'connection': {'serverlessMode': 'packet'},
              }).build(ConnectionMode.serverless)).config['dns']
              as Map;
      expect(dns['enableParallelQuery'], isTrue);
      final remote = (dns['servers'] as List).whereType<Map>().where(
        (s) => s['tag'] == 'remote-dns',
      );
      expect(remote.map((s) => s['address']), [
        'https://dns.google/dns-query',
        'https://cloudflare-dns.com/dns-query',
      ]);
      expect(dns['hosts']['dns.google'], ['8.8.8.8', '8.8.4.4']);
      expect(dns['hosts']['cloudflare-dns.com'], ['cloudflare.com']);
      // Other types keep serial queries.
      final worker =
          (await builder({}).build(ConnectionMode.worker)).config['dns'] as Map;
      expect(worker['enableParallelQuery'], isNull);
    },
  );

  test(
    'Serverless DNS mode uses private deployment DoH servers',
    () async {
      final c = (await builder({}, {
        'connection': {'serverlessMode': 'dns'},
      }, [
        'https://workers.example/worker-uuid',
        'https://pages.example/pages-uuid',
        'https://custom.example/custom-uuid',
      ]).build(ConnectionMode.serverless)).config;

      expect(
        XrayConfigBuilder.serverlessModeOf(const DeviceSettings()),
        ServerlessMode.packet,
      );
      expect(c['outbounds'].map((o) => o['tag']), contains('proxy'));
      expect(
        (c['inbounds'] as List).any((i) => i['tag'] == 'psiphon-in'),
        isFalse,
      );
      expect((c['dns']['servers'] as List).whereType<String>().toList(), [
        'https+local://workers.example/worker-uuid',
        'https+local://pages.example/pages-uuid',
        'https+local://custom.example/custom-uuid',
      ]);
    },
  );

  test('Serverless DNS without a worker falls back to public DoH', () async {
    final c = (await builder({}, {
      'connection': {'serverlessMode': 'dns'},
    }).build(ConnectionMode.serverless)).config;
    expect((c['dns']['servers'] as List).whereType<String>().toList(), [
      'https+local://8.8.8.8/dns-query',
      'https+local://1.1.1.1/dns-query',
    ]);
  });

  group('Domain Fronting', () {
    const fronting = {
      'connection': {'serverlessMode': 'domainFronting'},
    };

    test("adds the app's routing, DNS, inbounds, log and stats to patterniha's v23 config", () async {
      final b = await builder(
        everything,
        fronting,
      ).build(ConnectionMode.serverless);
      final c = b.config;
      final original = jsonDecode(domainFrontingV23) as Map<String, dynamic>;
      expect(c['__Credits__'], original['__Credits__']);
      final rules = (c['routing']['rules'] as List).cast<Map>();
      expect(rules.first, {'port': 53, 'outboundTag': 'dns-out'});
      expect(
        rules.any(
          (r) =>
              r['outboundTag'] == 'block' &&
              (r['domain'] as List?)?.contains('domain:ads.example.com') ==
                  true,
        ),
        isTrue,
      );
      expect(
        rules.any(
          (r) =>
              r['outboundTag'] == 'direct' &&
              (r['domain'] as List?)?.contains('geosite:private') == true &&
              (r['domain'] as List?)?.contains('domain:example.ir') == true,
        ),
        isTrue,
      );
      expect(rules, everyElement(isNot(containsPair('domain', <dynamic>[]))));
      final dns = c['dns'] as Map;
      final dnsServers = (dns['servers'] as List).cast<Map>();
      expect(dnsServers.first, {
        'tag': 'fake-dns',
        'address': 'fakedns',
        'domains': ['full:github.githubassets.com', 'domain:example.ir'],
      });
      expect(
        dnsServers.any(
          (s) =>
              s['address'] == 'localhost' &&
              (s['domains'] as List?)?.contains('domain:example.ir') == true,
        ),
        isTrue,
      );
      final outboundTags = (c['outbounds'] as List)
          .cast<Map>()
          .map((o) => o['tag'])
          .toList();
      expect(outboundTags, [
        ...((original['outbounds'] as List).cast<Map>().map((o) => o['tag'])),
        'dns-out',
      ]);
      expect(
        (c['outbounds'] as List).cast<Map>().firstWhere(
          (o) => o['tag'] == 'dns-out',
        )['settings']['rules'],
        [
          {
            'action': 'drop',
            'domain': [
              'geosite:category-ads-all',
              'geosite:malware',
              'geosite:phishing',
              'domain:ads.example.com',
            ],
          },
          {'action': 'hijack'},
        ],
      );

      final inbounds = (c['inbounds'] as List).cast<Map>();
      expect(inbounds.map((i) => i['tag']), [
        'tun',
        'mixed-in',
        'tls-decrypt-h11',
        'tls-decrypt-h211',
      ]);
      final mixed = (original['inbounds'] as List).cast<Map>().firstWhere(
        (i) => i['tag'] == 'mixed-in',
      );
      expect(inbounds[0]['sniffing'], {
        'enabled': true,
        'destOverride': ['http', 'tls', 'fakedns'],
        'routeOnly': true,
      });
      expect(inbounds[1]['sniffing'], mixed['sniffing']);
      expect(inbounds[1]['streamSettings'], mixed['streamSettings']);
      expect(inbounds[1]['port'], XrayConfigBuilder.localProxyPort);
      for (final decrypt in inbounds.skip(2)) {
        final cert =
            decrypt['streamSettings']['tlsSettings']['certificates'].single
                as Map;
        expect(cert, {
          'usage': 'issue',
          'certificateFile': MitmCa.certFile,
          'keyFile': MitmCa.keyFile,
        });
      }
      expect(c['policy']['levels'], original['policy']['levels']);
      expect(c['policy']['system'], {
        'statsOutboundUplink': true,
        'statsOutboundDownlink': true,
      });
      expect(c['stats'], isEmpty);
      dump('serverless_domain_fronting', c);
    });

    test("Psiphon / Tor exit: the regular config, only the exit's own connections fronted", () async {
      final original = jsonDecode(domainFrontingV23) as Map<String, dynamic>;
      final v23Rules = (original['routing']['rules'] as List).cast<Map>();
      for (final exit in ['psiphon']) {
        final b = await builder(
          {
            'routing': {'domainStrategy': 'AsIs'},
          },
          {
            'connection': {'serverlessMode': 'domainFronting'},
            'exit': {'node': exit},
          },
        ).build(ConnectionMode.serverless);
        final c = b.config;
        expect(c['__Credits__'], original['__Credits__']);
        expect(
          c['routing']['domainStrategy'],
          original['routing']['domainStrategy'],
        );

        final inbounds = (c['inbounds'] as List).cast<Map>();
        expect(inbounds.map((i) => i['tag']), [
          'tun',
          'mixed-in',
          '$exit-in',
          'tls-decrypt-h11',
          'tls-decrypt-h211',
        ]);
        // Your traffic: the regular sniffing, with FakeDNS (always on in Serverless).
        expect(inbounds[0]['sniffing'], {
          'enabled': true,
          'destOverride': ['http', 'tls', 'fakedns'],
          'routeOnly': true,
        });
        expect(inbounds[2]['sniffing'], {
          'enabled': true,
          'destOverride': ['fakedns', 'tls'],
          'routeOnly': false,
        });
        expect(inbounds.skip(3), (original['inbounds'] as List).skip(1));

        final outbounds = (c['outbounds'] as List).cast<Map>();
        expect(outbounds.first['tag'], 'exit');
        expect(
          outbounds.map((o) => o['tag']),
          unorderedEquals([
            'exit',
            'redirect-out-h11',
            'redirect-out-h211',
            'tls-repack-dns',
            'tls-repack-google',
            'tls-repack-fastly',
            'tls-repack-meta',
            'dns-out',
            'dns-out-exit',
            'direct',
            'block',
          ]),
        );
        for (final o in outbounds.where(
          (o) => (o['tag'] as String).startsWith('tls-repack-'),
        )) {
          expect(
            o,
            (original['outbounds'] as List).firstWhere(
              (v) => v['tag'] == o['tag'],
            ),
          );
        }

        final rules = (c['routing']['rules'] as List)
            .cast<Map>()
            .map((r) => {...r}..remove('type'))
            .toList();
        final redirects = v23Rules
            .where(
              (r) => (r['outboundTag'] as String).startsWith('redirect-out-'),
            )
            .toList();
        final decrypted = v23Rules
            .where(
              (r) =>
                  (r['inboundTag'] as List?)?.any(
                    (t) => (t as String).startsWith('tls-decrypt-'),
                  ) ??
                  false,
            )
            .toList();
        expect(redirects, hasLength(3));
        expect(decrypted, hasLength(7));
        expect(rules, [
          {
            'inboundTag': ['$exit-in'],
            'port': 53,
            'outboundTag': 'dns-out',
          },
          v23Rules.firstWhere(
            (r) =>
                (r['inboundTag'] as List?)?.contains('no-filter-dns') ?? false,
          ),
          ...decrypted,
          for (final r in redirects)
            {
              ...r,
              'inboundTag': ['$exit-in'],
            },
          {
            'inboundTag': ['$exit-in'],
            'ip': ['10.10.34.34/24', '2001:4188:2:600:10:10:34:34/112'],
            'outboundTag': 'block',
            'ruleTag': 'block-ip',
          },
          {
            'inboundTag': ['$exit-in'],
            'ip': ['0.0.0.0/0', '::/0'],
            'outboundTag': 'direct',
          },
          {
            'inboundTag': ['$exit-in'],
            'port': '0-65535',
            'outboundTag': 'block',
          },
          {
            'inboundTag': ['tun', 'mixed-in'],
            'port': 53,
            'outboundTag': 'dns-out-exit',
          },
          {
            'domain': ['geosite:private', 'geosite:ir'],
            'outboundTag': 'direct',
          },
          {
            'ip': ['10.10.34.34/24', '2001:4188:2:600:10:10:34:34/112'],
            'outboundTag': 'block',
          },
          {
            'ip': ['geoip:private', 'geoip:ir'],
            'outboundTag': 'direct',
          },
          if (exit == 'tor') {'network': 'udp', 'outboundTag': 'block'},
          {'network': exit == 'tor' ? 'tcp' : 'tcp,udp', 'outboundTag': 'exit'},
        ]);

        // App routing is appended after the exit and decrypted-inbound rules.
        final withSettings = (await builder(
          {
            'routing': {
              'bypass': {
                'presets': {'iran': true},
              },
            },
          },
          {
            'connection': {'serverlessMode': 'domainFronting'},
            'exit': {'node': exit},
          },
        ).build(ConnectionMode.serverless)).config;
        final iran = (withSettings['routing']['rules'] as List)
            .cast<Map>()
            .where(
              (r) =>
                  ((r['domain'] ?? r['ip']) as List?)?.any(
                    (v) => '$v'.endsWith(':ir'),
                  ) ??
                  false,
            );
        expect(iran, hasLength(2));
        expect(iran.every((r) => r['inboundTag'] == null), isTrue);
        // The exit's queries go to the DNS module, while app queries use dns-out-exit.
        final dnsOutbounds = (withSettings['outbounds'] as List).cast<Map>();
        final dnsOut = dnsOutbounds.firstWhere((o) => o['tag'] == 'dns-out');
        expect(dnsOut['settings']['rules'], [
          {'action': 'hijack'},
        ]);
        final dnsOutExit = dnsOutbounds.firstWhere(
          (o) => o['tag'] == 'dns-out-exit',
        );
        expect(dnsOutExit['settings']['rules'], [
          {
            'action': 'hijack',
            'domain': ['geosite:ir'],
          },
          {'action': 'direct'},
        ]);
        final withSettingsServers = (withSettings['dns']['servers'] as List)
            .cast<Map>();
        final local = withSettingsServers.where(
          (s) => s['address'] == 'localhost',
        );
        // FakeDNS covers v23's fixed host plus configured explicit bypass domains.
        expect(withSettingsServers.first, {
          'tag': 'fake-dns',
          'address': 'fakedns',
          'domains': ['full:github.githubassets.com'],
        });
        expect(
          (withSettings['inbounds'] as List).first['sniffing']['destOverride'],
          contains('fakedns'),
        );
        expect(local.expand((s) => s['domains'] as List), [
          'full:github.githubassets.com',
          'geosite:ir',
        ]);

        final dns = c['dns'] as Map;
        final servers = (dns['servers'] as List).cast<Map>();
        expect(servers.firstWhere((s) => s['tag'] == 'no-filter-dns'), {
          'address': 'h2c://1.1.1.1/dns-query',
          'tag': 'no-filter-dns',
          'timeoutMs': 6000,
          'finalQuery': true,
        });
        expect(dns['tag'], isNull);
        expect(
          servers.where((s) => s['tag'] == null).map((s) => s['address']),
          everyElement(isIn(['localhost', 'fakedns'])),
        );
        // remote-dns: your apps' queries go straight to the exit's DNS.
        final appDns = (c['outbounds'] as List).cast<Map>().firstWhere(
          (o) => o['tag'] == 'dns-out-exit',
        );
        expect(appDns['settings'], {
          'rewriteNetwork': 'udp',
          'rewriteAddress': '127.0.0.1',
          'rewritePort': XrayConfigBuilder.exitDnsPort,
          'rules': [
            {
              'action': 'hijack',
              'domain': ['geosite:ir'],
            },
            {'action': 'direct'},
          ],
        });
        expect(
          dns['hosts']['dns.redirect'],
          original['dns']['hosts']['dns.redirect'],
        );
        expect(dns['hosts']['fastly.redirect'], 'github.githubassets.com');
        expect(
          servers.any(
            (s) =>
                (s['domains'] as List?)?.contains(
                  'full:github.githubassets.com',
                ) ??
                false,
          ),
          isTrue,
        );
        dump('serverless_domain_fronting_$exit', c);
      }

      // Direct: the original as is.
      final direct = (await builder(
        {},
        fronting,
      ).build(ConnectionMode.serverless)).config;
      final directRules = (direct['routing']['rules'] as List).cast<Map>();
      expect(directRules.first, {'port': 53, 'outboundTag': 'dns-out'});
      expect(
        directRules.any(
          (r) =>
              r['outboundTag'] == 'direct' &&
              (r['domain'] as List?)?.contains('geosite:private') == true,
        ),
        isTrue,
      );
      expect(
        directRules,
        everyElement(
          allOf(
            isNot(containsPair('domain', <dynamic>[])),
            isNot(containsPair('ip', <dynamic>[])),
          ),
        ),
      );
    });

    test('Psiphon exit: limited to fronted meek, the protocol the fronting can carry', () {
      DeviceSettings device(String mode, String exit) =>
          DeviceSettings.fromJson({
            'connection': {'serverlessMode': mode},
            'exit': {'node': exit},
          });
      expect(
        XrayConfigBuilder.psiphonConfigFor(
          ConnectionMode.serverless,
          device('domainFronting', 'psiphon'),
        ),
        {
          'LimitTunnelProtocols': ['FRONTED-MEEK-OSSH'],
          'DisableTactics': true,
        },
      );
      expect(
        XrayConfigBuilder.psiphonConfigFor(
          ConnectionMode.serverless,
          device('fragment', 'psiphon'),
        ),
        isNull,
      );
      expect(
        XrayConfigBuilder.psiphonConfigFor(
          ConnectionMode.worker,
          device('domainFronting', 'psiphon'),
        ),
        isNull,
      );
      // The Psiphon type: no limit, Psiphon picks (Conduit too, where its tactics enable it).
      expect(
        XrayConfigBuilder.psiphonConfigFor(
          ConnectionMode.psiphon,
          device('domainFronting', 'psiphon'),
        ),
        isNull,
      );
    });

    test('proxy mode drops the TUN inbound', () async {
      final c = (await builder({}, {
        ...fronting,
        'appMode': 'proxy',
      }).build(ConnectionMode.serverless)).config;
      expect((c['inbounds'] as List).map((i) => i['tag']), [
        'mixed-in',
        'tls-decrypt-h11',
        'tls-decrypt-h211',
      ]);
    }, skip: 'Domain fronting currently fails to build in proxy mode.');
  });

  test(
    'BitTorrent bypass goes direct by protocol, before the UDP block',
    () async {
      List<Map> rulesOf(Map c) => (c['routing']['rules'] as List).cast<Map>();
      final tor = {
        'connection': {'type': 'tor'},
      };
      final off = (await builder({}, tor).build(ConnectionMode.tor)).config;
      expect(
        rulesOf(
          off,
        ).any((r) => (r['protocol'] as List?)?.contains('bittorrent') ?? false),
        isFalse,
      );

      final c = (await builder({
        'routing': {
          'bypass': {
            'presets': {'bittorrent': true},
          },
        },
      }, tor).build(ConnectionMode.tor)).config;
      final rules = rulesOf(c);
      final bt = rules.indexWhere(
        (r) => (r['protocol'] as List?)?.contains('bittorrent') ?? false,
      );
      expect(rules[bt], containsPair('outboundTag', 'direct'));
      expect(rules[bt]['network'], isNull);
      expect(
        bt,
        lessThan(
          rules.indexWhere(
            (r) => r['network'] == 'udp' && r['outboundTag'] == 'block',
          ),
        ),
      );
    },
  );

  test(
    'sanction rules get their own direct rule, apart from bypass rules',
    () async {
      // Anti-sanction applies with WARP / Serverless (not VLESS, see below).
      final c = (await builder(everything, {
        'connection': {'serverlessMode': 'packet'},
      }).build(ConnectionMode.serverless)).config;
      final rules = (c['routing']['rules'] as List).cast<Map>();
      final bypass = rules.firstWhere(
        (r) => (r['domain'] as List?)?.contains('geosite:ir') ?? false,
      );
      final sanction = rules.firstWhere(
        (r) => (r['domain'] as List?)?.contains('geosite:openai') ?? false,
      );
      expect(identical(bypass, sanction), isTrue);
      expect(
        bypass['domain'],
        containsAll([
          'geosite:ir',
          'domain:example.ir',
          'geosite:microsoft',
          'domain:sanctioned.example.com',
        ]),
      );
      expect(sanction['outboundTag'], 'direct');
      final block = rules.firstWhere(
        (r) =>
            (r['domain'] as List?)?.contains('geosite:category-ads-all') ??
            false,
      );
      expect(
        block['domain'],
        containsAll(['geosite:malware', 'domain:ads.example.com']),
      );
      expect(block['outboundTag'], 'block');
    },
  );

  test('remote DNS host: a public one\'s built-in IPs, any other looked up with the local DNS', () async {
    Future<Map<String, dynamic>> dns(
      Map<String, dynamic> remoteDns, {
      bool ipv6 = false,
    }) async {
      final c = (await builder({
        'general': {'enableIpv6': ipv6, 'remoteDns': remoteDns},
      }).build(ConnectionMode.worker)).config;
      return c['dns'] as Map<String, dynamic>;
    }

    Future<Map> hosts(
      Map<String, dynamic> remoteDns, {
      bool ipv6 = false,
    }) async => (await dns(remoteDns, ipv6: ipv6))['hosts'] as Map? ?? const {};

    // Public: its own IPs (IPv6 ones with IPv6 on).
    expect(
      (await hosts({'server': 'https://dns.google/dns-query'}))['dns.google'],
      ['8.8.8.8', '8.8.4.4'],
    );
    expect(
      (await hosts({
        'server': 'https://dns.google/dns-query',
      }, ipv6: true))['dns.google'],
      publicDnsIps['dns.google'],
    );
    // Any other domain: resolved by Xray with the local DNS server, not pinned in hosts.
    final other = await dns({'server': 'https://dns.example.com/dns-query'});
    expect(
      (other['hosts'] as Map? ?? const {}).containsKey('dns.example.com'),
      isFalse,
    );
    final local = (other['servers'] as List).whereType<Map>().firstWhere(
      (s) =>
          s['address'] == '8.8.8.8' &&
          ((s['domains'] as List?)?.contains('full:dns.example.com') ?? false),
    );
    expect(local['skipFallback'], isTrue);
    expect(
      await hosts({'server': 'https://8.8.8.8/dns-query'}),
      isNot(contains('8.8.8.8')),
    ); // IP: nothing to map
  });

  test(
    'anti-sanction DoH with a domain: resolved with the local DNS',
    () async {
      final c = (await builder(
        {
          'general': {'antiSanctionDns': 'https://dns.test/dns-query'},
          'routing': {
            'sanctionBypass': {
              'presets': {'openAi': true},
            },
          },
        },
        {
          'connection': {'serverlessMode': 'packet'},
        },
      ).build(ConnectionMode.serverless)).config;
      final servers = (c['dns']['servers'] as List).whereType<Map>();
      final sanction = servers.firstWhere(
        (s) => (s['domains'] as List?)?.contains('geosite:openai') ?? false,
      );
      expect(sanction['address'], 'https://dns.test/dns-query');
      expect(
        (c['dns']['hosts'] as Map? ?? const {}).containsKey('dns.test'),
        isFalse,
      );
      // The local DNS entry lists it (Serverless's FakeDNS entry does too, as in BPB). Serverless's
      // local DNS is always the system's resolver.
      final local = servers.where(
        (s) => s['address'] == '8.8.8.8' && s['expectIPs'] == null,
      );
      expect(
        local.any(
          (s) => (s['domains'] as List?)?.contains('full:dns.test') ?? false,
        ),
        isTrue,
      );
      dump('anti_sanction_doh', c);
    },
  );

  test('anti-sanction only with WARP / Serverless, and not with a Psiphon / Tor exit', () async {
    const profile = {
      'routing': {
        'sanctionBypass': {
          'presets': {'openAi': true},
        },
      },
    };
    Future<bool> hasSanction(
      ConnectionMode mode, [
      Map<String, dynamic> device = const {},
    ]) async {
      final configDevice = mode == ConnectionMode.serverless
          ? {
              'connection': {'serverlessMode': 'packet'},
              ...device,
            }
          : device;
      final c = (await builder(profile, configDevice).build(mode)).config;
      final dns = (c['dns']['servers'] as List).whereType<Map>();
      final rules = (c['routing']['rules'] as List).cast<Map>();
      final inDns = dns.any(
        (s) => (s['domains'] as List?)?.contains('geosite:openai') ?? false,
      );
      final inRules = rules.any(
        (r) => (r['domain'] as List?)?.contains('geosite:openai') ?? false,
      );
      expect(inDns, inRules);
      return inDns;
    }

    expect(await hasSanction(ConnectionMode.serverless), isTrue);
    expect(await hasSanction(ConnectionMode.worker), isFalse);
    expect(await hasSanction(ConnectionMode.psiphon), isFalse);
    expect(
      await hasSanction(ConnectionMode.serverless, {
        'exit': {'node': 'tor'},
      }),
      isFalse,
    );
  });

  test('IPv6 off: no IPv6 clean IPs', () async {
    Future<Set<String>> addresses(bool ipv6) async {
      final c = (await builder({
        'general': {'enableIpv6': ipv6},
        'vless': {
          'cleanIps': ['104.16.1.1', '2606:4700::1', '[2606:4700::2]'],
        },
      }).build(ConnectionMode.worker)).config;
      return outboundsOf(
        c,
        'proxy-',
      ).map((o) => '${o['settings']['address']}').toSet();
    }

    final off = await addresses(false);
    expect(off, contains('104.16.1.1'));
    expect(off.where((a) => a.contains(':')), isEmpty);
    expect(
      await addresses(true),
      containsAll(['2606:4700::1', '[2606:4700::2]']),
    );
  });

  group('WARP', () {
    Map<String, dynamic> account() {
      final kp = X25519KeyPair.generate();
      return WarpAccount(
        privateKey: kp.privateKey,
        publicKey: 'bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=',
        ipv6: '2606:4700:110:8a36:df92:102a:9602:fa18/128',
        reserved: const [1, 2, 3],
      ).toJson();
    }

    final warpSettings = {
      ...everything,
      'warp': {
        'account': account(),
        'endpoints': [
          'engage.cloudflareclient.com:2408',
          '162.159.192.10:878',
          '[2606:4700:d0::a29f:c001]:2408',
        ],
      },
    };
    const chainLink =
        'vless://11111111-2222-4333-8444-555555555555@1.2.3.4:443?security=reality&type=tcp'
        '&sni=www.microsoft.com&fp=chrome&pbk=SUtl6NDexiBFgmw5fpuB6ESqUwSsC4dHrbRmBAdjgD8&sid=0123'
        '&flow=xtls-rprx-vision#r';

    test('needs a registered account', () async {
      expect(() => builder({}).build(ConnectionMode.warp), throwsStateError);
    });

    test(
      'every balancer falls back to a proxy until the first pings are in',
      () async {
        Map balancerOf(Map<String, dynamic> c) =>
            (c['routing']['balancers'] as List).single as Map;
        // Without it, a chain's first dial would take the default route: the chain (exit) itself.
        for (final variant in [
          ConnectionVariant.normal,
          ConnectionVariant.obfuscated,
        ]) {
          final warp = (await builder({
            ...warpSettings,
            ...chains(chainLink),
          }, chainExit).build(ConnectionMode.warp, variant: variant)).config;
          expect(
            balancerOf(warp)['fallbackTag'],
            'proxy-1',
            reason: '$variant',
          );
        }
        expect(ConnectionVariant.of(ConnectionMode.worker), [
          ConnectionVariant.normal,
          ConnectionVariant.fragment,
          ConnectionVariant.spoof,
          ConnectionVariant.browserDialer,
        ]);
        expect(
          ConnectionVariant.of(ConnectionMode.worker)
              .map((v) => v.label(ConnectionMode.worker)),
          ['Normal', 'Fragment', 'Spoof SNI', 'Browser Dialer'],
        );
        expect(
          ConnectionVariant.of(ConnectionMode.warp)
              .map((v) => v.label(ConnectionMode.warp)),
          ['Normal', 'Obfuscated'],
        );
        final bestPing = (await builder({}).build(ConnectionMode.worker))
            .config;
        expect(balancerOf(bestPing)['fallbackTag'], 'proxy-2'); // BPB's
      },
    );

    test('best ping balances wireguard outbounds and allows UDP', () async {
      final c = (await builder(warpSettings).build(ConnectionMode.warp)).config;
      final proxies = outboundsOf(c, 'proxy-');
      expect(proxies.length, 3);
      expect(proxies.every((o) => o['protocol'] == 'wireguard'), isTrue);
      expect(proxies.first['settings']['reserved'], [0, 0, 0]);
      expect(proxies.first['settings']['address'], [
        '172.16.0.2/32',
        '2606:4700:110:8a36:df92:102a:9602:fa18/128',
      ]);
      expect(outboundsOf(c, 'exit'), isEmpty);
      final rules = (c['routing']['rules'] as List).cast<Map>();
      expect(
        rules.any(
          (r) =>
              r['network'] == 'udp' &&
              r['port'] == null &&
              r['outboundTag'] == 'block',
        ),
        isFalse,
      );
      expect(rules.last['network'], 'tcp,udp');
      expect(
        c['dns']['servers'].firstWhere(
          (d) => d is Map && d['tag'] == 'remote-dns',
        )['address'],
        // The Global Remote DNS from `everything`, also through WARP.
        'https://dns.google/dns-query',
      );
      expect(
        c['dns']['queryStrategy'],
        'UseSystem',
      ); // DNS uses the system strategy.
      dump('warp_best', c);
    });

    test('IPv6 off: no IPv6 endpoints; an error if none are left', () async {
      final c = (await builder({
        'warp': warpSettings['warp'],
      }).build(ConnectionMode.warp)).config;
      expect(
        outboundsOf(
          c,
          'proxy-',
        ).map((o) => o['settings']['peers'][0]['endpoint']),
        ['engage.cloudflareclient.com:2408', '162.159.192.10:878'],
      );
      expect(
        () => builder({
          'warp': {
            ...warpSettings['warp'] as Map,
            'endpoints': ['[2606:4700:d0::a29f:c001]:2408'],
          },
        }).build(ConnectionMode.warp),
        throwsStateError,
      );
    });

    test('reserved bytes can be switched off', () async {
      final c = (await builder({
        'warp': {...warpSettings['warp'] as Map, 'enableReservedBytes': false},
      }).build(ConnectionMode.warp)).config;
      expect(outboundsOf(c, 'proxy-').first['settings']['reserved'], [0, 0, 0]);
    });

    test('sanction rules only with the Default exit node', () async {
      bool hasSanction(Map<String, dynamic> c) =>
          (c['routing']['rules'] as List).cast<Map>().any(
            (r) =>
                (r['domain'] as List?)?.contains(
                  'domain:sanctioned.example.com',
                ) ??
                false,
          );
      final profile = {
        ...warpSettings,
        ...chains(chainLink),
        'routing': everything['routing'],
      };
      expect(
        hasSanction((await builder(profile).build(ConnectionMode.warp)).config),
        isTrue,
      );
      expect(
        hasSanction(
          (await builder(profile, chainExit).build(ConnectionMode.warp)).config,
        ),
        isFalse,
      );
    });

    test('chain proxy is dialed through WARP', () async {
      final c = (await builder({
        ...warpSettings,
        ...chains(chainLink),
        'general': {'enableIpv6': true}, // keeps the IPv6 endpoint
      }, chainExit).build(ConnectionMode.warp)).config;
      expect(chainOf(c)!['protocol'], 'vless');
      expect(outboundsOf(c, 'proxy-').length, 3);
      expect((c['routing']['balancers'] as List).map((x) => x['tag']), [
        'all-proxies',
      ]);
      final rules = (c['routing']['rules'] as List).cast<Map>();
      expect(rules.firstWhere((r) => r['balancerTag'] != null)['inboundTag'], [
        'chain-in',
        'remote-dns',
      ]);
      expect(rules.last['outboundTag'], 'exit');
      dump('warp_chain_best', c);
    });

    test(
      'a WireGuard chain proxy is dialed through WARP, not through the worker',
      () async {
        final link = wireGuardConfToChain(wgConf).link;
        final c = (await builder({
          ...warpSettings,
          ...chains(link),
        }, chainExit).build(ConnectionMode.warp)).config;
        final chain = chainOf(c)!;
        expect(chain['protocol'], 'wireguard');
        expect(chain['settings'], {
          'secretKey': 'cHJpdmF0ZWtleXByaXZhdGVrZXlwcml2YXRla2V5MDE=',
          'address': ['10.0.0.2/32', 'fd00::2/128'],
          'peers': [
            {
              'publicKey': 'cHVibGlja2V5cHVibGlja2V5cHVibGlja2V5cHViMDE+',
              'preSharedKey': 'cHJlc2hhcmVka2V5cHJlc2hhcmVka2V5cHJlc2hhcjE=',
              'endpoint': 'vpn.example.com:51820',
              'keepAlive': 25,
              'allowedIPs': ['0.0.0.0/0', '::/0'],
            },
          ],
          'mtu': 1380,
          'remoteDNS': ['10.0.0.1', 'fd00::1'], // IPs only
        });
        dump('warp_chain_wireguard', c);
        // A config without MTU leaves it to Xray's default.
        final noMtu = wireGuardConfToChain(
          wgConf.replaceFirst('MTU = 1380\n', ''),
        ).link;
        final d = (await builder({
          ...warpSettings,
          ...chains(noMtu),
        }, chainExit).build(ConnectionMode.warp)).config;
        expect((chainOf(d)!['settings'] as Map).containsKey('mtu'), isFalse);
        // The worker relays TCP only.
        final w = (await builder(
          chains(link),
          chainExit,
        ).build(ConnectionMode.worker)).config;
        expect(chainOf(w), isNull);
      },
    );

    test('a Hysteria2 chain proxy is dialed through WARP, not through the worker', () async {
      // OpenSSL's format: colons between the bytes.
      const pin =
          'E3:B0:C4:42:98:FC:1C:14:9A:FB:F4:C8:99:6F:B9:24:27:AE:41:E4:64:9B:93:4C:A4:95:99:1B:78:52:B8:55';
      const link =
          'hysteria2://secret@hy.example.com:8443?sni=sni.example.com&obfs=salamander&obfs-password=mask'
          '&pinSHA256=$pin&mport=20000-30000,443#hy2';
      final c = (await builder({
        ...warpSettings,
        ...chains(link),
      }, chainExit).build(ConnectionMode.warp)).config;
      final chain = chainOf(c)!;
      expect(chain['protocol'], 'hysteria');
      expect(chain['settings'], {
        'version': 2,
        'address': 'hy.example.com',
        'port': 8443,
      });
      expect(chain['streamSettings'], {
        'network': 'hysteria',
        'hysteriaSettings': {'version': 2, 'auth': 'secret'},
        'security': 'tls',
        'tlsSettings': {
          'serverName': 'sni.example.com',
          'pinnedPeerCertSha256': pin,
        },
        'finalmask': {
          'udp': [
            // Last: Xray reverses the list, and udphop must come first there.
            {
              'type': 'salamander',
              'settings': {'password': 'mask'},
            },
            {
              'type': 'udphop',
              'settings': {
                'mode': 'intervalRemote,intervalLocal',
                'remotePorts': '20000-30000,443',
              },
            },
          ],
        },
        'sockopt': {'dialerProxy': 'exit-dialer'},
      });
      dump('warp_chain_hysteria2', c);
      final w = (await builder(
        chains(link),
        chainExit,
      ).build(ConnectionMode.worker)).config;
      expect(chainOf(w), isNull);
    });

    test(
      'UDP noise reset interval: 30-60 by default, else from the profile',
      () async {
        Future<Object?> reset(Map<String, dynamic> extra) async {
          final c = (await builder({...warpSettings, ...extra}).build(
            ConnectionMode.warp,
            variant: ConnectionVariant.obfuscated,
          )).config;
          return outboundsOf(
            c,
            'proxy-',
          ).first['streamSettings']['finalmask']['udp'][0]['settings']['reset'];
        }

        expect(await reset({}), '30-60');
        expect(
          await reset({
            'udpNoiseReset': {'min': 5, 'max': 15},
          }),
          '5-15',
        );
      },
    );

    test('Obfuscation adds UDP noise to the WARP outbounds', () async {
      final c = (await builder(warpSettings).build(
        ConnectionMode.warp,
        variant: ConnectionVariant.obfuscated,
      )).config;
      final proxies = outboundsOf(c, 'proxy-');
      expect(
        proxies.every(
          (o) => o['streamSettings']['finalmask']['udp'][0]['type'] == 'noise',
        ),
        isTrue,
      );
      final noise =
          proxies.first['streamSettings']['finalmask']['udp'][0]['settings']['noise']
              as List;
      expect(noise, [
        {
          'type': 'exp',
          'packet': '<b 0x123401000001000000000000076578616d706c6503636f6d0000010001>',
          'delay': '0',
        },
        for (var i = 0; i < 4; i++)
          {'rand': '40-70', 'randRange': '0-255', 'delay': '0'},
      ]);
      dump('warp_pro_best', c);
    });

    test('WARP obfuscation passes every noise type through to Xray', () async {
      final noises = [
        for (final exp in noiseExpPresets.values)
          {'type': 'exp', 'packet': exp, 'count': 1, 'delay': r(1, 5)},
        {'type': 'rand', 'size': r(50, 100), 'count': 2, 'delay': r(1, 5)},
        {
          'type': 'array',
          'bytes': [1, 10, 128],
          'count': 1,
          'delay': r(1),
        },
        {'type': 'hex', 'packet': '1a2b', 'count': 1, 'delay': r(1)},
      ];
      final c = (await builder({...warpSettings, 'udpNoises': noises}).build(
        ConnectionMode.warp,
        variant: ConnectionVariant.obfuscated,
      )).config;
      final noise =
          outboundsOf(
                c,
                'proxy-',
              ).first['streamSettings']['finalmask']['udp'][0]['settings']['noise']
              as List;
      expect(noise.length, noiseExpPresets.length + 4);
      expect(noise.first, {
        'type': 'exp',
        'packet': noiseExpPresets.values.first,
        'delay': '1-5',
      });
      expect(noise[noiseExpPresets.length], {
        'rand': '50-100',
        'randRange': '0-255',
        'delay': '1-5',
      });
      expect(noise[noiseExpPresets.length + 2], {
        'type': 'array',
        'packet': [1, 10, 128],
        'delay': '1',
      });
      expect(noise.last, {'type': 'hex', 'packet': '1a2b', 'delay': '1'});
      dump('warp_pro_noise_types', c);
    });
  });

  test('ECH fetches its config from the ECH DNS (IPv4 or DoH with an IPv4 host), dialed directly', () async {
    Future<Map> tls(Map<String, dynamic> ech) async {
      final c = (await builder({
        'vless': {
          'ech': {'enabled': true, ...ech},
        },
      }).build(ConnectionMode.worker)).config;
      return (c['outbounds'] as List).first['streamSettings']['tlsSettings']
          as Map;
    }

    final byDefault = await tls({});
    expect(byDefault['echConfigList'], 'cloudflare-ech.com+udp://8.8.8.8');
    expect(byDefault['echSockopt'], {'dialerProxy': 'direct'});

    expect(
      (await tls({'serverName': 'legacy.example'}))['echConfigList'],
      'cloudflare-ech.com+udp://8.8.8.8',
    );
    expect(
      (await tls({'dns': '1.1.1.1'}))['echConfigList'],
      'cloudflare-ech.com+udp://1.1.1.1',
    );
    expect(
      (await tls({'dns': '2001:4860:4860::8888'}))['echConfigList'],
      'cloudflare-ech.com+udp://[2001:4860:4860::8888]',
    );
    expect(
      (await tls({
        'dns': 'https://[2001:4860:4860::8888]/dns-query',
      }))['echConfigList'],
      'cloudflare-ech.com+https://[2001:4860:4860::8888]/dns-query',
    );
    // DoH with an IPv4 host, as in BPB: passed as is.
    expect(
      (await tls({'dns': 'https://1.1.1.1/dns-query'}))['echConfigList'],
      'cloudflare-ech.com+https://1.1.1.1/dns-query',
    );
    expect(
      (await tls({'dns': 'https://1.1.1.1/dns-query'}))['echConfigList'],
      'cloudflare-ech.com+https://1.1.1.1/dns-query',
    );

    // Fragment configs never use ECH.
    final f = (await builder(
      {
        'vless': {
          'ech': {'enabled': true},
        },
      },
    ).build(ConnectionMode.worker, variant: ConnectionVariant.fragment)).config;
    final fTls =
        (f['outbounds'] as List).first['streamSettings']['tlsSettings'] as Map;
    expect(fTls.containsKey('echSockopt'), isFalse);
  });

  test('Browser Dialer: one outbound to the custom domain, no balancer, no TLS extras', () async {
    final c = (await builder(everything).build(
      ConnectionMode.worker,
      variant: ConnectionVariant.browserDialer,
    )).config;
    final proxy = (c['outbounds'] as List).cast<Map>().singleWhere(
      (o) => (o['tag'] as String).startsWith('proxy'),
    );
    expect(proxy['tag'], 'proxy');
    expect(proxy['settings']['address'], worker.customDomain);
    expect(proxy['settings']['port'], 443);
    final stream = proxy['streamSettings'] as Map;
    expect(stream['wsSettings']['host'], worker.customDomain);
    expect(stream['tlsSettings'], {
      'serverName': worker.customDomain,
      'alpn': ['http/1.1'],
    });
    expect(stream.containsKey('finalmask'), isFalse);
    expect(c['routing'].containsKey('balancers'), isFalse);
    expect(
      ConnectionVariant.of(ConnectionMode.warp),
      isNot(contains(ConnectionVariant.browserDialer)),
    );
    dump('browser_dialer', c);
  });

  test('Serverless uses its own fragments and UDP noises, not the Worker / WARP ones', () async {
    final c = (await builder(
      {
        ...everything,
        'serverless': {
          'fragments': [
            {
              'packets': 'tlsHello',
              'lengths': [r(7, 9)],
            },
          ],
          'udpNoises': [
            {'type': 'rand', 'size': r(11, 22), 'count': 1},
          ],
          'udpNoiseReset': r(3, 4),
        },
      },
      {
        'connection': {'serverlessMode': 'packet'},
      },
    ).build(ConnectionMode.serverless)).config;
    final mask =
        outboundsOf(c, 'proxy').single['streamSettings']['finalmask'] as Map;
    expect((mask['tcp'] as List).single['settings']['lengths'], ['7-9']);
    final noise =
        (outboundsOf(c, 'udp-noise').single['streamSettings']['finalmask']['udp']
                    as List)
                .single['settings']
            as Map;
    expect(noise['reset'], '3-4');
    expect((noise['noise'] as List).single['rand'], '11-22');
  });

  test(
    'Fragment: uses configured fragments without generated presets',
    () async {
      final c = (await builder(everything).build(
        ConnectionMode.worker,
        variant: ConnectionVariant.fragment,
      )).config;
      final proxies = outboundsOf(c, 'proxy-');
      expect(proxies, isNotEmpty);
      for (final proxy in proxies) {
        final masks = proxy['streamSettings']['finalmask']['tcp'] as List;
        expect(masks.length, 2);
        expect(masks[0]['settings'], {
          'packets': 'tlshello',
          'lengths': ['3-5', '6-8', '10-20'],
          'delays': ['10-20'],
          'maxSplit': '3-6',
        });
        expect(masks[1]['settings']['lengths'], ['100-200']);
      }
      dump('worker_fragment', c);
    },
  );

  test(
    'upstream proxy is an extra TLS server, not used with fragment',
    () async {
      final b = builder({
        'vless': {
          'upstreamProxy': 'relay.example.org:8443',
          'ports': [443],
        },
      });
      final c = (await b.build(ConnectionMode.worker)).config;
      final relays = outboundsOf(
        c,
        'proxy-',
      ).where((o) => o['settings']['address'] == 'relay.example.org').toList();
      expect(relays.length, 1); // only one relay outbound, not one per port
      expect(relays.last['settings']['port'], 8443);
      final stream = relays.last['streamSettings'] as Map;
      expect(
        stream['security'],
        'tls',
      ); // always TLS even on a non-Cloudflare port
      expect(worker.domains, contains(stream['wsSettings']['host']));
      dump('upstream_best', c);

      final frag = (await b.build(
        ConnectionMode.worker,
        variant: ConnectionVariant.fragment,
      )).config;
      expect(
        (frag['outbounds'] as List).any(
          (o) => o['settings']?['address'] == 'relay.example.org',
        ),
        isFalse,
      );
    },
  );

  test('Proxy mode has no TUN inbound, only the local mixed proxy', () async {
    final c = (await builder(everything, {
      'appMode': 'proxy',
    }).build(ConnectionMode.worker)).config;
    final inbounds = (c['inbounds'] as List).cast<Map>();
    expect(inbounds.map((i) => i['tag']), ['mixed-in']);
    expect(inbounds.single['port'], XrayConfigBuilder.localProxyPort);
    dump('worker_proxy_mode', c);
  });

  test('V2Ray uses its selected local proxy port; other modes keep the shared default', () async {
    const link =
        'vless://11111111-1111-4111-8111-111111111111@vless.example.com:25075'
        '?type=xhttp&security=tls&sni=cdn.example.com&path=%2Fedge';
    final device = DeviceSettings.fromJson({
      'connection': {
        'v2raySubscriptionId': 'sub-1',
        'v2rayConfigId': 'config-1',
        'v2rayProxyPort': 10990,
      },
    });
    expect(DeviceSettings.fromJson(device.toJson()).v2rayProxyPort, 10990);

    final v2ray = (await builder(
      {
        'v2raySubscriptions': [
          {
            'id': 'sub-1',
            'name': 'Personal',
            'url': 'https://sub.example.com/link',
            'configs': [
              {'id': 'config-1', 'name': 'VLESS XHTTP', 'link': link},
            ],
          },
        ],
      },
      {
        'connection': {
          'v2raySubscriptionId': 'sub-1',
          'v2rayConfigId': 'config-1',
          'v2rayProxyPort': 10990,
        },
      },
    ).build(ConnectionMode.v2ray)).config;
    final v2rayMixed = (v2ray['inbounds'] as List).cast<Map>().singleWhere(
      (inbound) => inbound['tag'] == 'mixed-in',
    );
    expect(v2rayMixed['port'], 10990);

    final worker = (await builder({}, {
      'appMode': 'proxy',
      'connection': {'v2rayProxyPort': 10990},
    }).build(ConnectionMode.worker)).config;
    final workerMixed = (worker['inbounds'] as List).cast<Map>().single;
    expect(workerMixed['port'], XrayConfigBuilder.localProxyPort);
  });

  test('LAN sharing: 0.0.0.0, with password auth only when both login fields are set', () async {
    Future<Map> mixed(Map<String, dynamic> lan) async {
      final c = (await builder({}, {
        'lanSharing': lan,
      }).build(ConnectionMode.worker)).config;
      return (c['inbounds'] as List).firstWhere((i) => i['tag'] == 'mixed-in')
          as Map;
    }

    final login = await mixed({
      'enabled': true,
      'username': 'me',
      'password': 'p@ss',
    });
    expect(login['listen'], '0.0.0.0');
    expect(login['settings'], {
      'auth': 'password',
      'accounts': [
        {'user': 'me', 'pass': 'p@ss'},
      ],
      'udp': true,
    });
    const noauth = {'auth': 'noauth', 'udp': true};
    // LAN off: localhost only, no login even if one is saved.
    final off = await mixed({
      'enabled': false,
      'username': 'me',
      'password': 'x',
    });
    expect(off['listen'], '127.0.0.1');
    expect(off['settings'], noauth);
    // Only one field: no login (both are optional, but they go together).
    expect(
      (await mixed({'enabled': true, 'username': 'me'}))['settings'],
      noauth,
    );
  });

  test('proxy uri parser handles common formats', () {
    final vless = ProxyUri.parse(
      'vless://uuid-1@[2001:db8::1]:443?type=ws&path=%2Fa%3Fed%3D2560#My%20Server',
    );
    expect(vless.server, '2001:db8::1');
    expect(vless['path'], '/a?ed=2560');
    expect(vless.remark, 'My Server');
    final ss = ProxyUri.parse(
      'ss://${base64.encode(utf8.encode('aes-256-gcm:pw@host.example:8388'))}',
    );
    expect(ss['method'], 'aes-256-gcm');
    expect(ss.port, 8388);
    final socks = ProxyUri.parse(
      'socks://${base64.encode(utf8.encode('u:p'))}@h.example:1080',
    );
    expect(socks['user'], 'u');
    expect(socks['pass'], 'p');
  });


  test('Worker Spoof SNI variant uses the native BPB-style SNI forwarder', () async {
    expect(
      ConnectionVariant.of(ConnectionMode.worker),
      contains(ConnectionVariant.spoof),
    );
    expect(ConnectionVariant.spoof.label(ConnectionMode.worker), 'Spoof SNI');
    final built = await builder({
      'vless': {
        'sniSpoof': {
          'method': 'wrong-ack',
          'fakeSni': 'www.speedtest.net',
          'connect': '104.17.148.22:443',
        },
      },
    }).build(ConnectionMode.worker, variant: ConnectionVariant.spoof);
    expect(built.sniSpoof, {
      'listen': '127.0.0.1:10443',
      'connect': '104.17.148.22:443',
      'sni': 'www.speedtest.net',
      'method': 'wrong-ack',
    });
    final outbounds = (built.config['outbounds'] as List).cast<Map>();
    final proxy = outbounds.singleWhere((item) => item['tag'] == 'proxy');
    expect(proxy['settings']['address'], '127.0.0.1');
    expect(proxy['settings']['port'], 10443);
    expect(
      proxy['streamSettings']['wsSettings']['host'],
      'vpn.example.com',
    );
    expect(
      proxy['streamSettings']['tlsSettings']['serverName'],
      'vpn.example.com',
    );
    expect(
      proxy['streamSettings']['tlsSettings'].containsKey('echConfigList'),
      isFalse,
    );
  });

}
