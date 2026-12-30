import 'package:notdev_vpn/models/settings.dart';
import 'package:notdev_vpn/state/app_state.dart';
import 'package:notdev_vpn/services/vpn_channel.dart';
import 'package:notdev_vpn/services/xray_config.dart';
import 'package:notdev_vpn/ui/prefs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'GOOL maps MASQUE outer settings and GOOL inner settings to Aether env',
    () {
      final device = DeviceSettings.fromJson({
        'aether': {
          'scanMode': 'balanced',
          'ipVersion': 'both',
          'masqueDns': '1.1.1.1, 8.8.8.8',
          'masqueTransport': 'h2',
          'opener': 'quic-v2',
          'echEnabled': true,
          'echDns': 'udp://8.8.8.8',
          'echDomain': 'crypto.cloudflare.com',
          'masqueNoize': 'firewall',
          'masqueSni': 'masque.example',
          'tlsFingerprint': 'firefox',
          'masqueFragment': true,
          'masqueFragmentSize': '10-20',
          'masqueFragmentDelay': '5-10',
          'quicV2': false,
          'masqueEndpoints': ['masque.example:443', 'backup.example:443'],
          'wgDns': '9.9.9.9',
          'wgNoize': 'wg-noise',
          'wgEndpoints': ['wg.example:2408'],
          'goolNat64': 'NL',
          'goolInner': '  203.0.113.8:2408  ',
        },
      });

      final environment = buildAetherEnvironment(device, 'gool');
      expect(environment, {
        'AETHER_SCAN': 'balanced',
        'AETHER_IP': 'dual',
        'AETHER_DNS': '8.8.8.8',
        'AETHER_MASQUE_HTTP2': '1',
        'AETHER_MASQUE_SNI': 'masque.example',
        'AETHER_TLS_FINGERPRINT': 'firefox',
        'AETHER_ECH': 'auto',
        'AETHER_ECH_DNS': 'udp://8.8.8.8',
        'AETHER_ECH_DOMAIN': 'crypto.cloudflare.com',
        'AETHER_MASQUE_H2_FRAGMENT': '1',
        'AETHER_MASQUE_H2_FRAGMENT_SIZE': '10-20',
        'AETHER_MASQUE_H2_FRAGMENT_DELAY': '5-10',
        'AETHER_PEER': 'masque.example:443',
        'AETHER_NAT64': 'NL',
        'AETHER_GOOL_INNER': '203.0.113.8:2408',
      });
      expect(environment.containsKey('AETHER_OPENER'), isFalse);
      expect(environment.containsKey('AETHER_QUIC_V2'), isFalse);
      expect(environment.containsKey('AETHER_WG_PEER'), isFalse);
      expect(environment.containsKey('AETHER_WG_KEEPALIVE'), isFalse);

      final scanEnvironment = buildAetherEnvironment(
        device,
        'gool',
        includeSavedEndpoint: false,
      );
      expect(scanEnvironment.containsKey('AETHER_PEER'), isFalse);
    },
  );

  test('one Global Remote DNS: default, legacy migration, Aether IPs', () {
    // Default everywhere.
    expect(const Profile().general.remoteDns.server, defaultRemoteDns);
    expect(defaultRemoteDns, 'https://8.8.8.8/dns-query');

    // Legacy profile values migrate, VLESS first, then MASQUE, then WARP;
    // a bare IP becomes DoH and a Cloudflare resolver becomes TCP.
    expect(
      Profile.fromJson({
        'vless': {
          'remoteDns': {'server': 'https://dns.google/dns-query'},
        },
        'warp': {'remoteDns': '9.9.9.9'},
      }).general.remoteDns.server,
      'https://dns.google/dns-query',
    );
    expect(
      Profile.fromJson({
        'masque': {'remoteDns': '9.9.9.9'},
        'warp': {'remoteDns': '8.8.4.4'},
      }).general.remoteDns.server,
      'https://9.9.9.9/dns-query',
    );
    expect(
      Profile.fromJson({
        'warp': {'remoteDns': '1.0.0.1'},
      }).general.remoteDns.server,
      'tcp://1.0.0.1',
    );
    // Old defaults alone do not override the new default.
    expect(
      Profile.fromJson({
        'warp': {'remoteDns': '1.1.1.1'},
        'masque': {'remoteDns': '1.1.1.1'},
      }).general.remoteDns.server,
      defaultRemoteDns,
    );
    // A stored Global value wins over every legacy value.
    expect(
      Profile.fromJson({
        'general': {
          'remoteDns': {'server': 'tcp://8.8.4.4'},
        },
        'warp': {'remoteDns': '9.9.9.9'},
      }).general.remoteDns.server,
      'tcp://8.8.4.4',
    );
    // Legacy keys are gone from the stored form.
    final migrated = Profile.fromJson({
      'warp': {'remoteDns': '9.9.9.9'},
    }).toSparseJson();
    expect(migrated.containsKey('warp'), isFalse);
    expect(migrated['general'], {
      'remoteDns': {'server': 'https://9.9.9.9/dns-query'},
    });

    // Legacy device values (V2Ray, then Aether) for AppState to migrate.
    expect(
      legacyDeviceRemoteDns({
        'connection': {'v2rayRemoteDns': 'https://dns.google/dns-query'},
        'aether': {'masqueDns': '9.9.9.9'},
      }),
      'https://dns.google/dns-query',
    );
    expect(
      legacyDeviceRemoteDns({
        'aether': {'masqueDns': '9.9.9.9,8.8.8.8', 'wgDns': '8.8.4.4'},
      }),
      'https://9.9.9.9/dns-query',
    );
    expect(
      legacyDeviceRemoteDns({
        'aether': {'masqueDns': '8.8.8.8', 'wgDns': '1.1.1.1'},
      }),
      isNull,
    );

    // Aether receives the Global resolver's IPs.
    const device = DeviceSettings();
    expect(
      buildAetherEnvironment(device, 'wg')['AETHER_DNS'],
      '8.8.8.8',
    );
    expect(
      buildAetherEnvironment(
        device,
        'masque',
        remoteDns: 'https://dns.google/dns-query',
      )['AETHER_DNS'],
      '8.8.8.8,8.8.4.4',
    );
    expect(
      buildAetherEnvironment(
        device,
        'gool',
        remoteDns: 'tcp://9.9.9.9',
      )['AETHER_DNS'],
      '9.9.9.9',
    );
  });

  test('Aether scan result preserves GOOL inner hop and MASQUE SNI', () {
    final result = AetherScanResult.fromJson({
      'endpoint': '162.159.198.1:4500',
      'pingMs': 42.5,
      'innerEndpoint': '162.159.192.1:2408',
      'masqueSni': 'cloudflare-ech.com',
    });
    expect(result.endpoint, '162.159.198.1:4500');
    expect(result.pingMs, 42.5);
    expect(result.innerEndpoint, '162.159.192.1:2408');
    expect(result.masqueSni, 'cloudflare-ech.com');
  });

  test('Aether MASQUE noise is omitted for H2 and applied for H3', () {
    final h2 = DeviceSettings.fromJson({
      'aether': {'masqueTransport': 'h2', 'masqueNoize': 'firewall'},
    });
    expect(
      buildAetherEnvironment(h2, 'masque').containsKey('AETHER_NOIZE'),
      isFalse,
    );

    final h3 = DeviceSettings.fromJson({
      'aether': {'masqueTransport': 'h3', 'masqueNoize': 'gfw'},
    });
    expect(buildAetherEnvironment(h3, 'masque')['AETHER_NOIZE'], 'gfw');
  });

  test(
    'Aether Opener is sent only for H3 and Auto follows the core default',
    () {
      for (final opener in ['auto', 'stun', 'quic-v2', 'off']) {
        final device = DeviceSettings.fromJson({
          'aether': {'masqueTransport': 'h3', 'opener': opener},
        });
        final environment = buildAetherEnvironment(device, 'masque');
        if (opener == 'auto') {
          expect(environment.containsKey('AETHER_OPENER'), isFalse);
        } else {
          expect(environment['AETHER_OPENER'], opener);
        }
      }

      final h2 = DeviceSettings.fromJson({
        'aether': {'masqueTransport': 'h2', 'opener': 'stun'},
      });
      expect(
        buildAetherEnvironment(h2, 'masque').containsKey('AETHER_OPENER'),
        isFalse,
      );
    },
  );

  test('Aether ECH defaults off and settings persist through sparse JSON', () {
    const defaults = DeviceSettings();
    expect(defaults.aetherEchEnabled, isFalse);
    expect(defaults.aetherEchDns, 'udp://1.1.1.1');
    expect(defaults.aetherEchDomain, 'cloudflare-ech.com');
    expect(defaults.aetherExitDialMode, 'default');
    final disabledEnvironment = buildAetherEnvironment(defaults, 'masque');
    expect(disabledEnvironment.containsKey('AETHER_ECH'), isFalse);
    expect(disabledEnvironment.containsKey('AETHER_ECH_DNS'), isFalse);
    expect(disabledEnvironment.containsKey('AETHER_ECH_DOMAIN'), isFalse);

    final configured = DeviceSettings.fromJson({
      'aether': {
        'echEnabled': true,
        'echDns': 'tcp://8.8.8.8',
        'echDomain': 'crypto.cloudflare.com',
      },
    });
    final restored = DeviceSettings.fromJson(configured.toSparseJson());
    expect(restored.aetherEchEnabled, isTrue);
    expect(restored.aetherEchDns, 'tcp://8.8.8.8');
    expect(restored.aetherEchDomain, 'crypto.cloudflare.com');
    final dialMode = DeviceSettings.fromJson({
      'aether': {'exitDialMode': 'oob.0,0'},
    });
    expect(
      DeviceSettings.fromJson(dialMode.toSparseJson()).aetherExitDialMode,
      'oob.0,0',
    );
  });

  test(
    'Aether endpoint import normalizer preserves every selected endpoint',
    () {
      final endpoints = List.generate(
        10,
        (index) => '162.159.198.${index + 1}:443',
      );
      expect(normalizeAetherScannedEndpoints(endpoints), endpoints);
      expect(
        normalizeAetherScannedEndpoints([
          ' 162.159.198.1:443 ',
          '',
          '162.159.198.1:443',
        ]),
        ['162.159.198.1:443'],
      );
      final device = DeviceSettings.fromJson({
        'aether': {'masqueEndpoints': endpoints},
      });
      expect(device.aetherMasqueEndpoints, endpoints);
      expect(
        DeviceSettings.fromJson(device.toSparseJson()).aetherMasqueEndpoints,
        endpoints,
      );
    },
  );

  test('AppState imports every selected Aether endpoint and scan metadata', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('bpb/state'),
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        const MethodChannel('bpb/state'),
        null,
      ),
    );
    final state = AppState(
      executablePathForTesting: r'C:\NotDev\test\NotDev-VPN.exe',
    );
    await state.init(startLanTimer: false);
    addTearDown(state.dispose);
    const endpoints = [
      '162.159.198.1:443',
      '162.159.198.2:8443',
      '162.159.198.3:8095',
    ];

    final imported = state.installAetherScannedEndpoints(
      'masque',
      endpoints,
      masqueSni: 'nodejs.org',
    );

    expect(imported, 3);
    expect(state.device.aetherMasqueEndpoints, endpoints);
    expect(state.device.aetherMasqueSni, 'nodejs.org');
  });

  test('V2Ray ping results merge across subscriptions and update per config', () {
    final state = AppState();
    state.updateV2rayPings({'config-a': '42 ms'});
    expect(state.v2rayPings, {'config-a': '42 ms'});
    state.updateV2rayPings({'config-a': '18 ms', 'config-b': 'Timeout'});
    expect(state.v2rayPings, {
      'config-a': '18 ms',
      'config-b': 'Timeout',
    });
    state.updateV2rayPings({'other-sub-config': '27 ms'});
    expect(state.v2rayPings, {
      'config-a': '18 ms',
      'config-b': 'Timeout',
      'other-sub-config': '27 ms',
    });
    state.dispose();
  });

  test(
    'AppState selects the GOOL protocol only for Aether Core GOOL connections',
    () {
      final device = DeviceSettings.fromJson({
        'aether': {
          'goolNat64': 'NL',
          'goolInner': '203.0.113.8:2408',
          'masqueEndpoints': ['masque.example:443'],
        },
      });

      final gool = aetherConnectionFor(
        ConnectionMode.gool,
        CoreType.aether,
        device,
      );
      expect(gool?.protocol, 'gool');
      expect(gool?.environment['AETHER_NAT64'], 'NL');
      expect(gool?.environment['AETHER_GOOL_INNER'], '203.0.113.8:2408');
      expect(gool?.environment['AETHER_PEER'], 'masque.example:443');

      expect(
        aetherConnectionFor(ConnectionMode.gool, CoreType.bpb, device),
        isNull,
      );
      expect(
        aetherConnectionFor(ConnectionMode.worker, CoreType.aether, device),
        isNull,
      );
    },
  );

  test('GOOL Windows start payload uses the Go request JSON field names', () {
    final fields = VpnChannel.aetherStartFields(
      configDir: r'C:\Users\test\AppData\Local\NotDev\aether',
      protocol: 'gool',
      environment: const {
        'AETHER_NAT64': 'NL',
        'AETHER_GOOL_INNER': '203.0.113.8:2408',
        'AETHER_MASQUE_HTTP2': '1',
        'AETHER_MASQUE_SNI': 'masque.example',
        'AETHER_PEER': 'masque.example:443',
      },
    );
    expect(fields.keys.toSet(), {
      'aetherConfigDir',
      'aetherProtocol',
      'aetherEnvironment',
    });
    expect(fields['aetherProtocol'], 'gool');
    expect(fields['aetherConfigDir'], contains(r'NotDev\aether'));
    expect(fields['aetherEnvironment'], {
      'AETHER_NAT64': 'NL',
      'AETHER_GOOL_INNER': '203.0.113.8:2408',
      'AETHER_MASQUE_HTTP2': '1',
      'AETHER_MASQUE_SNI': 'masque.example',
      'AETHER_PEER': 'masque.example:443',
    });
  });

  test('Aether GOOL settings default safely and persist', () {
    const defaults = DeviceSettings();
    expect(defaults.aetherGoolEnabled, isFalse);
    expect(defaults.aetherGoolNat64, 'auto');
    expect(defaults.aetherGoolInner, isEmpty);

    final configured = DeviceSettings.fromJson({
      'aether': {
        'goolEnabled': true,
        'goolNat64': 'GB',
        'goolInner': '198.51.100.8:2408',
      },
    });
    final restored = DeviceSettings.fromJson(configured.toSparseJson());
    expect(restored.aetherGoolEnabled, isTrue);
    expect(restored.aetherGoolNat64, 'GB');
    expect(restored.aetherGoolInner, '198.51.100.8:2408');

    final invalid = DeviceSettings.fromJson({
      'aether': {'goolNat64': 'XX'},
    });
    expect(invalid.aetherGoolNat64, 'auto');

    // AppState.write strips the "device." prefix before calling
    // DeviceSettings.updated. Verify the matching model paths and storage section.
    final edited = defaults
        .updated('aether.goolNat64', 'NL')
        .updated('aether.goolInner', '203.0.113.8:2408');
    final sparse = edited.toSparseJson();
    expect(sparse['aether'], {
      'goolNat64': 'NL',
      'goolInner': '203.0.113.8:2408',
    });
    expect(sparse.containsKey('connection'), isFalse);

    final pathRestored = DeviceSettings.fromJson(sparse);
    expect(pathRestored.aetherGoolNat64, 'NL');
    expect(pathRestored.aetherGoolInner, '203.0.113.8:2408');
  });

  test('custom SNI and NAT64 prefixes persist and reach their cores', () {
    const customSni = 'edge.example.net';
    const customNat64 = '2a00:1098:2b::1:0:0/96';
    final profile = Profile.fromJson({
      'masque': {'sni': customSni},
    });
    expect(profile.masque.sni, customSni);

    final device = DeviceSettings.fromJson({
      'aether': {'masqueSni': customSni, 'goolNat64': customNat64},
    });
    expect(device.aetherMasqueSni, customSni);
    expect(device.aetherGoolNat64, customNat64);
    final restored = DeviceSettings.fromJson(device.toSparseJson());
    expect(restored.aetherMasqueSni, customSni);
    expect(restored.aetherGoolNat64, customNat64);
    expect(
      buildAetherEnvironment(device, 'masque')['AETHER_MASQUE_SNI'],
      customSni,
    );
    expect(buildAetherEnvironment(device, 'gool')['AETHER_NAT64'], customNat64);
  });

  test('custom SNI and NAT64 entry validators reject invalid values', () {
    expect(validateDomain('edge.example.net'), isNull);
    expect(validateDomain('not a domain'), isNotNull);
    expect(validateNat64Prefix('2a00:1098:2b::/96'), isNull);
    expect(validateNat64Prefix('2a00:1098:2b::1:0:0/96'), isNull);
    expect(validateNat64Prefix('192.0.2.1/96'), isNotNull);
    expect(validateNat64Prefix('2001:db8::/64'), isNotNull);
    expect(validateNat64Prefix('not-an-ipv6-prefix'), isNotNull);
  });

  test(
    'Aether GOOL builds the Aether Xray base without a WARP or MASQUE account',
    () async {
      final built = await XrayConfigBuilder(
        const Profile(),
        const DeviceSettings(),
        resolver: (host, {required ipv6}) async => ['1.1.1.1'],
      ).build(ConnectionMode.gool, core: CoreType.aether);

      final inbounds = (built.config['inbounds'] as List)
          .whereType<Map>()
          .toList();
      final outbounds = (built.config['outbounds'] as List)
          .whereType<Map>()
          .toList();
      expect(
        inbounds.any(
          (item) =>
              item['tag'] == 'aether-upstream' &&
              item['listen'] == '127.0.0.1' &&
              item['port'] == XrayConfigBuilder.aetherUpstreamPort,
        ),
        isTrue,
      );
      expect(outbounds.any((item) => item['tag'] == 'aether-direct'), isTrue);
      final aetherProxy = outbounds
          .where((item) => item['tag'] == 'proxy')
          .single;
      expect(aetherProxy['protocol'], 'socks');
      expect(
        (aetherProxy['settings'] as Map)['port'],
        XrayConfigBuilder.aetherListenPort,
      );
    },
  );

  test('GOOL is an Aether WireGuard-over-MASQUE connection mode', () {
    expect(ConnectionMode.gool.isWarpLike, isTrue);
    expect(ConnectionMode.gool.verifiesConnection, isTrue);
    expect(ConnectionMode.gool.needsWorker, isFalse);
    expect(ConnectionMode.gool.hasVariants, isFalse);
  });

  test('Home glow and Settings/side panel gradients default and persist independently', () {
    const defaults = DeviceSettings();
    expect(
      [
        defaults.homeCardBorderStyle,
        defaults.settingsCardBorderStyle,
        defaults.sidePanelBorderStyle,
        defaults.homeCardGlowColor,
        defaults.settingsCardGlowColor,
        defaults.sidePanelGlowColor,
        defaults.homeCardsGlass,
        defaults.settingsCardsGlass,
      ],
      [
        'glow',
        'gradient',
        'gradient',
        '#ff5500',
        '#8EDCFF',
        '#8EDCFF',
        true,
        true,
      ],
    );

    final configured = DeviceSettings.fromJson({
      'theme': {
        'homeCardBorderStyle': 'glow',
        'settingsCardBorderStyle': 'gradient',
        'sidePanelBorderStyle': 'classic',
        'homeCardGlowColor': '#B9FFDA',
        'settingsCardGlowColor': '#E5D2FF',
        'sidePanelGlowColor': '#FFE2B8',
        'homeCardsGlass': true,
        'settingsCardsGlass': false,
      },
    });
    final restored = DeviceSettings.fromJson(configured.toSparseJson());
    expect(
      [
        restored.homeCardBorderStyle,
        restored.settingsCardBorderStyle,
        restored.sidePanelBorderStyle,
        restored.homeCardGlowColor,
        restored.settingsCardGlowColor,
        restored.sidePanelGlowColor,
        restored.homeCardsGlass,
        restored.settingsCardsGlass,
      ],
      [
        'glow',
        'gradient',
        'classic',
        '#B9FFDA',
        '#E5D2FF',
        '#FFE2B8',
        true,
        false,
      ],
    );

    final invalid = DeviceSettings.fromJson({
      'theme': {'homeCardBorderStyle': 'invalid'},
    });
    expect(invalid.homeCardBorderStyle, 'glow');

    final migrated = DeviceSettings.fromJson({
      'schemaVersion': 1,
      'theme': {
        'homeCardBorderStyle': 'gradient',
        'homeCardGlowColor': '#FF9800',
        'settingsCardBorderStyle': 'classic',
      },
    });
    expect(migrated.homeCardBorderStyle, 'glow');
    expect(migrated.homeCardGlowColor, '#ff5500');
    expect(migrated.settingsCardBorderStyle, 'classic');
    expect(migrated.toSparseJson()['schemaVersion'], 2);

    final currentCustom = DeviceSettings.fromJson({
      'schemaVersion': 2,
      'theme': {
        'homeCardBorderStyle': 'gradient',
        'homeCardGlowColor': '#FF9800',
      },
    });
    expect(currentCustom.homeCardBorderStyle, 'gradient');
    expect(currentCustom.homeCardGlowColor, '#FF9800');
  });

  test('V2Ray selections, private subscriptions and fragment presets persist safely', () {
    final device = DeviceSettings.fromJson({
      'connection': {
        'type': 'v2ray',
        'v2raySubscriptionId': 'sub-1',
        'v2rayConfigId': 'config-1',
        'v2rayMode': 'fragment',
      },
    });
    final restoredDevice = DeviceSettings.fromJson(device.toSparseJson());
    expect(restoredDevice.connectionType, 'v2ray');
    expect(restoredDevice.v2raySubscriptionId, 'sub-1');
    expect(restoredDevice.v2rayConfigId, 'config-1');
    expect(restoredDevice.v2rayMode, 'fragment');

    const subscription = V2raySubscription(
      id: 'sub-1',
      name: 'Personal',
      url: 'https://sub.example.com/private-token',
      configs: [
        ChainProxy(
          id: 'config-1',
          name: 'Primary',
          link: 'vless://11111111-1111-4111-8111-111111111111@example.com:443#Primary',
        ),
      ],
      upload: 12,
      download: 34,
      total: 1000,
    );
    const profile = Profile(
      v2raySubscriptions: [subscription],
      v2rayFragments: [
        Fragment(lengths: [Range(3, 5)]),
      ],
    );
    final restored = Profile.fromJson(profile.toSparseJson());
    expect(restored.v2raySubscriptions.single.url, subscription.url);
    expect(restored.v2raySubscriptions.single.configs.single.id, 'config-1');
    expect(
      restored.v2raySubscriptions.single.upload +
          restored.v2raySubscriptions.single.download,
      46,
    );
    expect(restored.v2rayFragments.single.lengths, [const Range(3, 5)]);
    expect(profile.toExportJson().containsKey('v2raySubscriptions'), isFalse);
    expect(
      profile
          .keepingPrivate(Profile.fromJson({}))
          .v2raySubscriptions
          .single
          .url,
      subscription.url,
    );
  });

  test(
    'Geo routing defaults to Iran and tracks the installed country separately',
    () {
      final defaults = Profile.fromJson({});
      expect(defaults.routing.geoCountry, 'iran');
      expect(defaults.routing.geoFilesCountry, 'iran');
      expect(RoutingPresets.bypass.keys.toList(), ['bittorrent']);

      final selectedChina = defaults.updated('routing.country', 'china');
      expect(selectedChina.routing.geoCountry, 'china');
      expect(selectedChina.routing.geoFilesCountry, 'iran');

      final downloadedChina = selectedChina.updated(
        'routing.geoFilesCountry',
        'china',
      );
      expect(downloadedChina.routing.geoCountry, 'china');
      expect(downloadedChina.routing.geoFilesCountry, 'china');

      final unsupported = Profile.fromJson({
        'routing': {'country': 'unknown'},
      });
      expect(unsupported.routing.geoCountry, 'iran');
      final unknownFiles = Profile.fromJson({
        'routing': {'geoFilesCountry': 'unknown'},
      });
      expect(unknownFiles.routing.geoFilesCountry, 'unknown');
    },
  );

  const vless = ChainProxy(
    id: 'a1',
    name: 'VLESS',
    link: 'vless://x@192.0.2.1:443#VLESS',
  );
  const wg = ChainProxy(
    id: 'b2',
    name: 'WG',
    link: 'wireguard://cHJpdmF0ZQ%3D%3D@192.0.2.2:51820?publickey=cHVibGlj&address=10.0.0.2%2F32#WG',
  );

  test('Serverless defaults to Packet like BPB', () {
    expect(const DeviceSettings().serverlessMode, 'packet');
    final unknownMode = DeviceSettings.fromJson({
      'connection': {'serverlessMode': 'unknown'},
    });
    expect(XrayConfigBuilder.serverlessModeOf(unknownMode), ServerlessMode.packet);
    expect(
      XrayConfigBuilder.serverlessModeOf(
        DeviceSettings.fromJson({
          'connection': {'serverlessMode': 'packet'},
        }),
      ),
      ServerlessMode.packet,
    );
    expect(
      XrayConfigBuilder.serverlessModeOf(const DeviceSettings()),
      ServerlessMode.packet,
    );
  });

  test('selected DNS servers keep address and bootstrap lists', () {
    final settings = ServerlessDnsSettings.parse({
      'servers': [
        {
          'addresses': ['https://freedns.example/p1'],
          'bootstraps': ['76.76.2.11', '2606:1a40::11'],
        },
        {
          'addresses': ['8.8.8.8', '8.8.4.4'],
        },
      ],
    });

    expect(settings.servers[0].addresses, ['https://freedns.example/p1']);
    expect(settings.servers[0].bootstraps, ['76.76.2.11', '2606:1a40::11']);
    expect(settings.servers[1].addresses, ['8.8.8.8', '8.8.4.4']);
    expect(settings.servers[1].bootstraps, isEmpty);
    expect((settings.toJson()['servers'] as List).length, 2);
  });

  test('Serverless Domain Fronting only allows Default or Psiphon exits', () {
    DeviceSettings device(String exit) => DeviceSettings.fromJson({
      'connection': {'serverlessMode': 'domainFronting'},
      'exit': {
        'nodes': {'serverless': exit},
      },
    });

    expect(
      XrayConfigBuilder.exitFor(
        ConnectionMode.serverless,
        device('tor'),
        const [],
      ),
      ExitNode.worker,
    );
    expect(
      XrayConfigBuilder.exitFor(
        ConnectionMode.serverless,
        device('psiphon'),
        const [],
      ),
      ExitNode.psiphon,
    );
  });

  test('the chain proxy exit: per connection type, only with a chain proxy the type can carry', () {
    const device = DeviceSettings(
      exitNodes: {'worker': ExitNode.chain, 'warp': ExitNode.chain},
    );
    // No chain proxies: the worker is the exit.
    expect(
      XrayConfigBuilder.exitFor(ConnectionMode.worker, device, const []),
      ExitNode.worker,
    );
    expect(
      XrayConfigBuilder.exitFor(ConnectionMode.worker, device, const [vless]),
      ExitNode.chain,
    );
    // WireGuard is UDP: the worker can't carry it, WARP can.
    expect(
      XrayConfigBuilder.exitFor(ConnectionMode.worker, device, const [wg]),
      ExitNode.worker,
    );
    expect(
      XrayConfigBuilder.exitFor(ConnectionMode.warp, device, const [wg]),
      ExitNode.chain,
    );
    // The exit chosen for another type doesn't apply.
    expect(
      XrayConfigBuilder.exitFor(ConnectionMode.masque, device, const [vless]),
      ExitNode.worker,
    );
    // The chain chosen for the type, else the first one it can carry.
    const chosen = DeviceSettings(exitChains: {'warp': 'b2'});
    expect(
      XrayConfigBuilder.chainFor(ConnectionMode.warp, chosen, const [
        vless,
        wg,
      ]),
      wg,
    );
    expect(
      XrayConfigBuilder.chainFor(ConnectionMode.worker, chosen, const [
        wg,
        vless,
      ]),
      vless,
    );
    expect(
      XrayConfigBuilder.chainFor(ConnectionMode.masque, chosen, const [
        vless,
        wg,
      ]),
      vless,
    );
    // Stored and read back; unknown exit nodes are dropped.
    final stored = DeviceSettings.fromJson(
      DeviceSettings.fromJson({
        'exit': {
          'nodes': {'warp': 'chain', 'tor': 'mars'},
          'chains': {'warp': 'b2'},
        },
      }).toJson(),
    );
    expect(
      [stored.exitNodes, stored.exitChains],
      [
        {'warp': ExitNode.chain},
        {'warp': 'b2'},
      ],
    );
    expect(
      [stored.exitNodeFor('warp'), stored.exitNodeFor('worker')],
      [ExitNode.chain, ExitNode.worker],
    );
  });

  test('chain proxies are saved and exported with their links', () {
    final p = Profile.fromJson({
      'chains': [
        vless.toJson(),
        {'id': 'c3'}, // no link: dropped
        wg.toJson(),
      ],
    });
    expect(p.chains.map((c) => c.id), ['a1', 'b2']);
    expect(p.toExportJson()['chains'], [vless.toJson(), wg.toJson()]);
  });

  test('legacy connection types become Worker and WARP variants', () {
    DeviceSettings device(Map<String, dynamic> connection) =>
        DeviceSettings.fromJson({'connection': connection});

    final fragment = device({'type': 'fragment'});
    expect(
      [fragment.connectionType, fragment.workerVariant],
      ['worker', 'fragment'],
    );
    final pro = device({'type': 'warpPro'});
    expect(
      [pro.connectionType, pro.warpVariant, pro.workerVariant],
      ['warp', 'obfuscated', 'normal'],
    );
    final normal = device({'type': 'normal'});
    expect([normal.connectionType, normal.workerVariant], ['worker', 'normal']);
    expect(
      device({'type': 'warp', 'warpVariant': 'invalid'}).warpVariant,
      'normal',
    );
  });

  test('only current variant names are accepted from settings', () {
    DeviceSettings device(Map<String, dynamic> connection) =>
        DeviceSettings.fromJson({'connection': connection});

    expect(device({'workerVariant': 'fragment'}).workerVariant, 'fragment');
    expect(device({'workerVariant': 'spoof'}).workerVariant, 'spoof');
    expect(device({'warpVariant': 'obfuscated'}).warpVariant, 'obfuscated');
    expect(device({'masqueVariant': 'obfuscated'}).masqueVariant, 'obfuscated');
    expect(device({'workerVariant': 'unknown'}).workerVariant, 'normal');
    expect(device({'warpVariant': 'unknown'}).warpVariant, 'normal');
    expect(device({'masqueVariant': 'unknown'}).masqueVariant, 'normal');

    final canonical =
        DeviceSettings(
              workerVariant: 'spoof',
              warpVariant: 'obfuscated',
              masqueVariant: 'obfuscated',
            ).toJson()['connection']
            as Map;
    expect(canonical['workerVariant'], 'spoof');
    expect(canonical['warpVariant'], 'obfuscated');
    expect(canonical['masqueVariant'], 'obfuscated');
  });

  test('Worker SNI Spoof settings default to BPB method and persist', () {
    const defaults = Profile();
    expect(defaults.vless.sniSpoof.method, 'wrong-checksum');
    expect(defaults.vless.sniSpoof.fakeSni, '01d.ir');
    expect(defaults.vless.sniSpoof.connect, '104.17.148.22:443');

    final edited = defaults
        .updated('vless.sniSpoof.method', 'wrong-md5')
        .updated('vless.sniSpoof.fakeSni', 'www.example.net')
        .updated('vless.sniSpoof.connect', '104.17.148.22:8443');
    final restored = Profile.fromJson(edited.toSparseJson());
    expect(restored.vless.sniSpoof.method, 'wrong-md5');
    expect(restored.vless.sniSpoof.fakeSni, 'www.example.net');
    expect(restored.vless.sniSpoof.connect, '104.17.148.22:8443');
  });

  test('global ping and connection-info URLs default and persist', () {
    const defaults = DeviceSettings();
    expect(defaults.testPingUrl, DeviceSettings.defaultTestPingUrl);
    expect(defaults.connectionInfoUrl, DeviceSettings.defaultConnectionInfoUrl);
    expect(defaults.connectionInfoUrl, 'https://ipwho.is/{ip}');
    const ping = 'https://connectivity.example.test/ping';
    const info = 'https://geo.example.test/lookup/{ip}';
    final edited = defaults
        .updated('testPingUrl', ping)
        .updated('connectionInfoUrl', info);
    final restored = DeviceSettings.fromJson(edited.toSparseJson());
    expect(restored.testPingUrl, ping);
    expect(restored.connectionInfoUrl, info);
    expect(edited.toSparseJson()['testPingUrl'], ping);
    expect(edited.toSparseJson()['connectionInfoUrl'], info);
  });

  test('stored sparse: only values that differ from the defaults', () {
    expect(const Profile().toSparseJson(), {'schemaVersion': 2});
    expect(const DeviceSettings().toSparseJson(), {'schemaVersion': 2});
    final device = const DeviceSettings().updated('appendHttpProxy', true);
    expect(device.toSparseJson(), {
      'schemaVersion': 2,
      'appendHttpProxy': true,
      'theme': {'homeCardGlowColor': '#FF5500'},
    });
    expect(
      DeviceSettings.fromJson(device.toSparseJson()).appendHttpProxy,
      isTrue,
    );

    final p = const Profile().updated('vless.ech.enabled', true).updated(
      'warp.endpoints',
      ['162.159.192.1:500'],
    );
    expect(p.toSparseJson(), {
      'schemaVersion': 2,
      'vless': {
        'ech': {'enabled': true},
      },
      'warp': {
        'endpoints': ['162.159.192.1:500'],
      },
    });
    // Reading it back gives the same profile, defaults filled in.
    expect(Profile.fromJson(p.toSparseJson()).toJson(), p.toJson());
  });

  test(
    'routing strategy is stored sparsely and invalid values use the default',
    () {
      expect(
        const Profile().routing.domainStrategy,
        RoutingDomainStrategy.asIs,
      );
      final p = const Profile().updated(
        'routing.domainStrategy',
        'IPIfNonMatch',
      );
      expect(p.routing.domainStrategy, RoutingDomainStrategy.ipIfNonMatch);
      expect(p.toSparseJson()['routing'], {'domainStrategy': 'IPIfNonMatch'});
      expect(Profile.fromJson(p.toSparseJson()).toJson(), p.toJson());
      expect(
        Profile.fromJson({
          'routing': {'domainStrategy': 'unknown'},
        }).routing.domainStrategy,
        RoutingDomainStrategy.asIs,
      );
    },
  );

  test('a changed default reaches profiles that never set the value', () {
    final stored = const Profile().updated('vless.ports', [
      443,
      8443,
    ]).toSparseJson();
    expect(stored['vless'], {
      'ports': [443, 8443],
    });
    expect(
      (stored['vless'] as Map).containsKey('speedTestInterval'),
      isFalse,
    ); // so a new default applies
  });

  test('malformed or unknown values fall back to defaults', () {
    final p = Profile.fromJson({
      'general': {'enableIpv6': 'yes', 'localDns': 42},
      'vless': {
        'ports': 'all',
        'speedTestInterval': 30.7,
        'ech': {
          'enabled': true,
          'serverName': 'legacy.example',
          'dns': '1.1.1.1',
        },
      },
      'fragments': [
        {'packets': '1-4', 'lengths': 'x'},
      ],
      'routing': {
        'bypass': {
          'presets': {'iran': true, 'mars': true},
        },
      },
      'somethingElse': true,
    });
    expect(p.general.enableIpv6, isFalse);
    expect(p.general.localDns, '8.8.8.8');
    expect(p.vless.ports, [443]);
    expect(p.vless.speedTestInterval, 30);
    expect(p.vless.ech.dns, '1.1.1.1');
    expect(p.vless.ech.toJson(), {'enabled': true, 'dns': '1.1.1.1'});
    expect(
      p.fragments.single.packets,
      FragmentPackets.tlsHello,
    ); // not a preset → default
    expect(p.fragments.single.lengths, const [Range(100, 200)]);
    expect(p.routing.bypass.presets, {
      'bittorrent': false,
    }); // removed country toggles are ignored; BitTorrent remains independent
  });

  test('noise payload field follows the type', () {
    final noises = Profile.fromJson({
      'udpNoises': [
        {
          'type': 'rand',
          'size': {'min': 10, 'max': 20},
          'packet': 'ignored',
        },
        {
          'type': 'array',
          'bytes': [1, 2, 3],
        },
        {'type': 'exp', 'packet': '<r 8>'},
      ],
    }).udpNoises;
    expect(noises.map((n) => n.toJson()).toList(), [
      {
        'type': 'rand',
        'size': {'min': 10, 'max': 20},
        'count': 1,
        'delay': {'min': 1, 'max': 5},
      },
      {
        'type': 'array',
        'bytes': [1, 2, 3],
        'count': 1,
        'delay': {'min': 1, 'max': 5},
      },
      {
        'type': 'exp',
        'packet': '<r 8>',
        'count': 1,
        'delay': {'min': 1, 'max': 5},
      },
    ]);
  });

  test('export leaves out only the WARP account', () {
    final p = const Profile().updated('vless.cleanIps', ['1.1.1.1']).updated(
      'warp.account',
      {
        'privateKey': 'p',
        'publicKey': 'k',
        'ipv6': '2606:4700::1/128',
        'reserved': [1, 2, 3],
      },
    );
    final exported = p.toExportJson();
    expect(exported['vless'], {
      'cleanIps': ['1.1.1.1'],
    });
    expect(exported.containsKey('warp'), isFalse);
    expect(
      p
          .updated('general.remoteDns.server', 'https://9.9.9.9/dns-query')
          .toExportJson()['general'],
      {
        'remoteDns': {'server': 'https://9.9.9.9/dns-query'},
      },
    );
  });

  test('ECH export keeps DNS but drops the removed SNI setting', () {
    final p = Profile.fromJson({
      'vless': {
        'ech': {
          'enabled': true,
          'serverName': 'legacy.example',
          'dns': '1.1.1.1',
        },
      },
    });

    expect(p.vless.ech.toJson(), {'enabled': true, 'dns': '1.1.1.1'});
    expect((p.toExportJson()['vless'] as Map)['ech'], {
      'enabled': true,
      'dns': '1.1.1.1',
    });
  });

  test('Tor bridges: cleaned up, private (not exported) and kept on import / reset', () {
    final p = const Profile().updated('tor.bridges', [
      'Bridge webtunnel [2001:db8::1]:443 FP url=https://example.com/x ver=0.0.1',
      'snowflake 192.0.2.3:80 FP ice=stun:a.example:3478,stun:b.example:3478',
      'vmess://not-a-bridge',
    ]);
    expect(p.tor.bridges, [
      'webtunnel [2001:db8::1]:443 FP url=https://example.com/x ver=0.0.1',
      'snowflake 192.0.2.3:80 FP ice=stun:a.example:3478,stun:b.example:3478',
    ]);
    expect(p.toExportJson().containsKey('tor'), isFalse);
    expect(p.keepingPrivate(const Profile()).tor.bridges, p.tor.bridges);
  });

  test('LAN login only with sharing on and both fields set', () {
    DeviceSettings lan(Map<String, dynamic> v) =>
        DeviceSettings.fromJson({'lanSharing': v});
    expect(lan({'enabled': true, 'username': 'me', 'password': 'x'}).lanAuth, (
      user: 'me',
      pass: 'x',
    ));
    expect(
      lan({'enabled': false, 'username': 'me', 'password': 'x'}).lanAuth,
      isNull,
    );
    expect(lan({'enabled': true, 'username': 'me'}).lanAuth, isNull);
  });

  test('paths read and write nested values', () {
    final json = writePath({'a': 1}, 'b.c.d', true);
    expect(json, {
      'a': 1,
      'b': {
        'c': {'d': true},
      },
    });
    expect(readPath(json, 'b.c.d'), true);
    expect(readPath(json, 'b.x'), isNull);
  });

  group('Tor bridge choice', () {
    test('unknown bridge falls back to Snowflake AMP', () {
      expect(
        DeviceSettings.fromJson({
          'connection': {'torBridge': 'webtunnel'},
        }).torBridge,
        'snowflake-amp',
      );
    });

    test('Snowflake AMP is a recognized Tor bridge choice', () {
      expect(
        DeviceSettings.fromJson({
          'connection': {'torBridge': 'snowflake-amp'},
        }).torBridge,
        'snowflake-amp',
      );
    });
  });
  test(
    'Worker SNI Spoof settings parse, serialize and reject unknown methods',
    () {
    final settings = VlessSettings.parse({
      'sniSpoof': {
        'method': 'wrong-timestamp',
        'fakeSni': 'www.example.net',
        'connect': '104.17.148.22:443',
      },
    });
    expect(settings.sniSpoof.method, 'wrong-timestamp');
    expect(settings.sniSpoof.fakeSni, 'www.example.net');
    expect(settings.sniSpoof.connect, '104.17.148.22:443');
    expect(settings.toJson()['sniSpoof'], {
      'method': 'wrong-timestamp',
      'fakeSni': 'www.example.net',
      'connect': '104.17.148.22:443',
    });
    expect(
      VlessSettings.parse({'sniSpoof': {'method': 'unknown-method'}}).sniSpoof.method,
      'wrong-checksum',
    );
  });
}
