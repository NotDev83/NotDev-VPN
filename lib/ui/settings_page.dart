// ignore_for_file: use_build_context_synchronously

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../models/theme_color.dart';
import '../services/scanner_channel.dart';
import 'update_dialogs.dart';
import '../services/aether_scan_results.dart';
import '../services/cloudflare_api.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'cf_accounts_page.dart';
import 'chain_proxies_page.dart';
import 'v2ray_subscriptions_page.dart';
import 'cloudflare_scanner_page.dart';
import 'dns_page.dart';
import 'donation_page.dart';
import 'fragments_page.dart';
import 'firefox_vpn_settings_page.dart';
import '../product.dart';
import 'license_page.dart';
import 'noises_page.dart';
import 'per_app_page.dart';
import 'prefs.dart';
import 'theme.dart';
import 'tv.dart';
import 'routing_page.dart';
import 'app_toast.dart';
import 'tor_bridges_page.dart';
import 'tor_custom_bridges_pref.dart';
import 'ssh_settings_page.dart';
import 'statistics_page.dart';
import 'chip_menu.dart';

String? _validateAetherEchDns(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      !const {'udp', 'tcp', 'https'}.contains(uri.scheme.toLowerCase()) ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return 'Use udp://IP, tcp://IP, or a DNS-over-HTTPS URL';
  }
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'https' && (!isIp(uri.host) || uri.path.isNotEmpty)) {
    return 'UDP and TCP ECH DNS must use an IP address';
  }
  if (scheme == 'https' && !isIp(uri.host) && !isDomain(uri.host)) {
    return 'Enter a valid DNS-over-HTTPS host';
  }
  return null;
}

class _AetherEchTile extends StatelessWidget {
  const _AetherEchTile();

  void _setEnabled(BuildContext context, AppState state, bool enabled) {
    state.write('device.aether.echEnabled', enabled);
    if (enabled) _openSettings(context);
  }

  void _openSettings(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Encrypted Client Hello'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChoicePref(
              'device.aether.echDns',
              'ECH DNS',
              {
                'udp://1.1.1.1': 'udp://1.1.1.1',
                'udp://8.8.8.8': 'udp://8.8.8.8',
                'https://1.1.1.1/dns-query@sni=www.microsoft.com':
                    'https://1.1.1.1/dns-query@sni=www.microsoft.com',
                'https://doq.dns4all.eu/dns-query@address=194.0.5.3':
                    'https://doq.dns4all.eu/dns-query@address=194.0.5.3',
                'tcp://1.1.1.1': 'tcp://1.1.1.1',
                'tcp://8.8.8.8': 'tcp://8.8.8.8',
              },
              allowCustom: true,
              customHint: 'udp://1.1.1.1',
              customHelp:
                  'Aether accepts udp://IP, tcp://IP, or an https:// DoH URL.',
              customValidator: _validateAetherEchDns,
            ),
            ChoicePref(
              'device.aether.echDomain',
              'ECH Domain',
              {
                'cloudflare-ech.com': 'cloudflare-ech.com',
                'crypto.cloudflare.com': 'crypto.cloudflare.com',
                'ip.gs': 'ip.gs',
                'api.cloudflareclient.com': 'api.cloudflareclient.com',
                'consumer-masque.cloudflareclient.com':
                    'consumer-masque.cloudflareclient.com',
                'consumer-masque-proxy.cloudflareclient.com':
                    'consumer-masque-proxy.cloudflareclient.com',
              },
              allowCustom: true,
              customHint: 'cloudflare-ech.com',
              customHelp:
                  'Enter the domain that publishes the HTTPS ECH record.',
              customValidator: validateDomain,
            ),
          ],
        ),
        actions: [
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
    final enabled = state.readBool('device.aether.echEnabled');
    return ListTile(
      leading: const Icon(Symbols.lock_rounded),
      title: const Text('Encrypted Client Hello'),
      trailing: CompactSwitchSlot(
        child: Transform.scale(
          scale: 0.42,
          alignment: Alignment.centerRight,
          child: Switch(
            value: enabled,
            activeTrackColor: const Color(0xFF16A34A),
            activeThumbColor: Colors.white,
            onChanged: (value) => _setEnabled(context, state, value),
          ),
        ),
      ),
      onTap: () =>
          enabled ? _openSettings(context) : _setEnabled(context, state, true),
    );
  }
}

class _BrowserPrivacyTile extends StatelessWidget {
  const _BrowserPrivacyTile();

  Future<void> _showPrompt(BuildContext context) async {
    final trust = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Symbols.language_rounded, size: 34),
        title: const Text('Browser Privacy'),
        content: const Text(
          'To reduce mismatches between your VPN exit IP and the information '
          'websites receive from your browser, install GeoSpoof. It can align '
          'your browser time zone and reported language with your VPN location.\n\n'
          'GeoSpoof is an independent third-party extension, not part of NotDev VPN. '
          'You can review its details and choose the store for your browser '
          'on its official website. Installation and setup are always your choice.',
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFE05252),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hell, No'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A36A),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('I Trust You'),
          ),
        ],
      ),
    );
    if (trust == true && context.mounted) {
      await VpnChannel.openUrl('https://geospoof.com/');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Symbols.language_rounded),
      title: const Text('Browser Privacy'),
      subtitle: const Text(
        'Align browser language and time zone with your VPN IP. You can also improve browser privacy by adding geo spoof add-on to your browser.',
      ),
      trailing: const Icon(Symbols.open_in_new_rounded, size: 20),
      onTap: () => _showPrompt(context),
    );
  }
}

class _BrowserSecurityTestTile extends StatelessWidget {
  const _BrowserSecurityTestTile();

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Symbols.fact_check_rounded),
      title: const Text('Security Test'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Check your public IP and browser leak indicators after applying your settings.',
          ),
          const SizedBox(height: 4),
          InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            onTap: () => VpnChannel.openUrl('https://browserleaks.com/ip'),
            child: const Text('https://browserleaks.com/ip'),
          ),
        ],
      ),
      trailing: const Icon(Symbols.open_in_new_rounded, size: 20),
      onTap: () => VpnChannel.openUrl('https://browserleaks.com/ip'),
    );
  }
}

class _WebRtcProtectionPref extends StatelessWidget {
  const _WebRtcProtectionPref();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final enabled = state.readBool('general.webRtcLeakProtection');
    return ListTile(
      leading: const Icon(Symbols.security_rounded),
      title: const Text('WebRTC Leak Protection'),
      subtitle: const Text(
        'Chrome and Edge · Restart the browser to apply policy changes',
      ),
      trailing: CompactSwitchSlot(
        child: Transform.scale(
          scale: 0.5,
          alignment: Alignment.centerRight,
          child: Switch(
            value: enabled,
            activeTrackColor: const Color(0xFF16A34A),
            activeThumbColor: Colors.white,
            onChanged: (value) async {
            final verified = await state.setWebRtcLeakProtection(value);
            if (!context.mounted) return;
            AppToast.showSnackBar(
              context,
              SnackBar(
                content: Text(
                  !verified
                      ? 'WebRTC Leak Protection could not be verified. Check Windows browser policies.'
                      : value
                      ? 'WebRTC Leak Protection Enabled. You are Secure.'
                      : 'WebRTC Leak Protection Disabled. You are not Secure.',
                ),
                duration: const Duration(seconds: 4),
              ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _sectionsKey = GlobalKey<_SettingsSectionsState>();
  void _onSshSaveStateChanged(VoidCallback save, bool dirty) {}
  static const fingerprints = {
    'chrome': 'Chrome',
    'firefox': 'Firefox',
    'safari': 'Safari',
    'ios': 'iOS',
    'android': 'Android',
    'edge': 'Edge',
    '360': '360',
    'qq': 'QQ',
    'random': 'Random',
    'randomized': 'Randomized',
    'unsafe': 'Unsafe',
  };

  static const routingStrategy = {'AsIs': 'Speed', 'IPIfNonMatch': 'Accuracy'};

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = state.profile;
    final d = state.device;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            // Top back goes to the main Settings list, not one branch back.
            if (_sectionsKey.currentState?.goToRoot() != true) {
              Navigator.of(context).maybePop();
            }
          },
        ),
        title: const Text('Settings'),
        actions: [
          IconButton(
            tooltip: 'Reset settings',
            icon: const Icon(Symbols.settings_backup_restore_rounded),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Reset settings?'),
                  content: const Text(
                    'Proxy settings return to their defaults. VLESS Clean IPs, WARP and MASQUE '
                    'endpoints and Tor custom bridges are preserved.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              );
              if (ok == true) state.resetSettings();
            },
          ),
        ],
      ),
      body: _SettingsSections(
        key: _sectionsKey,
        onSectionChanged: (_) {},
        children: [
          const SectionHeader('Global'),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.link_rounded),
                title: const Text('Chain proxies'),
                subtitle: Text(switch (p.chains.length) {
                  0 => 'None added',
                  1 => '1 config',
                  final n => '$n configs',
                }),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        _CompactSettingsTheme(child: const ChainProxiesPage()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsCard(
            children: [
              const TextPref(
                'general.remoteDns.server',
                'Remote DNS',
                icon: Symbols.outbound_rounded,
                hint: 'https://8.8.8.8/dns-query',
                help:
                    'The one Remote DNS for every connection type (Worker, WARP, '
                    'MASQUE, Aether, GOOL, V2Ray and Firefox VPN). It can be a DoH '
                    'or TCP DNS, but not Cloudflare\'s, which a worker cannot reach.',
                validator: validateRemoteDns,
              ),
              const TextPref(
                'general.localDns',
                'Local DNS',
                icon: Symbols.home_rounded,
                hint: 'IP, tcp://IP or localhost',
                help:
                    'Resolves outbound domains and bypass routing rules. '
                    'It can be an UDP DNS, TCP DNS or "localhost" to use system DNS.',
                validator: validateLocalDns,
              ),
              const TextPref(
                'general.antiSanctionDns',
                'Anti Sanction DNS',
                icon: Symbols.account_circle_off_rounded,
                help:
                    'Resolves the sanctioned domains so they work over a direct connection. '
                    'This only applies to Serverless, WARP and MASQUE connections when Exit node is set to Default. '
                    'It can be UDP DNS, TCP DNS, DoQ or DoH.',
                validator: validateSanctionDns,
              ),
              SwitchPref(
                'general.enableFakeDns',
                'Fake DNS',
                icon: Symbols.dns_rounded,
                subtitle: defaultTargetPlatform == TargetPlatform.android
                    ? 'Faster; may break some apps'
                    : 'Faster but may not work with some apps',
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsCard(
            children: [
              const SwitchPref(
                'general.enableIpv6',
                'IPv6 connection',
                icon: Symbols.counter_6_rounded,
                subtitle: 'Enable it based on your ISP',
              ),
              const SwitchPref(
                'general.preferIpv6',
                'Prefer IPv6',
                icon: Symbols.counter_6_rounded,
                subtitle: 'Enable it based on your ISP',
              ),
              SwitchPref(
                'device.lanSharing.enabled',
                'Share over LAN',
                icon: Symbols.lan_rounded,
                subtitle: defaultTargetPlatform == TargetPlatform.android
                    ? 'Socks/HTTP proxy · port 10880'
                    : 'Share a Socks, HTTP proxy on port 10880',
              ),
              if (d.lanSharing) ...[
                const TextPref(
                  'device.lanSharing.username',
                  'Proxy username',
                  icon: Symbols.account_circle_rounded,
                  hint: 'Optional',
                  help:
                      'Recommended to set a username and password to only allow trusted devices. '
                      'Leave both empty for no login.',
                  allowEmpty: true,
                  validator: validateProxyUsername,
                ),
                const TextPref(
                  'device.lanSharing.password',
                  'Proxy password',
                  icon: Symbols.password_rounded,
                  hint: 'Optional',
                  help: 'Used only together with a username.',
                  allowEmpty: true,
                  secret: true,
                  validator: validateProxyPassword,
                ),
              ],
              const IntPref(
                'device.mtu',
                'VPN MTU',
                icon: Symbols.straighten_rounded,
                min: 1280,
                max: 9000,
              ),
              FutureBuilder<bool>(
                future: VpnChannel.supportsAppendHttpProxy,
                builder: (context, snapshot) => snapshot.data == true
                    ? SwitchPref(
                        'device.appendHttpProxy',
                        'Add HTTP proxy to VPN',
                        icon: Symbols.http_rounded,
                        subtitle: defaultTargetPlatform == TargetPlatform.android
                            ? 'For supported apps/browsers'
                            : 'Use proxy directly for supported apps, browsers',
                      )
                    : const SizedBox.shrink(),
              ),
              if (defaultTargetPlatform == TargetPlatform.android)
                ListTile(
                  leading: const Icon(Symbols.apps_rounded),
                  title: const Text('Per-app proxy'),
                  subtitle: Text(switch (d.perAppMode) {
                    PerAppMode.include =>
                      'Proxy selected apps (${d.perAppApps.length})',
                    PerAppMode.exclude =>
                      'Exclude selected apps (${d.perAppApps.length})',
                    PerAppMode.off => 'Proxy all apps',
                  }),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          _CompactSettingsTheme(child: const PerAppPage()),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 16),
          SettingsCard(
            children: [
              const ChoicePref(
                'device.testPingUrl',
                'Test Ping URL',
                {
                  'https://www.gstatic.com/generate_204': 'Google gstatic',
                  'https://connectivitycheck.gstatic.com/generate_204':
                      'Google Android connectivity check',
                  'https://www.google.com/generate_204': 'Google',
                  'https://www.youtube.com/generate_204': 'YouTube',
                  'https://www.googlevideo.com/generate_204': 'Google Video',
                  'http://cp.cloudflare.com/generate_204': 'Cloudflare',
                  'https://captive.apple.com/hotspot-detect.html':
                      'Apple captive portal check',
                  'https://www.apple.com/library/test/success.html':
                      'Apple success page',
                  'https://detectportal.firefox.com/success.txt':
                      'Mozilla Firefox',
                  'https://www.msftconnecttest.com/connecttest.txt':
                      'Microsoft Windows',
                  'http://www.msftconnecttest.com/connecttest.txt':
                      'Microsoft Windows (HTTP)',
                },
                icon: Symbols.speed_rounded,
                allowCustom: true,
                customHint: 'https://example.com/generate_204',
                customHelp: 'Use a URL that returns HTTP 200 or 204. This address is used by all connection types for latency checks.',
                customValidator: validateHttpUrlTemplate,
                preserveCustomCase: true,
                showOptionValue: true,
              ),
              const ChoicePref(
                'device.connectionInfoUrl',
                'Connection Info URL',
                {
                  'https://ipwho.is/{ip}': 'IPWho.is (HTTPS)',
                  'http://ip-api.com/json/{ip}?fields=query,countryCode,isp':
                      'IP-API',
                  'https://api.ip.sb/geoip/{ip}': 'IP.SB',
                  'https://api-ipv4.ip.sb/geoip/{ip}': 'IP.SB IPv4',
                  'https://api-ipv6.ip.sb/geoip/{ip}': 'IP.SB IPv6',
                  'https://ipapi.co/{ip}/json/': 'ipapi.co',
                  'https://api.internetdata.io/{ip}': 'InternetData',
                  'https://api.ip2location.io/?ip={ip}': 'IP2Location',
                },
                icon: Symbols.public_rounded,
                allowCustom: true,
                customHint: 'https://example.com/lookup/{ip}',
                customHelp: 'The service must return JSON containing an IP and/or a two-letter country code. Keep {ip} in the URL if the service accepts a specific IP lookup.',
                customValidator: validateHttpUrlTemplate,
                preserveCustomCase: true,
                showOptionValue: true,
              ),
            ],
          ),
          const ConnectionGroupHeader(),
          const CoreGroupHeader('Xray Core'),
          const SectionHeader('Worker VLESS'),
          SettingsCard(
            children: [
              const _DeploymentTile(),
              const MultiIntPref(
                'vless.ports',
                'Ports',
                XrayConfigBuilder.httpsPorts,
                icon: Symbols.numbers_rounded,
              ),
              const ChoicePref(
                'vless.tlsFingerprint',
                'TLS Fingerprint',
                fingerprints,
                icon: Symbols.fingerprint_rounded,
              ),
              if (state.worker != null) const _CustomDomainTile(),
              const SwitchPref(
                'vless.customCdn.enabled',
                'Custom CDN',
                icon: Symbols.cloud_rounded,
                subtitle: 'Enable for domain fronting',
              ),
              if (p.vless.customCdn.enabled) ...const [
                ListPref(
                  'vless.customCdn.addresses',
                  'Custom CDN addresses',
                  icon: Symbols.list_arrow_rounded,
                  hint: 'speedtest.net\n151.101.66.219\n2a04:4e42::731',
                  help: 'Used with the custom CDN host and SNI together.',
                  itemValidator: validateHost,
                ),
                TextPref(
                  'vless.customCdn.host',
                  'Custom CDN host',
                  icon: Symbols.host_rounded,
                  allowEmpty: true,
                  validator: validateHost,
                ),
                TextPref(
                  'vless.customCdn.sni',
                  'Custom CDN SNI',
                  icon: Symbols.host_rounded,
                  allowEmpty: true,
                  validator: validateHost,
                ),
              ],
              if (isWindowsDesktop) const _SpoofSniSettingsTile(),
              const SwitchPref(
                'vless.ech.enabled',
                'TLS ECH',
                icon: Symbols.encrypted_rounded,
                subtitle: 'Hide the real SNI',
              ),
              if (p.vless.ech.enabled)
                const TextPref(
                  'vless.ech.dns',
                  'ECH DNS server',
                  icon: Symbols.dns_rounded,
                  hint: '8.8.8.8 or https://8.8.8.8/dns-query',
                  help:
                      'DNS server the ECH config is fetched from, an IP or a DoH with an IP host. '
                      'DNS server should be reachable from your network and not blocked by your ISP.',
                  validator: validateEchDns,
                ),
              ListTile(
                leading: const Icon(Symbols.view_week_rounded),
                title: const Text('TCP Fragments'),
                subtitle: Text(_fragmentSummary(p.fragments)),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        _CompactSettingsTheme(child: const FragmentsPage()),
                  ),
                ),
              ),
              TextPref(
                'vless.upstreamProxy',
                'Upstream TCP Proxy',
                icon: Symbols.swap_vert_rounded,
                hint: 'host:port',
                help: 'Optional alternate Worker TCP endpoint. This optional endpoint does not change the Spoof SNI settings.',
                allowEmpty: true,
                validator: validateEndpoint,
              ),
              const ListPref(
                'vless.proxyIps',
                'Proxy IPs or domains',
                icon: Symbols.list_arrow_rounded,
                help:
                    'Used by the worker to connect to Cloudflare-hosted sites. Leave empty for its '
                    'built-in default. It is highly recommended to leave it empty, because Proxy IPs expire frequently '
                    'while the default IPs update regularly.',
                hint: 'proxyip.example.com\n94.1.2.3\n95.4.5.6:8443\n[2001:db8::1]\n[2001:db8::2]:8443',
                allowEmpty: true,
                itemValidator: validateHostPort,
              ),
              const SwitchPref(
                'vless.enableTcpFastOpen',
                'TCP Fast Open',
                icon: Symbols.bolt_rounded,
                subtitle: 'Enable with caution',
              ),
              const TextPref(
                'vless.fallbackUrl',
                'Fallback website',
                icon: Symbols.eyeglasses_rounded,
                hint: 'https://example.com',
                help: 'Non-VPN visitors to the worker see this website instead of a 404. ',
                allowEmpty: true,
                validator: validateHttpsUrl,
              ),
              const IntPref(
                'vless.speedTestInterval',
                'Speed test interval (s)',
                icon: Symbols.timer_rounded,
                help: 'Interval between ping attempts to automatically find the fastest server.',
                min: 10,
                max: 300,
                suffix: ' s',
              ),
              const ListPref(
                'vless.cleanIps',
                'Clean IPs or domains',
                icon: Symbols.list_arrow_rounded,
                hint: 'www.speedtest.net\n104.16.1.1\n2606:4700::6810:84e5',
                help:
                    'Set clean Cloudflare IPs or domains to boost connection speed. '
                    'Include at least one IPv4 address.',
                itemValidator: validateHost,
                listValidator: validateCleanIps,
              ),
              ListTile(
                leading: const Icon(Symbols.manage_search_rounded),
                title: const Text('Scan clean IPs'),
                subtitle: const Text('Find fast IPs for VLESS'),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const CloudflareScannerPage(
                        protocol: ScanProtocol.vless,
                      ),
                    ),
                  ),
                ),
              ),
              const _CloudflareAccountsTile(),
            ],
          ),

          const SectionHeader('MASQUE'),
          SettingsCard(
            children: [
              ChoicePref(
                'masque.sni',
                'SNI',
                MasqueSettings.sniOptions,
                icon: Symbols.host_rounded,
                iconColor: const Color(0xFF8B5CF6),
                allowCustom: true,
                customHint: 'example.com',
                customHelp:
                    'Choose a preset or enter your own TLS server-name domain.',
                customValidator: validateDomain,
              ),
              const ChoicePref('masque.transport', 'Transport', {
                'h2': 'H2 · TCP',
                'h3': 'H3 · QUIC',
              }, icon: Symbols.swap_horiz_rounded),
              if (p.masque.transport == 'h2')
                const ChoicePref(
                  'masque.tlsFingerprint',
                  'H2 Fingerprint',
                  fingerprints,
                  icon: Symbols.fingerprint_rounded,
                ),
              ListTile(
                leading: const Icon(Symbols.view_week_rounded),
                title: const Text('H2 TCP Fragments'),
                subtitle: Text(_fragmentSummary(p.masque.fragments)),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const FragmentsPage(section: 'masque.'),
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Symbols.graphic_eq_rounded),
                title: const Text('H3 UDP Obfuscation'),
                subtitle: Text(
                  '${p.masque.udpNoises.length} noise${p.masque.udpNoises.length == 1 ? '' : 's'}',
                ),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const NoisesPage(section: 'masque.'),
                    ),
                  ),
                ),
              ),
              const IntPref(
                'masque.speedTestInterval',
                'Speed test interval (s)',
                icon: Symbols.timer_rounded,
                help: 'Interval between ping attempts to automatically find the fastest server.',
                min: 10,
                max: 300,
                suffix: ' s',
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(
            children: [
              const ListPref(
                'masque.endpoints',
                'Endpoints',
                icon: Symbols.list_arrow_rounded,
                hint: '162.159.198.1:443\n[2606:4700:103::1]:443',
                help: 'Each endpoint in a new line. Include at least two IPv4 endpoints.',
                itemValidator: validateEndpoint,
                listValidator: validateIpv4Endpoints,
              ),
              ListTile(
                leading: const Icon(Symbols.manage_search_rounded),
                title: const Text('Scan endpoints'),
                subtitle: const Text('Find fast IPs for MASQUE'),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: CloudflareScannerPage(
                        protocol: p.masque.transport == 'h3'
                            ? ScanProtocol.masqueH3
                            : ScanProtocol.masqueH2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(children: [const _MasqueAccountTile()]),

          const SectionHeader('WARP'),
          SettingsCard(
            children: [
              const SwitchPref(
                'warp.enableReservedBytes',
                'Reserved bytes',
                icon: Symbols.memory_rounded,
                subtitle: 'May help on some ISPs',
              ),
              ListTile(
                leading: const Icon(Symbols.graphic_eq_rounded),
                title: const Text('UDP Obfuscation'),
                subtitle: Text(
                  '${p.udpNoises.length} noise${p.udpNoises.length == 1 ? '' : 's'}',
                ),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        _CompactSettingsTheme(child: const NoisesPage()),
                  ),
                ),
              ),
              const IntPref(
                'warp.keepAlive',
                'Keep alive interval (s)',
                icon: Symbols.timer_rounded,
                help: 'Keep WARP connection alive. Set 0 to disable.',
                min: 0,
                max: 25,
                suffix: ' s',
              ),
              const IntPref(
                'warp.speedTestInterval',
                'Speed test interval (s)',
                icon: Symbols.timer_rounded,
                help: 'Interval between ping attempts to automatically find the fastest server.',
                min: 10,
                max: 300,
                suffix: ' s',
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(
            children: [
              const ListPref(
                'warp.endpoints',
                'Endpoints',
                icon: Symbols.list_arrow_rounded,
                hint: 'engage.cloudflareclient.com:2408\n162.159.192.1:2408\n[2606:4700:d0::a29f:c001]:2408',
                help: 'Cloudflare Warp endpoints. Include at least two IPv4 endpoints.',
                itemValidator: validateEndpoint,
                listValidator: validateIpv4Endpoints,
              ),
              ListTile(
                leading: const Icon(Symbols.manage_search_rounded),
                title: const Text('Scan endpoints'),
                subtitle: const Text('Find fast IPs for WARP'),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const CloudflareScannerPage(
                        protocol: ScanProtocol.warp,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(children: [const _WarpAccountTile()]),

          const CoreGroupHeader('Aether Core'),
          const SectionHeader('MASQUE'),
          SettingsCard(
            children: [
              ChoicePref(
                'device.aether.masqueSni',
                'MASQUE SNI',
                MasqueSettings.sniOptions,
                icon: Symbols.host_rounded,
                iconColor: const Color(0xFF06B6D4),
                allowCustom: true,
                customHint: 'example.com',
                customHelp:
                    'Choose a preset or enter your own TLS server-name domain.',
                customValidator: validateDomain,
              ),
              const ChoicePref('device.aether.masqueTransport', 'Transport', {
                'h2': 'H2 · TCP',
                'h3': 'H3 · QUIC',
              }, icon: Symbols.swap_horiz_rounded),
              Tooltip(
                message: 'oob and ttl presets affect TCP only; H3 uses QUIC over UDP.',
                child: const ChoicePref(
                  'device.aether.exitDialMode',
                  'Exit-node dialMode',
                  {
                    'default': 'default',
                    'oob.0': 'oob.0',
                    'oob.0,0': 'oob.0,0',
                    'ttl.10': 'ttl.10',
                  },
                  icon: Symbols.tune_rounded,
                ),
              ),
              if (d.aetherMasqueTransport == 'h3')
                const ChoicePref('device.aether.opener', 'Opener', {
                  'auto': 'Auto',
                  'stun': 'STUN',
                  'quic-v2': 'QUIC v2',
                  'off': 'Off',
                }, icon: Symbols.network_check_rounded),
              const ChoicePref(
                'device.aether.tlsFingerprint',
                'TLS Fingerprint',
                {
                  'chrome': 'Chrome',
                  'chrome-120': 'Chrome 120',
                  'firefox': 'Firefox',
                  'semi-python': 'Semi-Python',
                  'go': 'Go',
                },
                icon: Symbols.fingerprint_rounded,
              ),
              if (d.aetherMasqueFragment) ...const [
                TextPref(
                  'device.aether.masqueFragmentSize',
                  'Fragment size (bytes)',
                  icon: Symbols.straighten_rounded,
                  hint: '8-16',
                ),
                TextPref(
                  'device.aether.masqueFragmentDelay',
                  'Fragment delay (ms)',
                  icon: Symbols.timer_rounded,
                  hint: '2-10',
                ),
              ],
              const ChoicePref(
                'device.aether.masqueNoize',
                'Obfuscation profile',
                {'auto': 'Auto', 'off': 'Off', 'firewall': 'Firewall', 'gfw': 'GFW'},
                icon: Symbols.shield_rounded,
              ),
              const _AetherEchTile(),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(
            children: [
              const ListPref(
                'device.aether.masqueEndpoints',
                'Endpoints',
                icon: Symbols.list_arrow_rounded,
                hint: '162.159.199.1:8443',
                help: 'Up to ten MASQUE endpoints verified by Aether. The fastest is used first.',
                itemValidator: validateEndpoint,
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.manage_search_rounded),
                title: const Text('Scanner settings'),
                subtitle: const Text(
                  'Choose scan mode and scan MASQUE endpoints',
                ),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const AetherScannerPage(protocol: 'masque'),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(children: [const _AetherMasqueAccountTile()]),

          const SectionHeader('WARP'),
          SettingsCard(
            children: [
              const ChoicePref('device.aether.wgNoize', 'Obfuscation profile', {
                'auto': 'Auto',
                'off': 'Off',
                'light': 'Light',
                'balanced': 'Balanced',
                'aggressive': 'Aggressive',
              }, icon: Symbols.shield_rounded),
              const IntPref(
                'device.aether.wgKeepalive',
                'Keep alive interval (s)',
                icon: Symbols.timer_rounded,
                min: 1,
                max: 120,
                suffix: ' s',
              ),
              const ListTile(
                leading: Icon(Symbols.numbers_rounded),
                title: Text('Reserved bytes'),
                subtitle: Text(
                  'Not exposed by Aether’s WireGuard implementation',
                ),
              ),
              SwitchPref(
                'device.aether.wgNoProfileRetry',
                'Disable profile retry',
                icon: Symbols.repeat_rounded,
                subtitle: defaultTargetPlatform == TargetPlatform.android
                    ? 'No retry of other profiles'
                    : 'Do not retry other obfuscation profiles during scan',
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(
            children: [
              const ListPref(
                'device.aether.wgEndpoints',
                'Endpoints',
                icon: Symbols.list_arrow_rounded,
                hint: '162.159.192.1:2408\\n162.159.193.1:2408',
                help: 'Up to ten WireGuard endpoints verified by Aether. The fastest is used first.',
                itemValidator: validateEndpoint,
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.manage_search_rounded),
                title: const Text('Scanner settings'),
                subtitle: const Text(
                  'Choose scan mode and scan WireGuard endpoints',
                ),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const AetherScannerPage(protocol: 'wg'),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SettingsCard(children: [const _AetherWgAccountTile()]),

          SectionHeader(
            'GOOL',
            leading: Image.asset(
              'images/icon/GOOL-Icon.png',
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            ),
          ),
          SettingsCard(
            children: [
              ChoicePref(
                'device.aether.goolNat64',
                'NAT64 exit region',
                const {
                  'auto': 'Auto',
                  'off': 'Off · Direct',
                  'NL': 'Netherlands',
                  'GB': 'United Kingdom',
                  'FI': 'Finland',
                  'US': 'United States',
                },
                icon: Symbols.public_rounded,
                iconColor: const Color(0xFF14B8A6),
                allowCustom: true,
                customHint: '2a00:1098:2b::/96',
                customHelp: 'Enter a public IPv6 NAT64 /96 prefix. Aether uses it for the inner WireGuard hop through the outer MASQUE tunnel.',
                customValidator: validateNat64Prefix,
              ),
              const TextPref(
                'device.aether.goolInner',
                'Inner WireGuard peer (optional)',
                icon: Symbols.hub_rounded,
                iconColor: Color(0xFF38BDF8),
                hint: 'host:port',
                help: 'Leave empty to use the WireGuard endpoint assigned to the GOOL identity. This is the inner hop; the outer gateway is selected from the MASQUE endpoints above.',
                allowEmpty: true,
                validator: validateEndpoint,
              ),
              const ListTile(
                leading: Icon(
                  Symbols.travel_explore_rounded,
                  color: Color(0xFFF59E0B),
                ),
                title: Text('GOOL gateway'),
                subtitle: Text(
                  'This section is controlled automatically by Aether Core.',
                ),
              ),
            ],
          ),
          const CoreGroupEnd(),

          // V2Ray is Windows-only; hidden entirely on Android.
          if (defaultTargetPlatform != TargetPlatform.android) ...[
            const SectionHeader('V2ray'),
            SettingsCard(
              children: [
                ListTile(
                  leading: Image.asset(
                    'images/icon/V2ray-Icon.png',
                    width: 24,
                    height: 24,
                    fit: BoxFit.contain,
                  ),
                  title: const Text('Configs Management'),
                  subtitle: Text(switch (p.v2raySubscriptions.length) {
                    0 => 'No subscriptions added',
                    1 =>
                      '1 subscription · ${p.v2raySubscriptions.first.configs.length} configs',
                    final n => '$n subscriptions',
                  }),
                  trailing: const Icon(Symbols.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _CompactSettingsTheme(
                        child: const V2raySubscriptionsPage(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SettingsCard(
              children: [
                Builder(
                  builder: (tileContext) => ListTile(
                    leading: const Icon(
                      Symbols.settings_rounded,
                      color: Color(0xFF3B82F6),
                    ),
                    title: const Text('V2ray Settings'),
                    subtitle: const Text(
                      'DNS, local proxy port, and TCP fragmentation options',
                    ),
                    trailing: const Icon(Symbols.chevron_right_rounded),
                    onTap: () =>
                        _V2raySettingsNavigation.maybeOf(tileContext)?.call(),
                  ),
                ),
              ],
            ),
          ],

          // Firefox settings are exclusive to the Firefox (F) product.
          if (!kIsWeb && isFirefoxProduct) ...const [
            SectionHeader('Firefox VPN'),
            FirefoxVpnSettingsPage(),
          ],

          const SectionHeader('SSH'),
          SshSettingsPage(
            embedded: true,
            onSaveStateChanged: _onSshSaveStateChanged,
          ),

          const SectionHeader('Tor'),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.download_rounded),
                title: const Text('Get bridges'),
                subtitle: const Text('Fresh bridges from Tor'),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        _CompactSettingsTheme(child: const TorBridgesPage()),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Symbols.list_alt_rounded),
                title: const Text('Custom bridges'),
                subtitle: Text(
                  p.tor.bridges.isEmpty
                      ? 'No bridges added'
                      : '${p.tor.bridges.length} saved bridge(s)',
                ),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const TorCustomBridgesPref(),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SectionHeader('Serverless'),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.dns_rounded),
                title: const Text('DNS servers'),
                subtitle: Text('DNS mode'),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        _CompactSettingsTheme(child: const DnsPage()),
                  ),
                ),
              ),
              const SwitchPref(
                'serverless.dnsSettings.fakeSniServers',
                'Fake SNI servers',
                icon: Symbols.encrypted_rounded,
                subtitle: 'DNS mode',
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.view_week_rounded),
                title: const Text('TCP Fragments'),
                subtitle: Text('Packet mode'),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const FragmentsPage(section: 'serverless.'),
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Symbols.graphic_eq_rounded),
                title: const Text('UDP Obfuscation'),
                subtitle: Text('Packet mode'),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const NoisesPage(section: 'serverless.'),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsCard(
            children: [
              if (isDesktopCore)
                const _WindowsMitmCaTile()
              else
                const _MitmCaTile(),
            ],
          ),

          const ConnectionGroupEnd(),
          const SectionHeader('Browser Security'),
          if (isWindowsDesktop)
            const SettingsCard(children: [_WebRtcProtectionPref()]),
          const SizedBox(height: 16),
          const SettingsCard(children: [_BrowserPrivacyTile()]),
          const SizedBox(height: 16),
          const SettingsCard(children: [_BrowserSecurityTestTile()]),

          const SectionHeader('Routing'),
          SettingsCard(
            children: [
              ChoicePref(
                'routing.domainStrategy',
                'Strategy',
                routingStrategy,
                icon: Symbols.discover_tune_rounded,
              ),
              _RulesTile(
                title: 'Bypass rules',
                icon: Symbols.alt_route_rounded,
                group: 'bypass',
                labels: RoutingPage.bypassLabels,
                domainHint: 'example.ir',
                ipHint:
                    '10.0.0.1/24\n192.178.24.110\n2a00:1450:400e:808::200e/128',
              ),
              _RulesTile(
                title: 'Sanction rules',
                icon: Symbols.alt_route_rounded,
                group: 'sanctionBypass',
                labels: RoutingPage.sanctionBypassLabels,
                domainHint: 'gemini.google.com',
                help: RoutingPage.sanctionHelp,
              ),
              _RulesTile(
                title: 'Block rules',
                icon: Symbols.do_not_disturb_on_rounded,
                group: 'block',
                labels: RoutingPage.blockLabels,
                domainHint: 'ads.example.com',
                ipHint: '10.10.34.34/24\n2001:4188:2:600:10:10:34:34/112',
              ),
              const _GeoAssetsTile(),
            ],
          ),

          const SectionHeader('Statistics'),
          const StatisticsPanel(settingsContext: true),
          const SizedBox(height: 16),

          const SectionHeader('Import / Export'),
          const SettingsCard(children: [_ImportSettingsTile()]),
          const SizedBox(height: 8),
          const SettingsCard(children: [_ExportSettingsTile(download: true)]),
          const SizedBox(height: 8),
          const SettingsCard(children: [_ExportSettingsTile(download: false)]),

          const SectionHeader('Appearance'),

          const SectionHeader('About'),
          SettingsCard(children: [const _VersionTile(), const _UpdateTile()]),
          const SizedBox(height: 12),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(
                  Icons.new_releases_rounded,
                  color: Color(0xFF8B5CF6),
                ),
                title: const Text('NotDev VPN Source Code'),
                subtitle: const Text('github.com/NotDev83/NotDev-VPN'),
                trailing: const Icon(
                  Symbols.open_in_new_rounded,
                  size: 20,
                  color: Color(0xFF8B5CF6),
                ),
                onTap: () => VpnChannel.openUrl(
                  'https://github.com/NotDev83/NotDev-VPN',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SettingsCard(
            children: [
              ListTile(
                leading: const Icon(
                  Symbols.copyright_rounded,
                  color: Color(0xFF8B5CF6),
                ),
                title: const Text('Open Source License'),
                subtitle: const Text('GNU GPL v3.0'),
                trailing: const Icon(
                  Symbols.chevron_right_rounded,
                  color: Color(0xFF8B5CF6),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        _CompactSettingsTheme(child: const LicensePageView()),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(
                  Symbols.favorite_rounded,
                  color: Color(0xFF16A36A),
                ),
                title: const Text('Donation (NotDev)'),
                subtitle: const Text('Support NotDev'),
                trailing: const Icon(
                  Symbols.chevron_right_rounded,
                  color: Color(0xFF16A36A),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const DonationPage(
                        title: 'Donation (NotDev)',
                        trc20Address: 'TNMUWffS9VPhBsNTaTcHNHV6eErbRjVL51',
                        bep20Address:
                            '0x1Ef196A6949A53e6Cc73e2A3c406fF3e312084A0',
                        tonAddress:
                            'UQAu1EXaAjVFFi60K4O8lIudr01xAruRPydqx0DsuxvXu2Oe',
                      ),
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(
                  Symbols.favorite_rounded,
                  color: Color(0xFFE0528A),
                ),
                title: const Text('Original BPB Project Donation'),
                subtitle: const Text('Keep this project alive'),
                trailing: const Icon(
                  Symbols.chevron_right_rounded,
                  color: Color(0xFFE0528A),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _CompactSettingsTheme(
                      child: const DonationPage(
                        title: 'Original BPB Project Donation',
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class AetherScannerPage extends StatefulWidget {
  final String protocol;
  const AetherScannerPage({required this.protocol, super.key});

  @override
  State<AetherScannerPage> createState() => _AetherScannerPageState();
}

class _AetherScannerPageState extends State<AetherScannerPage> {
  bool _loading = false;
  bool _stopping = false;
  bool _paused = false;
  bool _hasScanned = false;
  int _outputCount = 3;
  String? _error;
  List<AetherScanResult> _results = const [];
  final Set<String> _selectedEndpoints = {};

  Future<void> _scan() async {
    if (!mounted || _loading) return;
    setState(() {
      _loading = true;
      _hasScanned = true;
      _error = null;
      _results = const [];
      _selectedEndpoints.clear();
      _paused = false;
    });
    try {
      final results = await AppScope.of(context).scanAetherEndpoints(
        widget.protocol,
        outputCount: _outputCount,
        onResult: (result) {
          if (!mounted) return;
          setState(() {
            _results = mergeAetherScanResults(
              _results,
              result,
              limit: _outputCount,
            );
            _selectedEndpoints
              ..removeWhere(
                (endpoint) =>
                    !_results.any((item) => item.endpoint == endpoint),
              )
              ..add(result.endpoint);
          });
        },
      );
      if (!mounted) return;
      setState(() {
        final merged = [...results]..sort(compareAetherScanResults);
        _results = merged;
        _selectedEndpoints
          ..clear()
          ..addAll(merged.map((result) => result.endpoint));
        _loading = false;
        _stopping = false;
        _paused = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
        _stopping = false;
        _paused = false;
      });
    }
  }

  Future<void> _togglePause() async {
    final wasPaused = _paused;
    try {
      if (wasPaused) {
        await VpnChannel.resumeAetherEndpointScan();
      } else {
        await VpnChannel.pauseAetherEndpointScan();
      }
      if (mounted) setState(() => _paused = !wasPaused);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  void _importSelected(AppState state) {
    final selectedResults = _results
        .where((result) => _selectedEndpoints.contains(result.endpoint))
        .toList();
    final selected = selectedResults.map((result) => result.endpoint).toList();
    if (selected.isEmpty) {
      setState(() => _error = 'Select at least one endpoint to import.');
      return;
    }
    final best = selectedResults.first;
    final added = state.installAetherScannedEndpoints(
      widget.protocol,
      selected,
      innerEndpoint: best.innerEndpoint,
      masqueSni: best.masqueSni,
    );
    AppToast.showSnackBar(
      context,
      SnackBar(
        content: Text(
          added == 0
              ? 'These endpoints are already installed'
              : 'Imported $added endpoint(s)',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final protocolName = switch (widget.protocol) {
      'masque' => 'MASQUE',
      'gool' => 'GOOL',
      _ => 'WireGuard',
    };
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('Aether $protocolName Scanner')),
      body: ListView(
        padding: EdgeInsets.all(isNarrowSettings(context) ? 12 : 20),
        children: [
          Text(
            'Choose how Aether scans the network. These are Aether-native options, not bpb-scanner settings.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          SettingsCard(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isNarrowSettings(context) ? 0 : 12,
                  vertical: 8,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stacked = constraints.maxWidth < 560;
                    final fields = <Widget>[
                    Expanded(
                      child: const ChoicePref(
                        'device.aether.scanMode',
                        'Scan mode',
                        {
                          'turbo': 'Turbo',
                          'balanced': 'Balanced',
                          'thorough': 'Thorough',
                          'stealth': 'Stealth',
                          'ironclad': 'Ironclad',
                        },
                        icon: Symbols.speed_rounded,
                      ),
                    ),
                    Expanded(
                      child: const ChoicePref(
                        'device.aether.ipVersion',
                        'IP version',
                        {'v4': 'IPv4', 'v6': 'IPv6', 'both': 'IPv4 + IPv6'},
                        icon: Symbols.language_rounded,
                      ),
                    ),
                    Expanded(
                      child: CompactDialogDropdown<int>(
                        value: _outputCount,
                        values: [
                          for (var count = 1; count <= 3; count++) count,
                        ],
                        labelBuilder: (count) => '$count',
                        decoration: const InputDecoration(
                          labelText: 'Output count',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        enabled: !_loading,
                        onChanged: (value) =>
                            setState(() => _outputCount = value),
                      ),
                    ),
                    ];
                    if (!stacked) return Row(spacing: 8, children: fields);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < fields.length; i++) ...[
                          if (i > 0) const SizedBox(height: 12),
                          // Expanded is invalid in a Column here; unwrap it.
                          (fields[i] as Expanded).child,
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _loading ? null : _scan,
                icon: Icon(
                  _hasScanned
                      ? Symbols.refresh_rounded
                      : Symbols.manage_search_rounded,
                ),
                label: Text(_hasScanned ? 'Scan again' : 'Scan'),
              ),
              if (_loading)
                OutlinedButton.icon(
                  onPressed: _stopping ? null : _togglePause,
                  icon: Icon(
                    _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  ),
                  label: Text(_paused ? 'Resume' : 'Pause'),
                ),
              if (_loading)
                OutlinedButton.icon(
                  onPressed: _stopping
                      ? null
                      : () async {
                          setState(() => _stopping = true);
                          try {
                            await AppScope.of(context)
                                .cancelAetherEndpointScan();
                          } catch (error) {
                            if (mounted) {
                              setState(() {
                                _stopping = false;
                                _error = '$error';
                              });
                            }
                          }
                        },
                  icon: const Icon(Icons.stop_rounded),
                  label: Text(_stopping ? 'Stopping…' : 'Stop'),
                ),
            ],
          ),
          if (_loading) ...[
            const SizedBox(height: 18),
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Center(
              child: Text(
                _stopping
                    ? 'Stopping Aether scan…'
                    : 'Aether is scanning and verifying endpoints…',
              ),
            ),
          ] else if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ] else if (_hasScanned) ...[
            const SizedBox(height: 18),
            Text(
              '${_results.length} healthy endpoint(s) found',
              style: theme.textTheme.titleMedium,
            ),
          ],
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${_selectedEndpoints.length} selected',
              style: theme.textTheme.bodySmall,
            ),
            for (final (index, result) in _results.indexed)
              CheckboxListTile(
                value: _selectedEndpoints.contains(result.endpoint),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    _selectedEndpoints.add(result.endpoint);
                  } else {
                    _selectedEndpoints.remove(result.endpoint);
                  }
                }),
                secondary: IconButton(
                  tooltip: 'Copy endpoint',
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: result.endpoint)),
                ),
                title: Text(
                  result.endpoint,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
                subtitle: Text(
                  result.pingMs > 0
                      ? 'Ping: ${result.pingMs.toStringAsFixed(2)} ms'
                            '${index == 0 ? ' · Fastest' : ''}'
                      : 'Verified by Aether',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            Center(
              child: FilledButton.icon(
                onPressed: () => _importSelected(state),
                icon: const Icon(Icons.file_download_done_rounded),
                label: const Text('Import selected endpoints'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CompactSettingsTheme extends StatelessWidget {
  final Widget child;
  const _CompactSettingsTheme({required this.child});
  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    // Android: settings text +10% (Routing sizes as the baseline).
    final f = defaultTargetPlatform == TargetPlatform.android ? 1.1 : 1.0;
    return Theme(
      data: base.copyWith(
        textTheme: base.textTheme.copyWith(
          titleLarge: base.textTheme.titleLarge?.copyWith(fontSize: 18 * f),
          titleMedium: base.textTheme.titleMedium?.copyWith(fontSize: 14 * f),
          titleSmall: base.textTheme.titleSmall?.copyWith(fontSize: 13 * f),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 13 * f),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 12.5 * f),
          bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 11.5 * f),
          labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 12.5 * f),
          labelMedium: base.textTheme.labelMedium?.copyWith(fontSize: 11.5 * f),
        ),
        iconTheme: base.iconTheme.copyWith(
          size: 18,
          color: base.colorScheme.primary,
        ),
        listTileTheme: base.listTileTheme.copyWith(
          visualDensity: VisualDensity.compact,
          minTileHeight: 44,
          minVerticalPadding: 4,
          iconColor: base.colorScheme.primary,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF173B70),
            foregroundColor: Colors.white,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF173B70),
            foregroundColor: Colors.white,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0xFF173B70),
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0xFF173B70)),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            backgroundColor: const Color(0xFF173B70),
            foregroundColor: Colors.white,
          ),
        ),
      ),
      child: child,
    );
  }
}

/// Public compact theme for full-screen pages opened outside Settings.
class CompactSettingsTheme extends StatelessWidget {
  final Widget child;
  const CompactSettingsTheme({super.key, required this.child});

  @override
  Widget build(BuildContext context) => _CompactSettingsTheme(child: child);
}

/// Desktop settings navigation with a dedicated Connection landing page.
class _V2raySettingsNavigation extends InheritedWidget {
  final VoidCallback onOpen;
  const _V2raySettingsNavigation({required this.onOpen, required super.child});

  static VoidCallback? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_V2raySettingsNavigation>()
      ?.onOpen;

  @override
  bool updateShouldNotify(_V2raySettingsNavigation oldWidget) =>
      oldWidget.onOpen != onOpen;
}

class _VersionNavigation extends InheritedWidget {
  final VoidCallback onOpen;
  const _VersionNavigation({required this.onOpen, required super.child});

  static VoidCallback? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_VersionNavigation>()?.onOpen;

  @override
  bool updateShouldNotify(_VersionNavigation oldWidget) =>
      oldWidget.onOpen != onOpen;
}

class _SpoofSniNavigation extends InheritedWidget {
  final VoidCallback onOpen;
  const _SpoofSniNavigation({required this.onOpen, required super.child});

  static VoidCallback? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_SpoofSniNavigation>()
      ?.onOpen;

  @override
  bool updateShouldNotify(_SpoofSniNavigation oldWidget) =>
      oldWidget.onOpen != onOpen;
}

class _SpoofSniSettingsTile extends StatelessWidget {
  const _SpoofSniSettingsTile();

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Symbols.theater_comedy_rounded),
    title: const Text('Spoof SNI'),
    subtitle: const Text('Configure spoof method, fake SNI and connect endpoint.'),
    trailing: const Icon(Symbols.chevron_right_rounded),
    onTap: () => _SpoofSniNavigation.maybeOf(context)?.call(),
  );
}

class _SettingsSections extends StatefulWidget {
  final List<Widget> children;
  final ValueChanged<bool>? onSectionChanged;
  const _SettingsSections({super.key, required this.children, this.onSectionChanged});

  @override
  State<_SettingsSections> createState() => _SettingsSectionsState();
}

class ConnectionGroupHeader extends StatelessWidget {
  const ConnectionGroupHeader({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class ConnectionGroupEnd extends StatelessWidget {
  const ConnectionGroupEnd({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class CoreGroupHeader extends StatelessWidget {
  final String title;
  const CoreGroupHeader(this.title, {super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class CoreGroupEnd extends StatelessWidget {
  const CoreGroupEnd({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _SettingsSectionEntry {
  final String id;
  final String title;
  final List<Widget> children;
  const _SettingsSectionEntry(this.id, this.title, this.children);
}

class _ConnectionNode {
  final String title;
  final List<_SettingsSectionEntry> sections;
  final _SettingsSectionEntry? directSection;
  const _ConnectionNode.group(this.title, this.sections) : directSection = null;
  _ConnectionNode.direct(this.directSection)
    : title = directSection!.title,
      sections = const [];
}

class _SettingsNavIcon extends StatefulWidget {
  final Widget child;

  const _SettingsNavIcon({
    super.key,
    required this.child,
  });

  @override
  State<_SettingsNavIcon> createState() => _SettingsNavIconState();
}

class _SettingsNavIconState extends State<_SettingsNavIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 1.2,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 45,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1.2,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 55,
    ),
  ]).animate(_controller);

  late final Animation<double> _rotation = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0,
        end: 0.09,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 45,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0.09,
        end: 0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 55,
    ),
  ]).animate(_controller);

  void _play() => _controller.forward(from: 0);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) => Transform.rotate(
      angle: _rotation.value,
      child: Transform.scale(scale: _scale.value, child: child),
    ),
  );
}

class _SettingsNavigation {
  final List<_SettingsSectionEntry> rootSections;
  final List<_ConnectionNode> connectionItems;
  const _SettingsNavigation(this.rootSections, this.connectionItems);
}

class _SettingsSectionsState extends State<_SettingsSections> {
  String _selectedId = 'root::Global';

  /// Narrow (phone) layout: full-screen section list first, tap opens the
  /// section; back (top button or phone back) returns to the list.
  bool _showList = true;
  bool _v2raySettingsOpen = false;
  bool _versionsOpen = false;
  bool _spoofSniOpen = false;
  String? _connectionGroup;
  String? _connectionSection;
  String? _appearanceSubsection;
  RoutingPageConfig? _routingPage;
  String? _firefoxSubpageTitle;
  IconData? _firefoxSubpageIcon;
  VoidCallback? _firefoxSubpageBack;
  final Map<String, GlobalKey<_SettingsNavIconState>> _navIconKeys = {};

  _SettingsNavigation _navigation() {
    final rootSections = <_SettingsSectionEntry>[];
    final connectionItems = <_ConnectionNode>[];
    var inConnection = false;
    String? coreTitle;
    String? sectionTitle;
    var sectionChildren = <Widget>[];
    var coreSections = <_SettingsSectionEntry>[];

    void finishSection() {
      if (sectionTitle == null) return;
      final entry = _SettingsSectionEntry(
        inConnection
            ? (coreTitle == null
                  ? 'connection::direct::${sectionTitle!}'
                  : 'connection::section::${coreTitle!}::${sectionTitle!}')
            : 'root::${sectionTitle!}',
        sectionTitle!,
        sectionChildren,
      );
      if (!inConnection) {
        rootSections.add(entry);
      } else if (coreTitle == null) {
        connectionItems.add(_ConnectionNode.direct(entry));
      } else {
        coreSections.add(entry);
      }
      sectionTitle = null;
      sectionChildren = <Widget>[];
    }

    void finishCoreGroup() {
      if (coreTitle == null) return;
      connectionItems.add(
        _ConnectionNode.group(coreTitle!, List.of(coreSections)),
      );
      coreSections.clear();
      coreTitle = null;
    }

    for (final child in widget.children) {
      if (child is ConnectionGroupHeader) {
        finishSection();
        finishCoreGroup();
        inConnection = true;
      } else if (child is ConnectionGroupEnd) {
        finishSection();
        finishCoreGroup();
        inConnection = false;
      } else if (child is CoreGroupHeader) {
        finishSection();
        finishCoreGroup();
        coreTitle = child.title;
      } else if (child is CoreGroupEnd) {
        finishSection();
        finishCoreGroup();
      } else if (child is SectionHeader) {
        finishSection();
        sectionTitle = child.title;
      } else if (sectionTitle != null) {
        sectionChildren.add(child);
      }
    }
    finishSection();
    finishCoreGroup();
    return _SettingsNavigation(rootSections, connectionItems);
  }

  void _openV2raySettings() => setState(() {
    _v2raySettingsOpen = true;
    _versionsOpen = false;
  });

  void _openVersions() => setState(() => _versionsOpen = true);

  void _openSpoofSni() => setState(() => _spoofSniOpen = true);

  void _openConnection() {
    setState(() {
      _v2raySettingsOpen = false;
      _versionsOpen = false;
      _spoofSniOpen = false;
      _firefoxSubpageTitle = null;
      _firefoxSubpageIcon = null;
      _firefoxSubpageBack = null;
      _routingPage = null;
      _appearanceSubsection = null;
      _selectedId = 'connection::home';
      _connectionGroup = null;
      _connectionSection = null;
      widget.onSectionChanged?.call(false);
    });
  }

  void _openGroup(String title) {
    setState(() {
      _v2raySettingsOpen = false;
      _versionsOpen = false;
      _spoofSniOpen = false;
      _firefoxSubpageTitle = null;
      _firefoxSubpageIcon = null;
      _firefoxSubpageBack = null;
      _routingPage = null;
      _appearanceSubsection = null;
      _selectedId = 'connection::group::$title';
      _connectionGroup = title;
      _connectionSection = null;
      widget.onSectionChanged?.call(false);
    });
  }

  void _openConnectionSection(_SettingsSectionEntry section, {String? group}) {
    setState(() {
      _v2raySettingsOpen = false;
      _versionsOpen = false;
      _spoofSniOpen = false;
      _firefoxSubpageTitle = null;
      _firefoxSubpageIcon = null;
      _firefoxSubpageBack = null;
      _routingPage = null;
      _appearanceSubsection = null;
      _selectedId = section.id;
      _connectionGroup = group;
      _connectionSection = section.title;
      widget.onSectionChanged?.call(section.title == 'SSH');
    });
  }

  void _setFirefoxSubpage(String? title, IconData? icon, VoidCallback? back) {
    setState(() {
      _firefoxSubpageTitle = title;
      _firefoxSubpageIcon = icon;
      _firefoxSubpageBack = back;
    });
  }

  void _openRoutingPage(RoutingPageConfig config) {
    setState(() {
      // Keep the Routing root selected while its rule editor occupies the content pane.
      _selectedId = 'root::Routing';
      _routingPage = config;
      _connectionGroup = null;
      _connectionSection = null;
      _appearanceSubsection = null;
    });
  }

  void _back() {
    final nestedFirefoxBack = _firefoxSubpageBack;
    if (nestedFirefoxBack != null) {
      nestedFirefoxBack();
      return;
    }
    setState(() {
      if (_spoofSniOpen) {
        _spoofSniOpen = false;
      } else if (_versionsOpen) {
        _versionsOpen = false;
      } else if (_v2raySettingsOpen) {
        _v2raySettingsOpen = false;
      } else if (_routingPage != null) {
        _routingPage = null;
      } else if (_appearanceSubsection != null) {
        _appearanceSubsection = null;
        _selectedId = 'root::Appearance';
      } else if (_connectionSection != null && _connectionGroup != null) {
        _selectedId = 'connection::group::$_connectionGroup';
        _connectionSection = null;
        widget.onSectionChanged?.call(false);
      } else if (_connectionGroup != null || _connectionSection != null) {
        _selectedId = 'connection::home';
        _connectionGroup = null;
        _connectionSection = null;
        widget.onSectionChanged?.call(false);
      }
    });
  }

  /// Top AppBar back: jump straight to the main Settings list (narrow).
  bool goToRoot() {
    if (MediaQuery.sizeOf(context).width >= 600 || _showList) return false;
    setState(() {
      _showList = true;
      _spoofSniOpen = false;
      _versionsOpen = false;
      _v2raySettingsOpen = false;
      _routingPage = null;
      _appearanceSubsection = null;
      _connectionGroup = null;
      _connectionSection = null;
      _firefoxSubpageTitle = null;
      _firefoxSubpageIcon = null;
      _firefoxSubpageBack = null;
    });
    widget.onSectionChanged?.call(false);
    return true;
  }

  Color _iconColor(String title) => _sectionColor(title);

  Widget _navTile(
    BuildContext context,
    String title,
    String id,
    bool active,
    ThemeData theme,
    VoidCallback onTap,
  ) {
    final iconKey = _navIconKeys.putIfAbsent(
    id,
    () => GlobalKey<_SettingsNavIconState>(),
  );
    final device = AppScope.of(context).device;
    // Android phone list: noticeably larger rows, icons and text.
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final dividerColor = cardGlowColor(
      device.sidePanelGlowColor,
      theme.colorScheme.primary,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: MouseRegion(
            child: Material(
              color: active
                  ? theme.colorScheme.secondaryContainer
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                mouseCursor: WidgetStateMouseCursor.clickable,
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  iconKey.currentState?._play();
                  if (MediaQuery.sizeOf(context).width < 600) {
                    setState(() => _showList = false);
                  }
                  onTap();
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: narrow ? 18 : 11,
                    vertical: narrow ? 20 : 11,
                  ),
                  child: Row(
                    children: [
                      _SettingsNavIcon(
                        key: iconKey,
                        child: _sectionIconWidget(title, narrow ? 28 : 18),
                      ),
                      SizedBox(width: narrow ? 16 : 9),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontSize: narrow
                                ? (defaultTargetPlatform ==
                                          TargetPlatform.android
                                      ? 16
                                      : 20)
                                : null,
                            color: active
                                ? theme.colorScheme.onSecondaryContainer
                                : theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.normal,
                          ),
                        ),
                      ),
                      if (narrow)
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 28,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7),
          child: Divider(
            height: 7,
            thickness: 0.65,
            color: dividerColor.withValues(alpha: 0.24),
          ),
        ),
      ],
    );
  }

  String _description(String title) =>
      defaultTargetPlatform == TargetPlatform.android
      ? switch (title) {
    'Xray Core' => 'VLESS, MASQUE and WARP settings',
    'Aether Core' => 'Alternative core and tunnels',
    'SSH' => 'SSH servers and exit-node tunnel',
    'Tor' => 'Tor routing and custom bridges',
    'Serverless' => 'DNS-based connection options',
    'Browser Security' => 'Leak protection and privacy',
    'Worker VLESS' => 'Servers, TLS, routing, transport',
    'MASQUE' => 'Endpoints and transport options',
    'WARP' => 'WireGuard endpoints and behavior',
    _ => 'Open $title configuration',
  }
      : switch (title) {
          'Xray Core' => 'VLESS, MASQUE and WARP connection settings',
          'Aether Core' => 'Alternative core and tunnel configurations',
          'SSH' => 'Configure SSH servers and exit-node tunneling',
          'Tor' => 'Tor routing and custom bridge settings',
          'Serverless' => 'DNS-based and serverless connection options',
          'Browser Security' =>
            'Browser leak protection and location privacy',
          'Worker VLESS' =>
            'Configure servers, TLS, routing and VLESS transport',
          'MASQUE' => 'Configure MASQUE endpoints and transport options',
          'WARP' => 'Configure WireGuard endpoints and WARP behavior',
          _ => 'Open $title configuration',
        };

  Widget _choiceCard(
    BuildContext context,
    String title,
    String subtitle,
    VoidCallback onTap,
    ThemeData theme,
  ) {
    final color = _iconColor(title);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Padding(
      padding: EdgeInsets.only(left: 12, right: 12, bottom: narrow ? 14 : 10),
      child: CardBorderStyleOverlay(
        style: AppScope.of(context).device.settingsCardBorderStyle,
        glowColor: cardGlowColor(
          AppScope.of(context).device.settingsCardGlowColor,
          theme.colorScheme.primary,
        ),
        radius: 13,
        strokeWidth: 0.8,
        child: Material(
          color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.80),
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            borderRadius: BorderRadius.circular(13),
            onTap: onTap,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: narrow ? 20 : 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.8,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: narrow ? 52 : 40,
                    height: narrow ? 52 : 40,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Center(child: _sectionIconWidget(title, narrow ? 28 : 22)),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: narrow
                                ? (defaultTargetPlatform ==
                                          TargetPlatform.android
                                      ? 15.2
                                      : 19)
                                : null,
                            fontWeight: FontWeight.normal,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: narrow
                                ? (defaultTargetPlatform ==
                                          TargetPlatform.android
                                      ? 12
                                      : 15)
                                : null,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pageHeader(
    String title,
    VoidCallback onBack,
    ThemeData theme, {
    IconData? icon,
  }) {
    final headerIcon = icon ?? _sectionIcon(title);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            visualDensity: VisualDensity.compact,
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 4),
          const {
                'Serverless',
                'Firefox VPN',
                'Tor',
                'Aether Core',
                'Xray Core',
                'GOOL',
                'Statistics',
              }.contains(title)
              ? _sectionIconWidget(title, 19)
              : Icon(headerIcon, size: 19, color: _sectionColor(title)),
          const SizedBox(width: 9),
          if (isNarrowSettings(context))
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.normal,
                ),
              ),
            )
          else
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.normal,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final navigation = _navigation();
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final connectionSelected = _selectedId.startsWith('connection::');
    final rootSelected = navigation.rootSections
        .where((s) => s.id == _selectedId)
        .firstOrNull;
    final selectedGroup = _connectionGroup == null
        ? null
        : navigation.connectionItems
              .where(
                (n) => n.title == _connectionGroup && n.directSection == null,
              )
              .firstOrNull;
    _SettingsSectionEntry? selectedConnectionSection;
    if (_connectionSection != null) {
      for (final node in navigation.connectionItems) {
        if (node.directSection?.title == _connectionSection &&
            node.directSection?.id == _selectedId) {
          selectedConnectionSection = node.directSection;
        }
        for (final section in node.sections) {
          if (section.id == _selectedId) selectedConnectionSection = section;
        }
      }
    }

    final isConnectionHome = _selectedId == 'connection::home';
    final isGroupHome = _selectedId.startsWith('connection::group::');
    final children = <Widget>[];
    if (_routingPage != null && rootSelected?.title == 'Routing') {
      children.add(_pageHeader(_routingPage!.title, _back, theme));
      children.add(RoutingPage(config: _routingPage!));
    } else if (rootSelected?.title == 'About' && _versionsOpen) {
      children.add(_pageHeader('Version', _back, theme));
      children.add(const _VersionsPage());
    } else if (rootSelected != null && rootSelected.title != 'Appearance') {
      children.addAll(rootSelected.children);
    } else if (isConnectionHome) {
      children.add(const SizedBox(height: 12));
      for (final node in navigation.connectionItems) {
        children.add(
          _choiceCard(context, node.title, _description(node.title), () {
            if (node.directSection != null) {
              _openConnectionSection(node.directSection!);
            } else {
              _openGroup(node.title);
            }
          }, theme),
        );
      }
    } else if (isGroupHome && selectedGroup != null) {
      children.add(_pageHeader(selectedGroup.title, _back, theme));
      for (final section in selectedGroup.sections) {
        children.add(
          _choiceCard(
            context,
            section.title,
            _description(section.title),
            () => _openConnectionSection(section, group: selectedGroup.title),
            theme,
          ),
        );
      }
    } else if (rootSelected?.title == 'Appearance') {
      if (_appearanceSubsection == null) {
        children.add(const SizedBox(height: 12));
        children.add(
          _choiceCard(
            context,
            'Theme Options',
            defaultTargetPlatform == TargetPlatform.android
                ? 'Appearance mode and accent color'
                : 'Choose the appearance mode and accent color',
            () {
              setState(() => _appearanceSubsection = 'theme');
            },
            theme,
          ),
        );
        children.add(
          _choiceCard(
            context,
            'Font & Typography',
            defaultTargetPlatform == TargetPlatform.android
                ? 'Typeface and text size'
                : 'Select a built-in or custom typeface and adjust text size',
            () {
              setState(() => _appearanceSubsection = 'font');
            },
            theme,
          ),
        );
        children.add(const SettingsCard(children: [_UiScaleTile()]));
        children.add(SizedBox(height: MediaQuery.sizeOf(context).width < 600 ? 14 : 10));
        children.add(
          _choiceCard(context, 'Card Border Style', defaultTargetPlatform == TargetPlatform.android ? 'Borders for home/settings cards' : 'Choose the border appearance of home, settings and side-panel cards', () {
            setState(() => _appearanceSubsection = 'cardBorders');
          }, theme),
        );
      } else if (_appearanceSubsection == 'theme') {
        children.add(
          _pageHeader(
            'Theme Options',
            _back,
            theme,
            icon: Symbols.palette_rounded,
          ),
        );
        children.add(const SettingsCard(children: [_ThemeModeTile()]));
        children.add(const SizedBox(height: 12));
        children.add(const SettingsCard(children: [_ThemeColorTile()]));
        children.add(const SizedBox(height: 12));
        children.add(const _GlassCardSettings());
        children.add(const SizedBox(height: 12));
        children.add(const _SettingsBackgroundCard());
      } else if (_appearanceSubsection == 'cardBorders') {
        children.add(
          _pageHeader(
            'Card Border Style',
            _back,
            theme,
            icon: Icons.border_all_rounded,
          ),
        );
        children.add(const _CardBorderStyleSettings());
      } else {
        children.add(
          _pageHeader(
            'Font Selection',
            _back,
            theme,
            icon: Symbols.font_download_rounded,
          ),
        );
        children.add(const SettingsCard(children: [_UserFontTile()]));
        children.add(const SizedBox(height: 12));
        children.add(const SettingsCard(children: [_FontScaleTile()]));
      }
    } else if (selectedConnectionSection != null) {
      final showV2raySettings =
          _v2raySettingsOpen && selectedConnectionSection.title == 'V2ray';
      final showSpoofSniSettings =
          _spoofSniOpen && selectedConnectionSection.title == 'Worker VLESS';
      final headerTitle = showSpoofSniSettings
          ? 'Spoof SNI'
          : showV2raySettings
              ? 'V2ray Settings'
              : _firefoxSubpageTitle ?? selectedConnectionSection.title;
      children.add(
        _pageHeader(
          headerTitle,
          _back,
          theme,
          icon: showV2raySettings
              ? Symbols.settings_rounded
              : _firefoxSubpageIcon,
        ),
      );
      if (showSpoofSniSettings) {
        children.add(
          SettingsCard(
            children: [
              const ChoicePref(
                'vless.sniSpoof.method',
                'Spoof Method',
                {
                  'wrong-ack': 'Wrong ACK',
                  'wrong-md5': 'Wrong MD5',
                  'wrong-sequence': 'Wrong sequence',
                  'wrong-checksum': 'Checksum',
                  'wrong-timestamp': 'Wrong timestamp',
                },
                icon: Symbols.theater_comedy_rounded,
              ),
              const TextPref(
                'vless.sniSpoof.fakeSni',
                'Fake SNI',
                icon: Symbols.host_rounded,
                hint: '01d.ir',
                validator: validateHost,
              ),
              const TextPref(
                'vless.sniSpoof.connect',
                'Connect',
                icon: Symbols.public_rounded,
                hint: '104.17.148.22:443',
                validator: validateEndpoint,
              ),
            ],
          ),
        );
      } else if (showV2raySettings) {
        children.add(const _V2raySettingsPage());
      } else {
        for (final child in selectedConnectionSection.children) {
          if (child is _SpoofSniSettingsTile) {
            children.add(
              SettingsCard(
                children: [
                  ListTile(
                    leading: const Icon(Symbols.theater_comedy_rounded),
                    title: const Text('Spoof SNI'),
                    subtitle: const Text('Configure spoof method, fake SNI and connect endpoint.'),
                    trailing: const Icon(Symbols.chevron_right_rounded),
                    onTap: _openSpoofSni,
                  ),
                ],
              ),
            );
          } else if (child is FirefoxVpnSettingsPage) {
            children.add(
              FirefoxVpnSettingsPage(onSubpageChanged: _setFirefoxSubpage),
            );
          } else {
            children.add(child);
          }
        }
      }
    }

    final showConnection = connectionSelected;
    final contentSectionTitle =
        rootSelected?.title ??
        _firefoxSubpageTitle ??
        selectedConnectionSection?.title;
    final contentIconColor = contentSectionTitle == null
        ? theme.colorScheme.primary
        : _sectionColor(contentSectionTitle);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    // Nested pages step back first; at a section root, back to the list.
    // A TV is wide (two panes), so its remote Back needs the nested check
    // too, otherwise it would jump straight home from a subpage.
    final nested = _spoofSniOpen ||
        _versionsOpen ||
        _v2raySettingsOpen ||
        _routingPage != null ||
        _appearanceSubsection != null ||
        _connectionSection != null ||
        _connectionGroup != null ||
        _firefoxSubpageBack != null;
    return PopScope(
      canPop: !((narrow && !_showList) || (TvMode.enabled && nested)),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (nested) {
          _back();
        } else {
          setState(() => _showList = true);
        }
      },
      child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!narrow || _showList)
        SizedBox(
          width: narrow ? MediaQuery.sizeOf(context).width : 204,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 5),
            child: CardBorderStyleOverlay(
              style: state.device.sidePanelBorderStyle,
              glowColor: cardGlowColor(
                state.device.sidePanelGlowColor,
                theme.colorScheme.primary,
              ),
              radius: 15,
              strokeWidth: 0.9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: BackdropFilter(
                  enabled: state.device.settingsCardsGlass,
                  filter: ui.ImageFilter.blur(sigmaX: 13, sigmaY: 13),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow.withValues(
                        alpha: state.device.settingsCardsGlass ? 0.58 : 0.96,
                      ),
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.88,
                        ),
                      ),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: ListView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 12,
                      ),
                      children: [
                        for (final section in navigation.rootSections.where(
                          (s) => s.title == 'Global',
                        ))
                          _navTile(
                            context,
                            section.title,
                            section.id,
                            section.id == _selectedId,
                            theme,
                            () {
                              setState(() {
                                _routingPage = null;
                                _versionsOpen = false;
                                _selectedId = section.id;
                                _connectionGroup = null;
                                _connectionSection = null;
                                _appearanceSubsection = null;
                                _firefoxSubpageTitle = null;
                                _firefoxSubpageIcon = null;
                                _firefoxSubpageBack = null;
                              });
                              widget.onSectionChanged?.call(false);
                            },
                          ),
                        _navTile(
                          context,
                          'Connection',
                          'connection::home',
                          isConnectionHome || showConnection,
                          theme,
                          _openConnection,
                        ),
                        for (final section in navigation.rootSections.where(
                          (s) => s.title == 'Browser Security',
                        ))
                          _navTile(
                            context,
                            section.title,
                            section.id,
                            section.id == _selectedId,
                            theme,
                            () {
                              setState(() {
                                _routingPage = null;
                                _versionsOpen = false;
                                _selectedId = section.id;
                                _connectionGroup = null;
                                _connectionSection = null;
                                _appearanceSubsection = null;
                                _firefoxSubpageTitle = null;
                                _firefoxSubpageIcon = null;
                                _firefoxSubpageBack = null;
                              });
                              widget.onSectionChanged?.call(false);
                            },
                          ),
                        for (final section in navigation.rootSections.where(
                          (s) =>
                              !['Global', 'Browser Security'].contains(s.title),
                        ))
                          _navTile(
                            context,
                            section.title,
                            section.id,
                            section.id == _selectedId,
                            theme,
                            () {
                              setState(() {
                                _routingPage = null;
                                _versionsOpen = false;
                                _selectedId = section.id;
                                _connectionGroup = null;
                                _connectionSection = null;
                                _appearanceSubsection = null;
                                _firefoxSubpageTitle = null;
                                _firefoxSubpageIcon = null;
                                _firefoxSubpageBack = null;
                              });
                              widget.onSectionChanged?.call(false);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (!narrow || !_showList)
        Expanded(
          child: DecoratedBox(
            decoration: state.device.showSettingsBackground
                ? const BoxDecoration(
                    image: DecorationImage(
                      image: AssetImage('images/icon/bgs.jpg'),
                      fit: BoxFit.cover,
                      opacity: 0.24,
                    ),
                  )
                : BoxDecoration(color: theme.colorScheme.surface),
            child: Theme(
              data: theme.copyWith(
                // Android: +10% over the Routing baseline, all sections.
                textTheme: theme.textTheme.copyWith(
                  titleLarge: theme.textTheme.titleLarge?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 24.2
                        : null,
                    fontWeight: FontWeight.normal,
                  ),
                  titleMedium: theme.textTheme.titleMedium?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 15.4
                        : 14,
                    fontWeight: FontWeight.normal,
                  ),
                  titleSmall: theme.textTheme.titleSmall?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 15.4
                        : null,
                    fontWeight: FontWeight.normal,
                  ),
                  bodyLarge: theme.textTheme.bodyLarge?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 17.6
                        : null,
                    fontWeight: FontWeight.normal,
                  ),
                  bodyMedium: theme.textTheme.bodyMedium?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 13.75
                        : 12.5,
                    fontWeight: FontWeight.normal,
                  ),
                  bodySmall: theme.textTheme.bodySmall?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 12.65
                        : 11.5,
                    fontWeight: FontWeight.normal,
                  ),
                  labelLarge: theme.textTheme.labelLarge?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 13.75
                        : 12.5,
                    fontWeight: FontWeight.normal,
                  ),
                  labelMedium: theme.textTheme.labelMedium?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 13.2
                        : null,
                    fontWeight: FontWeight.normal,
                  ),
                  labelSmall: theme.textTheme.labelSmall?.copyWith(
                    fontSize:
                        defaultTargetPlatform == TargetPlatform.android
                        ? 12.1
                        : null,
                    fontWeight: FontWeight.normal,
                  ),
                ),
                iconTheme: theme.iconTheme.copyWith(
                  size: 18,
                  color: contentIconColor,
                ),
                listTileTheme: theme.listTileTheme.copyWith(
                  visualDensity: VisualDensity.compact,
                  minTileHeight: 44,
                  minVerticalPadding: 4,
                  iconColor: contentIconColor,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                cardTheme: theme.cardTheme.copyWith(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  color: theme.colorScheme.surfaceContainer.withValues(
                    alpha: state.device.settingsCardsGlass ? 0.58 : 0.80,
                  ),
                  shape: StyledCardShape(
                    style: state.device.settingsCardBorderStyle,
                    glowColor: cardGlowColor(
                      state.device.settingsCardGlowColor,
                      theme.colorScheme.primary,
                    ),
                    gradientColor: theme.colorScheme.tertiary,
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide.none,
                  ),
                ),
                filledButtonTheme: FilledButtonThemeData(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF173B70),
                    foregroundColor: Colors.white,
                  ),
                ),
                elevatedButtonTheme: ElevatedButtonThemeData(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF173B70),
                    foregroundColor: Colors.white,
                  ),
                ),
                outlinedButtonTheme: OutlinedButtonThemeData(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xFF173B70),
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF173B70)),
                  ),
                ),
                textButtonTheme: TextButtonThemeData(
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFF173B70),
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              child: RoutingNavigationScope(
                onOpen: _openRoutingPage,
                child: _VersionNavigation(
                  onOpen: _openVersions,
                  child: _SpoofSniNavigation(
                    onOpen: _openSpoofSni,
                    child: _V2raySettingsNavigation(
                      onOpen: _openV2raySettings,
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 32, top: 4),
                        children: children,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
      ),
    );
  }
}

Color _sectionColor(String title) => switch (title) {
  'Global' => const Color(0xFF3B82F6),
  'Connection' => const Color(0xFF0EA5E9),
  'Browser Security' => const Color(0xFF10B981),
  'Worker VLESS' => const Color(0xFF22A6B3),
  'Xray Core' => const Color(0xFF3B82F6),
  'V2ray' => const Color(0xFF22A6B3),
  'Aether Core' => const Color(0xFF8B5CF6),
  'MASQUE' => const Color(0xFFF28C28),
  'WARP' => const Color(0xFFF48120),
  'Firefox VPN' => const Color(0xFFFF7139),
  'Connection & DNS' => const Color(0xFF8B5CF6),
  'Account' => const Color(0xFF4285D4),
  'Region' => const Color(0xFF62B878),
  'Cloudflare Relay' => const Color(0xFFF28C28),
  'SSH' => const Color(0xFF18A999),
  'Tor' => const Color(0xFF7D4698),
  'Serverless' => const Color(0xFF568BFF),
  'Routing' => const Color(0xFF0D9488),
  'Bypass rules' => const Color(0xFF16A34A),
  'Sanction rules' => const Color(0xFFF59E0B),
  'Block rules' => const Color(0xFFEF4444),
  'Font Selection' => const Color(0xFF38A6B8),
  'Import / Export' => const Color(0xFF3B82F6),
  'Appearance' => const Color(0xFF78B7FF),
  'Theme Options' => const Color(0xFFB084F5),
  'Font & Typography' => const Color(0xFF38A6B8),
  'About' => const Color(0xFF8B5CF6),
  _ => const Color(0xFF64748B),
};

Widget _sectionIconWidget(String title, double size) {
  final color = _sectionColor(title);
  final fallback = Icon(_sectionIcon(title), size: size, color: color);
  final asset = switch (title) {
    'Serverless' => 'images/icon/Serverless.png',
    'Firefox VPN' => 'images/icon/Firefox-Icon.png',
    'Tor' => 'images/icon/Tor-Icon.png',
    'Aether Core' => 'images/icon/Aether-Icon.png',
    'Xray Core' => 'images/icon/Patterniha.png',
    'GOOL' => 'images/icon/GOOL-Icon.png',
    'V2ray' => 'images/icon/V2ray-Icon.png',
    'Statistics' => 'images/icon/Statistics-Icon.png',
    _ => null,
  };
  final Widget icon = asset == null
      ? fallback
      : Image.asset(
          asset,
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => fallback,
        );
  return SizedBox(
    width: size,
    height: size,
    child: Center(child: icon),
  );
}

/// Consistent rounded icons for the Settings navigation.
IconData _sectionIcon(String title) => switch (title) {
  'Global' => Icons.tune_rounded,
  'Connection' => Symbols.wifi_tethering_rounded,
  'Browser Security' => Icons.security_rounded,
  'Worker VLESS' => Icons.route_rounded,
  'Xray Core' => Icons.memory_rounded,
  'Aether Core' => Icons.bubble_chart_rounded,
  'MASQUE' => Icons.shield_rounded,
  'WARP' => Icons.cloud_rounded,
  'Firefox VPN' => Icons.pets_rounded,
  'SSH' => Icons.key_rounded,
  'Tor' => Icons.visibility_off_rounded,
  'Serverless' => Icons.cloud_queue_rounded,
  'Routing' => Icons.alt_route_rounded,
  'Bypass rules' => Icons.route_rounded,
  'Sanction rules' => Icons.shield_rounded,
  'Block rules' => Icons.block_rounded,
  'Font Selection' => Icons.text_fields_rounded,
  'Import / Export' => Icons.import_export_rounded,
  'Appearance' => Icons.palette_rounded,
  'Theme Options' => Icons.palette_rounded,
  'Font & Typography' => Icons.text_fields_rounded,
  'About' => Icons.info_outline_rounded,
  _ => Icons.settings_rounded,
};


/// Whole-UI scale (100-175% in 25% steps), like the font-size slider.
/// Default 150% on Linux (OS scale usually 100 there), 100% elsewhere.
class _UiScaleTile extends StatelessWidget {
  const _UiScaleTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: state.uiScalePercent,
      builder: (context, percent, _) {
        final theme = Theme.of(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Symbols.zoom_in_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'UI Scale',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$percent%',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Scale everything in the app, not only text.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              Slider(
                value: percent.toDouble(),
                min: 100,
                max: 175,
                divisions: 3,
                label: '$percent%',
                onChanged: (v) => state.setUiScalePercent(v.round()),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final step in const [100, 125, 150, 175])
                    Text(
                      '$step%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: step == percent
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// App-wide text size, independent of the Windows display scaling.
class _FontScaleTile extends StatelessWidget {
  const _FontScaleTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: state.fontScale,
      builder: (context, scale, _) {
        final theme = Theme.of(context);
        final percent = ((scale - 0.8) / 0.5).clamp(0.0, 1.0);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Symbols.text_fields_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Font Size',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Adjust the text scale throughout the app.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final usableWidth = (constraints.maxWidth - 24)
                      .clamp(0.0, double.infinity)
                      .toDouble();
                  return Column(
                    children: [
                      Slider(
                        value: scale,
                        min: 0.8,
                        max: 1.3,
                        divisions: 10,
                        label: null,
                        onChanged: state.setFontScale,
                      ),
                      SizedBox(
                        height: 22,
                        child: Stack(
                          children: [
                            Positioned(
                              left: (12 + usableWidth * percent)
                                  .clamp(0.0, constraints.maxWidth - 12)
                                  .toDouble(),
                              child: Transform.translate(
                                offset: const Offset(-12, 0),
                                child: Text(
                                  '${(scale * 100).round()}%',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.normal,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// User fonts are loaded from the Fonts folder beside the running executable.
class _UserFontTile extends StatefulWidget {
  const _UserFontTile();

  @override
  State<_UserFontTile> createState() => _UserFontTileState();
}

class _UserFontTileState extends State<_UserFontTile>
    with WidgetsBindingObserver {
  String? _selectedFamily;
  String? _hoveredBuiltInFont;

  static const _builtInFonts = {
    'Tahoma': 'Tahoma',
    'ClashGrotesk': 'Clash Grotesk',
    'Segoe UI': 'Segoe UI',
    'Arial': 'Arial',
  };

  // ClashGrotesk is bundled. Tahoma/Arial are offered on Android too and
  // mapped to Android system sans fonts in buildTheme (see theme.dart).
  Map<String, String> get _availableBuiltInFonts =>
      defaultTargetPlatform == TargetPlatform.android
      ? const {
          'Tahoma': 'Tahoma',
          'Arial': 'Arial',
          'ClashGrotesk': 'Clash Grotesk',
        }
      : _builtInFonts;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = AppScope.read(context);
    _selectedFamily = state.fontFamily.value;
    state.refreshUserFonts();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppScope.read(context).refreshUserFonts();
    }
  }

  Future<void> _apply() async {
    final family = _selectedFamily;
    if (family == null) return;
    try {
      await AppScope.read(context).applyFontFamily(family);
      if (!mounted) return;
      final state = AppScope.read(context);
      AppToast.showSnackBar(
        context,
        SnackBar(
          content: Text(
            'Font applied: ${_availableBuiltInFonts[family] ?? state.userFonts.where((font) => font.family == family).firstOrNull?.name ?? family}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      AppToast.showSnackBar(
        context,
        SnackBar(content: Text('Could not load this font: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final fonts = state.userFonts;
    final customSelected = fonts.any((font) => font.family == _selectedFamily);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Symbols.font_download_rounded,
                color: theme.colorScheme.primary,
                size: 19,
              ),
              const SizedBox(width: 9),
              Text(
                'Built-in Fonts',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.normal,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                for (final entry in _availableBuiltInFonts.entries) ...[
                  MouseRegion(
                    onEnter: (_) =>
                        setState(() => _hoveredBuiltInFont = entry.key),
                    onExit: (_) => setState(() {
                      if (_hoveredBuiltInFont == entry.key) {
                        _hoveredBuiltInFont = null;
                      }
                    }),
                    child: ChoiceChip(
                      label: Text(entry.value),
                      selected: _selectedFamily == entry.key,
                      showCheckmark: false,
                      visualDensity: const VisualDensity(
                        horizontal: -1,
                        vertical: -1,
                      ),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      backgroundColor: _hoveredBuiltInFont == entry.key
                          ? const Color(0x3316A34A)
                          : null,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) {
                        setState(() => _selectedFamily = entry.key);
                        unawaited(_apply());
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: ChipMenu<String>(
                  values: [for (final font in fonts) font.family],
                  selected: customSelected ? _selectedFamily : null,
                  label: (family) =>
                      fonts.firstWhere((font) => font.family == family).name,
                  placeholder: defaultTargetPlatform == TargetPlatform.android ? 'Select custom font' : 'Select from Fonts folder',
                  width: 280,
                  expand: true,
                  onSelected: (value) {
                    setState(() => _selectedFamily = value);
                    unawaited(_apply());
                  },
                  enabled: fonts.isNotEmpty,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: defaultTargetPlatform == TargetPlatform.android ? 'Add custom font' : 'Open Fonts folder',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Symbols.folder_open_rounded),
                onPressed: () async {
                  try {
                    await state.openUserFontsFolder();
                  } catch (error) {
                    if (!context.mounted) return;
                    AppToast.showSnackBar(
                      context,
                      SnackBar(
                        content: Text('Could not open Fonts folder: $error'),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            defaultTargetPlatform == TargetPlatform.android ? 'Custom fonts: place .ttf or .otf files in the app Fonts folder.' : 'Place .ttf or .otf files in the Fonts folder inside the app directory.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }
}

class _GlowColorWheel extends StatelessWidget {
  const _GlowColorWheel({required this.selectedColor, required this.onChanged});
  final Color selectedColor;
  final ValueChanged<Color> onChanged;

  void _pick(Offset position, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final delta = position - center;
    final radius = size.shortestSide / 2 - 5;
    final hue = (math.atan2(delta.dy, delta.dx) * 180 / math.pi + 360) % 360;
    final saturation = (delta.distance / radius).clamp(0.0, 1.0).toDouble();
    onChanged(HSVColor.fromAHSV(1, hue, saturation, 1).toColor());
  }

  @override
  Widget build(BuildContext context) {
    const size = Size.square(176);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTapDown: (details) => _pick(details.localPosition, size),
          onPanDown: (details) => _pick(details.localPosition, size),
          onPanUpdate: (details) => _pick(details.localPosition, size),
          child: CustomPaint(
            size: size,
            painter: _GlowColorWheelPainter(selectedColor),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Drag on the wheel to choose a custom Glow color',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _GlowColorWheelPainter extends CustomPainter {
  const _GlowColorWheelPainter(this.selectedColor);
  final Color selectedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 5;
    final rect = Rect.fromCircle(center: center, radius: radius);
    // Match HSV's clockwise hue direction: red → yellow → green → cyan → blue → magenta.
    final hueWheel = SweepGradient(
      colors: const [
        Color(0xFFFF0000),
        Color(0xFFFFFF00),
        Color(0xFF00FF00),
        Color(0xFF00FFFF),
        Color(0xFF0000FF),
        Color(0xFFFF00FF),
        Color(0xFFFF0000),
      ],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = hueWheel.createShader(rect),
    );
    final saturation = RadialGradient(
      colors: const [Colors.white, Colors.transparent],
      stops: const [0, 1],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = saturation.createShader(rect),
    );

    final hsv = HSVColor.fromColor(selectedColor);
    final angle = hsv.hue * math.pi / 180;
    final marker =
        center +
        Offset(math.cos(angle), math.sin(angle)) * (radius * hsv.saturation);
    canvas.drawCircle(
      marker,
      7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Colors.white,
    );
    canvas.drawCircle(
      marker,
      7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: 0.65),
    );
    canvas.drawCircle(marker, 4, Paint()..color = selectedColor);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.75),
    );
  }

  @override
  bool shouldRepaint(covariant _GlowColorWheelPainter oldDelegate) =>
      selectedColor != oldDelegate.selectedColor;
}

/// Three independent, immediately saved border-style and Glow-color preferences.
class _CardBorderStyleSettings extends StatefulWidget {
  const _CardBorderStyleSettings();
  @override
  State<_CardBorderStyleSettings> createState() =>
      _CardBorderStyleSettingsState();
}

class _CardBorderStyleSettingsState extends State<_CardBorderStyleSettings> {
  String? _expandedGlowSection;

  Widget _section(
    BuildContext context, {
    required String title,
    required String description,
    required String path,
    required String selected,
    required String colorPath,
    required String selectedColor,
  }) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final activeColor = cardGlowColor(selectedColor, theme.colorScheme.primary);
    Widget option(String label, String value, {bool expand = true}) {
      final active = selected == value;
      final tile = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Material(
            color: active
                ? theme.colorScheme.secondaryContainer
                : theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.52,
                  ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
              side: BorderSide(
                color: active && value == 'glow'
                    ? activeColor
                    : active
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant,
                width: active ? 1.4 : 0.7,
              ),
            ),
            child: InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              borderRadius: BorderRadius.circular(9),
              onTap: () {
                state.write(path, value);
                setState(
                  () => _expandedGlowSection = value == 'glow'
                      ? (_expandedGlowSection == title ? null : title)
                      : null,
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 3,
                  vertical: 10,
                ),
                child: Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (value == 'glow') ...[
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: activeColor,
                            boxShadow: [
                              BoxShadow(
                                color: activeColor.withValues(alpha: 0.72),
                                blurRadius: 7,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      if (value == 'gradient') ...[
                        const _GradientBorderPreview(),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: active
                                ? theme.colorScheme.onSecondaryContainer
                                : theme.colorScheme.onSurface,
                            fontWeight: FontWeight.normal,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      return expand ? Expanded(child: tile) : tile;
    }

    return SettingsCard(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 14, 0, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.normal,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              // Classic / Glow / Gradient side by side horizontally,
              // including on phones.
              Row(
                children: [
                  option('Classic', 'classic'),
                  option('Glow', 'glow'),
                  option('Gradient', 'gradient'),
                ],
              ),
              if (selected == 'glow' && _expandedGlowSection == title) ...[
                const SizedBox(height: 14),
                Text(
                  'Pick Your Favorite Color',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: _GlowColorWheel(
                    selectedColor: activeColor,
                    onChanged: (color) => state.write(
                      colorPath,
                      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final device = AppScope.of(context).device;
    return Column(
      children: [
        _section(
          context,
          title: 'Home Cards',
          description: 'Cards shown on the main dashboard.',
          path: 'device.theme.homeCardBorderStyle',
          selected: device.homeCardBorderStyle,
          colorPath: 'device.theme.homeCardGlowColor',
          selectedColor: device.homeCardGlowColor,
        ),
        const SizedBox(height: 12),
        _section(
          context,
          title: 'Settings Cards',
          description: 'Cards throughout the right-hand settings pages.',
          path: 'device.theme.settingsCardBorderStyle',
          selected: device.settingsCardBorderStyle,
          colorPath: 'device.theme.settingsCardGlowColor',
          selectedColor: device.settingsCardGlowColor,
        ),
        const SizedBox(height: 12),
        _section(
          context,
          title: 'Side Panel',
          description: 'The Connections side panel and its border.',
          path: 'device.theme.sidePanelBorderStyle',
          selected: device.sidePanelBorderStyle,
          colorPath: 'device.theme.sidePanelGlowColor',
          selectedColor: device.sidePanelGlowColor,
        ),
      ],
    );
  }
}

class _GradientBorderPreview extends StatelessWidget {
  const _GradientBorderPreview();

  @override
  Widget build(BuildContext context) => Container(
    width: 13,
    height: 13,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: const SweepGradient(
        colors: [
          Color(0xFF9B5DE5),
          Color(0xFF172B78),
          Color(0xFFFF9F43),
          Color(0xFFE84855),
          Color(0xFF9B5DE5),
        ],
      ),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.72),
        width: 0.7,
      ),
    ),
  );
}

/// Light / dark / follow the OS.
class _ThemeModeTile extends StatelessWidget {
  const _ThemeModeTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ValueListenableBuilder(
      valueListenable: state.themeMode,
      builder: (context, mode, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ListTile(
            leading: Icon(Symbols.contrast_rounded),
            title: Text('Theme mode'),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              isNarrowSettings(context) ? 12 : 0,
              0,
              isNarrowSettings(context) ? 12 : 0,
              16,
            ),
            child: Center(
              child: SizedBox(
                width: isNarrowSettings(context) ? double.infinity : null,
                child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ],
                  selected: {mode},
                  onSelectionChanged: (v) => state.setThemeMode(v.first),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One glass-theme card with two independent, immediately persisted controls.
class _GlassCardSettings extends StatelessWidget {
  const _GlassCardSettings();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    return SettingsCard(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            isNarrowSettings(context) ? 12 : 16,
            18,
            isNarrowSettings(context) ? 12 : 16,
            10,
          ),
          child: Row(
            children: [
              Icon(
                Icons.blur_on_rounded,
                color: theme.colorScheme.primary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Glass Theme',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Transparent surface style independently for each area.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _GlassThemeToggle(
          title: 'Home Cards',
          subtitle: defaultTargetPlatform == TargetPlatform.android
              ? 'Glass surface on dashboard cards.'
              : 'Use a subtle transparent glass surface on dashboard cards.',
          value: state.device.homeCardsGlass,
          onChanged: (next) => state.write('device.theme.homeCardsGlass', next),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Divider(
            height: 1,
            thickness: 0.7,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        _GlassThemeToggle(
          title: 'Settings Cards + Side Panel',
          subtitle: defaultTargetPlatform == TargetPlatform.android
              ? 'Glass on settings cards and side panel.'
              : 'Apply the glass surface to settings cards and the Connections side panel.',
          value: state.device.settingsCardsGlass,
          onChanged: (next) =>
              state.write('device.theme.settingsCardsGlass', next),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}


class _SettingsBackgroundCard extends StatelessWidget {
  const _SettingsBackgroundCard();
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return SettingsCard(children: [
      _GlassThemeToggle(
        title: 'Settings Background Image',
        subtitle: 'Show the background image in Settings.',
        value: state.device.showSettingsBackground,
        onChanged: (next) =>
            state.write('device.theme.showSettingsBackground', next),
      ),
    ]);
  }
}

class _GlassThemeToggle extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _GlassThemeToggle({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isNarrowSettings(context) ? 12 : 16,
        vertical: 12,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.normal),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Semantics(
            toggled: value,
            button: true,
            label: title,
            child: CompactSwitchSlot(
              child: Transform.scale(
              scale: 0.42,
              alignment: Alignment.centerRight,
              child: Switch(
                value: value,
                activeTrackColor: const Color(0xFF159B69),
                activeThumbColor: Colors.white,
                inactiveTrackColor: scheme.surfaceContainerHighest,
                inactiveThumbColor: Colors.white,
                trackOutlineColor: WidgetStatePropertyAll(
                  value ? const Color(0xFF39C98C) : scheme.outlineVariant,
                ),
                onChanged: onChanged,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Theme colour picker: a row of colour circles, the selected one checked.
class _ThemeColorTile extends StatelessWidget {
  const _ThemeColorTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: state.themeColor,
      builder: (context, selected, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ListTile(
            leading: Icon(Symbols.palette_rounded),
            title: Text('Theme color'),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Center(
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final c in ThemeColor.values)
                    Tooltip(
                      message: c.label,
                      child: InkWell(
                        mouseCursor: WidgetStateMouseCursor.clickable,
                        customBorder: const CircleBorder(),
                        onTap: () => state.setThemeColor(c),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.seed,
                            // Ring around the selected colour.
                            border: Border.all(
                              color: c == selected
                                  ? scheme.onSurface
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                          child: c == selected
                              ? const Icon(
                                  Symbols.check_rounded,
                                  color: Colors.white,
                                  size: 20,
                                )
                              : null,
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

/// A routing group: the presets on and how many custom entries; opens its page.
class _RulesTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final String group;
  final Map<String, String> labels;
  final String domainHint;

  /// Null for a group without custom IPs.
  final String? ipHint;
  final String? help;
  const _RulesTile({
    required this.title,
    required this.icon,
    required this.group,
    required this.labels,
    required this.domainHint,
    this.ipHint,
    this.help,
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final routing = state.profile.routing;
    final enabled = [
      for (final e in labels.entries)
        if (state.readBool('routing.$group.presets.${e.key}')) e.value,
    ];
    final countrySummary = group == 'bypass'
        ? routing.geoFilesCountry != routing.geoCountry
              ? 'Please Update Geo Files'
              : '${RoutingPage.geoCountries[routing.geoCountry] ?? 'Country'} Geo Rules'
        : null;
    final presetSummary = [
      ?countrySummary,
      if (enabled.isNotEmpty) enabled.join(', '),
    ];
    final custom =
        state.readList('routing.$group.domains').length +
        (ipHint == null ? 0 : state.readList('routing.$group.ips').length);
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(
        [
          presetSummary.isEmpty ? 'No presets' : presetSummary.join(', '),
          if (custom > 0) '$custom custom',
        ].join(' · '),
        maxLines: defaultTargetPlatform == TargetPlatform.android ? 1 : 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Symbols.chevron_right_rounded),
      onTap: () {
        final destination = RoutingPageConfig(
          title: title,
          group: group,
          labels: labels,
          domainHint: domainHint,
          ipHint: ipHint,
          help: help,
        );
        final navigation = RoutingNavigationScope.maybeOf(context);
        if (navigation != null) {
          navigation.onOpen(destination);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text(title)),
                body: RoutingPage(config: destination),
              ),
            ),
          );
        }
      },
    );
  }
}

/// Custom domain row: tap to attach a domain while none is set; the trash icon detaches it.
class _CustomDomainTile extends StatefulWidget {
  const _CustomDomainTile();

  @override
  State<_CustomDomainTile> createState() => _CustomDomainTileState();
}

class _CustomDomainTileState extends State<_CustomDomainTile> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() => _busy = true);
    try {
      await action();
      AppToast.showSnackBar(context, SnackBar(content: Text(success)));
    } on StateError catch (e) {
      AppToast.showSnackBar(context, SnackBar(content: Text(e.message)));
    } catch (e) {
      AppToast.showSnackBar(context, SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final state = AppScope.read(context);
    final domain = await showTextInputDialog(
      context,
      title: 'Add custom domain',
      hint: 'vpn.example.com',
      help:
          'The domain must be registered on the same Cloudflare account. '
          'Just add a desired subdomain which is not available on Cloudflare yet. '
          'NotDev VPN creates the DNS record and adds it to the worker.',
      validator: (v) => isDomain(v) ? null : 'Invalid domain',
    );
    if (domain == null || !mounted) return;
    await _run(
      () => state.setCustomDomain(domain.toLowerCase()),
      'Custom domain added',
    );
  }

  Future<void> _delete() async {
    final state = AppScope.read(context);
    final domain = state.worker!.customDomain ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete custom domain?'),
        content: Text(
          '$domain will be detached from the worker in Cloudflare. '
          'Configs fall back to the workers.dev address.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(state.removeCustomDomain, 'Custom domain deleted');
  }

  @override
  Widget build(BuildContext context) {
    final domain = AppScope.of(context).worker?.customDomain ?? '';
    return ListTile(
      leading: const Icon(Symbols.host_rounded),
      title: const Text('Custom domain'),
      subtitle: Text(domain.isEmpty ? 'Not set' : domain),
      onTap: _busy || domain.isNotEmpty ? null : _add,
      trailing: _busy
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : domain.isEmpty
          ? null
          : IconButton(
              tooltip: 'Delete custom domain',
              icon: const Icon(Symbols.delete_outline_rounded),
              onPressed: _delete,
            ),
    );
  }
}

/// Windows CA creation and installation guide for Serverless Domain Fronting.
class _CertificateStep extends StatelessWidget {
  final String number;
  final String text;

  const _CertificateStep(this.number, this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 26,
            child: Text(
              number,
              style: const TextStyle(fontWeight: FontWeight.normal),
            ),
          ),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _WindowsMitmCaTile extends StatefulWidget {
  const _WindowsMitmCaTile();

  @override
  State<_WindowsMitmCaTile> createState() => _WindowsMitmCaTileState();
}

class _WindowsMitmCaTileState extends State<_WindowsMitmCaTile> {
  late Future<({bool created, bool installed})> _status = _loadStatus();
  bool _busy = false;

  Future<({bool created, bool installed})> _loadStatus() async {
    final state = AppScope.read(context);
    final created = await state.hasMitmCa();
    final installed = created && await state.isMitmCaInstalled();
    return (created: created, installed: installed);
  }

  void _refresh() {
    if (mounted) setState(() => _status = _loadStatus());
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      await AppScope.read(context).createMitmCa();
      if (!mounted) return;
      AppToast.showSnackBar(
        context,
        const SnackBar(content: Text('Certificate created successfully.')),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.showSnackBar(
        context,
        SnackBar(content: Text('Could not create the certificate: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _refresh();
      }
    }
  }

  Future<void> _install() async {
    final state = AppScope.read(context);
    var installStarted = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          icon: const Icon(
            Symbols.verified_user_rounded,
            size: 36,
            weight: 600,
          ),
          title: const Text('Install NotDev MITM certificate'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _CertificateStep(
                  '1.',
                  'Press “Install” below to open the certificate.',
                ),
                const _CertificateStep(
                  '2.',
                  'In the certificate window, click “Install Certificate...”.',
                ),
                const _CertificateStep(
                  '3.',
                  'Choose “Current User” and click Next.',
                ),
                const _CertificateStep(
                  '4.',
                  'Select “Place all certificates in the following store”.',
                ),
                const _CertificateStep(
                  '5.',
                  'Click Browse, then choose “Trusted Root Certification Authorities”.',
                ),
                const _CertificateStep(
                  '6.',
                  'Click Next → Finish and confirm the Windows security prompt.',
                ),
                const SizedBox(height: 16),
                const Text(
                  'Edge and Chrome use the Windows certificate store.',
                ),
                const SizedBox(height: 8),
                const Text('For Firefox:'),
                const Padding(
                  padding: EdgeInsets.only(left: 12, top: 4),
                  child: Text(
                    'Import the certificate under Settings → Privacy & Security → Certificates.',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '⚠️ Only trust the certificate generated by this NotDev installation.',
                ),
                const SizedBox(height: 6),
                const Text('⚠️ Never share NotDev-Cert.key.'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(installStarted ? 'Close' : 'Cancel'),
            ),
            FilledButton(
              onPressed: installStarted
                  ? null
                  : () async {
                      setDialogState(() => installStarted = true);
                      try {
                        await state.openMitmCaCertificate();
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() => installStarted = false);
                          AppToast.showSnackBar(
                            context,
                            SnackBar(
                              content: Text(
                                'Could not open the certificate: $e',
                              ),
                            ),
                          );
                        }
                      }
                    },
              child: const Text('Install'),
            ),
          ],
        ),
      ),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({bool created, bool installed})>(
      future: _status,
      builder: (context, snapshot) {
        final status = snapshot.data;
        final created = status?.created ?? false;
        final installed = status?.installed ?? false;
        final subtitle = snapshot.connectionState == ConnectionState.waiting
            ? 'Checking certificate…'
            : !created
            ? 'Not installed'
            : installed
            ? 'Installed'
            : 'Created · Not installed';
        return ListTile(
          leading: const Icon(Symbols.vpn_key_rounded),
          title: const Text('MITM certificate'),
          subtitle: Text(subtitle),
          trailing: _busy
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonalIcon(
                  icon: Icon(
                    created ? Symbols.security_rounded : Symbols.add_rounded,
                    size: 18,
                  ),
                  label: Text(created ? 'Install' : 'Create'),
                  onPressed: snapshot.connectionState == ConnectionState.waiting
                      ? null
                      : created
                      ? _install
                      : _create,
                ),
        );
      },
    );
  }
}

/// Domain Fronting's CA (NotDev-Cert.crt / .key): created on this device on first install, then
/// handed to Android's certificate install (like [_WarpAccountTile]).
class _MitmCaTile extends StatefulWidget {
  const _MitmCaTile();

  @override
  State<_MitmCaTile> createState() => _MitmCaTileState();
}

class _MitmCaTileState extends State<_MitmCaTile> {
  late Future<bool> _created = AppScope.read(context).hasMitmCa();
  bool _busy = false;

  Future<void> _install() async {
    final state = AppScope.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Symbols.verified_user_rounded, size: 36, weight: 600),
        title: const Text('Install certificate'),
        content: const Text(
          'Certificate will be saved to Downloads folder. Install it in Settings → '
          'Security → Encryption & credentials → Install a certificate → CA certificate.\n\n'
          'Never share NotDev VPN certificate files with anyone. Whoever has them can sniff your '
          'browser traffic.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Install'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final saved = await state.installMitmCa();
      if (saved != null) {
        AppToast.showSnackBar(
          context,
          SnackBar(content: Text('Saved to $saved')),
        );
      }
    } catch (e) {
      AppToast.showSnackBar(
        context,
        SnackBar(content: Text('Could not install the certificate: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _created = state.hasMitmCa();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _created,
      builder: (context, snapshot) {
        final created = snapshot.data ?? false;
        return ListTile(
          leading: const Icon(Symbols.vpn_key_rounded),
          title: const Text('MITM certificate'),
          subtitle: Text(created ? 'Created' : 'Not created'),
          trailing: _busy
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonalIcon(
                  icon: const Icon(Symbols.security_rounded, size: 18),
                  label: const Text('Install'),
                  onPressed: _install,
                ),
        );
      },
    );
  }
}

/// Shows the registered WARP account and renews it (panel: "Renew Warp Accounts").
class _WarpAccountTile extends StatelessWidget {
  const _WarpAccountTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final registered = state.profile.warp.account != null;
    return ListTile(
      leading: const Icon(Symbols.vpn_key_rounded),
      title: const Text('WARP account'),
      subtitle: Text(registered ? 'Registered' : 'Not registered'),
      trailing: state.renewingWarp
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : FilledButton.tonalIcon(
              icon: const Icon(Symbols.autorenew_rounded, size: 18),
              label: Text(registered ? 'Renew' : 'Register'),
              onPressed: () async {
                if (registered) {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Renew WARP account'),
                      content: const Text(
                        'Are you sure? A new account replaces the current one.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          child: const Text('Renew'),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                }
                try {
                  await state.renewWarpAccount();
                  AppToast.showSnackBar(
                    context,
                    const SnackBar(content: Text('WARP account updated')),
                  );
                } on StateError catch (e) {
                  AppToast.showSnackBar(
                    context,
                    SnackBar(content: Text(e.message)),
                  );
                }
              },
            ),
    );
  }
}

/// Shows Aether's local MASQUE identity and can replace it with a newly registered identity.
class _AetherMasqueAccountTile extends StatelessWidget {
  const _AetherMasqueAccountTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return FutureBuilder<bool>(
      future: state.hasAetherMasqueIdentity,
      builder: (context, snapshot) {
        final registered = snapshot.data == true;
        return ListTile(
          leading: const Icon(Symbols.vpn_key_rounded),
          title: const Text('MASQUE account'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                snapshot.connectionState == ConnectionState.waiting
                    ? 'Checking…'
                    : registered
                    ? 'Registered'
                    : 'Not registered',
              ),
              if (state.isBusy)
                Text(
                  'Wait until the connection attempt finishes before registering.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          trailing: state.renewingAetherMasque
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonalIcon(
                  icon: const Icon(Symbols.autorenew_rounded, size: 18),
                  label: Text(registered ? 'Renew' : 'Register'),
                  onPressed:
                      snapshot.connectionState == ConnectionState.waiting ||
                          state.isBusy
                      ? null
                      : () async {
                          if (registered) {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text(
                                  'Renew Aether MASQUE identity',
                                ),
                                content: const Text(
                                  'A new MASQUE identity will replace the current one. Continue?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(true),
                                    child: const Text('Renew'),
                                  ),
                                ],
                              ),
                            );
                            if (ok != true) return;
                          }
                          try {
                            await state.renewAetherMasqueIdentity();
                            AppToast.showSnackBar(
                              context,
                              const SnackBar(
                                content: Text('Aether MASQUE identity updated'),
                              ),
                            );
                          } catch (e) {
                            AppToast.showSnackBar(
                              context,
                              SnackBar(content: Text('$e')),
                            );
                          }
                        },
                ),
        );
      },
    );
  }
}

/// Shows Aether's independent WireGuard/WARP identity and can register or renew it.
class _AetherWgAccountTile extends StatelessWidget {
  const _AetherWgAccountTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return FutureBuilder<bool>(
      future: state.hasAetherWgIdentity,
      builder: (context, snapshot) {
        final registered = snapshot.data == true;
        return ListTile(
          leading: const Icon(Symbols.vpn_key_rounded),
          title: const Text('WARP account'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                snapshot.connectionState == ConnectionState.waiting
                    ? 'Checking…'
                    : registered
                    ? 'Registered'
                    : 'Not registered',
              ),
              if (state.isBusy)
                Text(
                  'Wait until the connection attempt finishes before registering.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          trailing: state.renewingAetherWg
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : FilledButton.tonalIcon(
                  icon: const Icon(Symbols.autorenew_rounded, size: 18),
                  label: Text(registered ? 'Renew' : 'Register'),
                  onPressed:
                      snapshot.connectionState == ConnectionState.waiting ||
                          state.isBusy
                      ? null
                      : () async {
                          if (registered) {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('Renew Aether WARP identity'),
                                content: const Text(
                                  'A new WireGuard/WARP identity will replace the current one without changing the MASQUE identity. Continue?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(true),
                                    child: const Text('Renew'),
                                  ),
                                ],
                              ),
                            );
                            if (ok != true) return;
                          }
                          try {
                            await state.renewAetherWgIdentity();
                            AppToast.showSnackBar(
                              context,
                              const SnackBar(
                                content: Text('Aether WARP identity updated'),
                              ),
                            );
                          } catch (e) {
                            AppToast.showSnackBar(
                              context,
                              SnackBar(content: Text('$e')),
                            );
                          }
                        },
                ),
        );
      },
    );
  }
}

/// Shows the registered MASQUE account and renews it, like [_WarpAccountTile].
class _MasqueAccountTile extends StatelessWidget {
  const _MasqueAccountTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final registered = state.profile.masque.account != null;
    return ListTile(
      leading: const Icon(Symbols.vpn_key_rounded),
      title: const Text('MASQUE account'),
      subtitle: Text(registered ? 'Registered' : 'Not registered'),
      trailing: state.renewingMasque
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : FilledButton.tonalIcon(
              icon: const Icon(Symbols.autorenew_rounded, size: 18),
              label: Text(registered ? 'Renew' : 'Register'),
              onPressed: () async {
                if (registered) {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Renew MASQUE account'),
                      content: const Text(
                        'Are you sure? A new account replaces the current one.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          child: const Text('Renew'),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                }
                try {
                  await state.renewMasqueAccount();
                  AppToast.showSnackBar(
                    context,
                    const SnackBar(content: Text('MASQUE account updated')),
                  );
                } on StateError catch (e) {
                  AppToast.showSnackBar(
                    context,
                    SnackBar(content: Text(e.message)),
                  );
                }
              },
            ),
    );
  }
}

/// "1 fragment", "3 fragments", like the noises' subtitles.
class _V2raySettingsPage extends StatelessWidget {
  const _V2raySettingsPage();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
      children: [
        SettingsCard(
          children: [
            const IntPref(
              'device.connection.v2rayProxyPort',
              'Local Proxy Port',
              min: 1024,
              max: 65535,
              suffix: '',
              icon: Symbols.numbers_rounded,
              help: 'Local SOCKS/HTTP mixed-proxy listening port used by V2Ray. Default: 10880.',
            ),
            const TextPref(
              'device.connection.v2rayDomesticDns',
              'Domestic DNS',
              icon: Symbols.home_work_rounded,
              hint: '8.8.8.8 or tcp://1.1.1.1',
              help: 'DNS resolver used for domestic and direct-routed domains in V2Ray mode.',
              validator: validateSanctionDns,
            ),
            const TextPref(
              'device.connection.v2rayBootstrapDns',
              'Bootstrap DNS',
              icon: Symbols.public_rounded,
              hint: 'IP, tcp://IP or localhost',
              help: 'Bootstrap resolver used only to resolve a domain-based Remote DNS server before Xray can use it.',
              validator: validateLocalDns,
            ),
            ListTile(
              leading: const Icon(Symbols.view_week_rounded),
              title: const Text('TCP Fragmentation'),
              subtitle: Text(_fragmentSummary(state.profile.v2rayFragments)),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => _CompactSettingsTheme(
                    child: const FragmentsPage(section: 'v2ray.'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _fragmentSummary(List<Fragment> fragments) =>
    '${fragments.length} fragment${fragments.length == 1 ? '' : 's'}';

/// Which of the selected account's deployments (Workers or Pages) Worker mode connects to; the
/// VLESS settings below are its own. The account is picked in Cloudflare accounts.
class _DeploymentTile extends StatelessWidget {
  const _DeploymentTile();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final s = state.selected;
    if (s == null) {
      return const ListTile(
        leading: Icon(Symbols.deployed_code_rounded),
        title: Text('Type'),
        subtitle: Text('None. Add a Cloudflare account below.'),
      );
    }
    final key = AppState.deploymentKey(s.account, s.deployment);
    final deploying = state.isDeploying(s.account, s.deployment);
    final error = state.deployErrors[key];
    // Proxy IPs and the fallback website deploy right away; only a failure stays on screen.
    final status = deploying
        ? 'Deploying…'
        : s.deployment.pending
        ? 'Not deployed${error != null ? ': $error' : ' yet'}'
        : null;
    final all = s.account.deployments;
    return ListTile(
      leading: const Icon(Symbols.deployed_code_rounded),
      title: const Text('Type'),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: s.deployment.type.label),
            if (status != null)
              TextSpan(
                text: '\n$status',
                style: TextStyle(
                  color: deploying ? null : theme.colorScheme.error,
                ),
              ),
          ],
        ),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: deploying
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : s.deployment.pending
          ? IconButton(
              tooltip: 'Deploy again',
              icon: const Icon(Symbols.refresh_rounded),
              onPressed: () => state.redeploy(s.account, s.deployment.type),
            )
          : null,
      onTap: all.length < 2
          ? null
          : () async {
              final picked = await showDialog<WorkerType>(
                context: context,
                builder: (context) => SimpleDialog(
                  title: const Text('Type'),
                  children: [
                    RadioGroup<WorkerType>(
                      groupValue: s.deployment.type,
                      onChanged: (v) => Navigator.of(context).pop(v),
                      child: Column(
                        children: [
                          for (final d in all)
                            RadioListTile<WorkerType>(
                              value: d.type,
                              title: Text(d.type.label),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
              final d = picked == null ? null : s.account.deployment(picked);
              if (d != null) state.selectDeployment(s.account, d);
            },
    );
  }
}

/// Opens the Cloudflare accounts (like the WARP account tile in the WARP section).
class _CloudflareAccountsTile extends StatelessWidget {
  const _CloudflareAccountsTile();

  @override
  Widget build(BuildContext context) {
    final account = AppScope.of(context).selected?.account;
    return ListTile(
      leading: const Icon(Symbols.cloud_rounded),
      title: const Text('Cloudflare accounts'),
      subtitle: account == null
          ? null
          : Text(account.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Symbols.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _CompactSettingsTheme(child: const CfAccountsPage()),
        ),
      ),
    );
  }
}

/// The installed app's version (pubspec.yaml's); opens the cores' versions.
class _VersionTile extends StatelessWidget {
  const _VersionTile();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: VpnChannel.appInfo().then((i) => i.version).catchError((_) => ''),
      builder: (context, snapshot) => ListTile(
        leading: const Icon(Symbols.info_rounded, color: Color(0xFF3B82F6)),
        title: const Text('Version'),
        subtitle: Text(productVersionLabel((snapshot.data?.isNotEmpty ?? false) ? snapshot.data! : appVersion)),
        trailing: Builder(
          builder: (context) {
            final state = AppScope.of(context);
            final update = state.availableUpdate;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (update != null)
                  _UpdateAvailableButton(
                    onPressed: () =>
                        showUpdateAvailableDialog(context, state, update),
                  ),
                const Icon(
                  Symbols.chevron_right_rounded,
                  color: Color(0xFF3B82F6),
                ),
              ],
            );
          },
        ),
        onTap: () => _VersionNavigation.maybeOf(context)?.call(),
      ),
    );
  }
}

/// The core versions, in the order shown in About.
class _VersionsPage extends StatefulWidget {
  const _VersionsPage();
  @override
  State<_VersionsPage> createState() => _VersionsPageState();
}

class _VersionsPageState extends State<_VersionsPage> {
  // Created once: probing versions spawns core subprocesses, so it must
  // not re-run on every rebuild.
  late final _versions = VpnChannel.versions();

  static String _psiphon(String s) => s.replaceFirst(RegExp('^v'), '');
  static String _tor(String s) =>
      RegExp(r'Tor version (\S+?)\.?(\s|$)').firstMatch(s)?.group(1) ??
      s.split('\n').first;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _versions,
      builder: (context, snapshot) {
        final v = snapshot.data;
        String shown(String Function(String) format, String? raw) =>
            switch (raw) {
              null => snapshot.hasError ? 'Unknown' : '…',
              '' => 'Unknown',
              final r => format(r),
            };
        const modOrange = Color(0xFFF48120);
        return SettingsCard(
          children: [
            ListTile(
              leading: _sectionIconWidget('Xray Core', 24),
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Xray Core',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('NotDev Mod', style: TextStyle(color: modOrange)),
                ],
              ),
              subtitle: Text(shown((s) => s, v?.xray)),
            ),
            ListTile(
              leading: _sectionIconWidget('Aether Core', 24),
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Aether Core',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('NotDev Mod', style: TextStyle(color: modOrange)),
                ],
              ),
              subtitle: Text(shown((s) => s.split('\n').first, (v?.aether.isEmpty ?? true) ? '2.5.5' : v!.aether)),
            ),
            if (isFirefoxProduct)
              ListTile(
              leading: _sectionIconWidget('Firefox VPN', 24),
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Firefox VPN Core',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('NotDev Mod', style: TextStyle(color: modOrange)),
                ],
              ),
              subtitle: Text(shown((s) => s.split('\n').first, (v?.firefox.isEmpty ?? true) ? '2.0.24' : v!.firefox)),
            ),
            ListTile(
              leading: const Icon(
                Symbols.cloud_rounded,
                color: Color(0xFFF48120),
              ),
              title: const Text('Worker version'),
              subtitle: Text('v${CloudflareApi.workerVersion}'),
            ),
            ListTile(
              leading: Image.asset(
                'images/icon/Psiphon-Icon.png',
                width: 24,
                height: 24,
                fit: BoxFit.contain,
              ),
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Psiphon tunnel core',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('Mod', style: TextStyle(color: Colors.red.shade400)),
                ],
              ),
              subtitle: Text(shown(_psiphon, v?.psiphon)),
            ),
            ListTile(
              leading: _sectionIconWidget('Tor', 24),
              title: const Text('Tor Expert Bundle'),
              subtitle: Text(shown(_tor, v?.tor)),
            ),
          ],
        );
      },
    );
  }
}

class _UpdateAvailableButton extends StatelessWidget {
  final VoidCallback onPressed;
  const _UpdateAvailableButton({required this.onPressed});

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFF16A36A),
      foregroundColor: Colors.white,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 10),
    ),
    onPressed: onPressed,
    child: Text(
      isNarrowSettings(context) ? 'Update' : 'Update Available',
      style: const TextStyle(fontSize: 11),
    ),
  );
}

/// Checks GitHub for a newer release on request and starts the shared in-app update flow.
class _UpdateTile extends StatefulWidget {
  const _UpdateTile();

  @override
  State<_UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<_UpdateTile> {
  bool _checking = false;

  Future<void> _check() async {
    final state = AppScope.read(context);
    setState(() => _checking = true);
    try {
      final update = await state.checkForUpdate(manual: true);
      if (!mounted) return;
      if (update == null) {
        AppToast.showSnackBar(
          context,
          const SnackBar(
            content: Text("You're already on the latest version!"),
          ),
        );
      } else {
        await showUpdateAvailableDialog(context, state, update);
      }
    } on StateError catch (e) {
      AppToast.showSnackBar(context, SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Symbols.update_rounded, color: Color(0xFF0EA5E9)),
      title: const Text('Check for updates'),
      subtitle: const Text('Latest release on GitHub'),
      trailing: _checking
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      onTap: _checking ? null : _check,
    );
  }
}

/// Downloads the latest geo assets (geoip.dat, geosite.dat) on request.
class _GeoAssetsTile extends StatefulWidget {
  const _GeoAssetsTile();

  @override
  State<_GeoAssetsTile> createState() => _GeoAssetsTileState();
}

class _GeoAssetsTileState extends State<_GeoAssetsTile>
    with AutomaticKeepAliveClientMixin<_GeoAssetsTile> {
  bool _updating = false;

  // Settings uses a lazy ListView. Keep this tile (and its in-flight download)
  // alive while it is scrolled out of view.
  @override
  bool get wantKeepAlive => _updating;
  String? _downloadingFile;
  double? _progress;

  Future<void> _update() async {
    final state = AppScope.read(context);
    setState(() {
      _updating = true;
      _downloadingFile = null;
      _progress = null;
    });
    updateKeepAlive();
    try {
      await state.updateGeoAssets(
        onProgress: (file, received, total) {
          if (!mounted) return;
          setState(() {
            _downloadingFile = file;
            _progress = total != null && total > 0
                ? (received / total).clamp(0.0, 1.0).toDouble()
                : null;
          });
        },
      );
      AppToast.show(
        context,
        state.isConnected
            ? 'Geo files updated. Reconnect to use them.'
            : 'Geo files updated successfully',
      );
    } on StateError catch (e) {
      AppToast.show(context, e.message);
    } catch (e) {
      AppToast.show(context, 'Geo assets update failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _updating = false;
          _downloadingFile = null;
          _progress = null;
        });
        updateKeepAlive();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final progressLabel = _downloadingFile == null
        ? 'Preparing download...'
        : 'Downloading $_downloadingFile'
              '${_progress == null ? '' : ' · ${(_progress! * 100).round()}%'}';
    final appState = AppScope.of(context);
    final routing = appState.profile.routing;
    final updatedAt = appState.geoAssetsUpdatedAt;
    final sourceLabel = switch (routing.geoCountry) {
      'iran' => 'FDeghy',
      'china' => 'Loyalsoldier',
      'russia' => 'Loyalsoldier + RunetFreedom',
      _ => 'Geo source',
    };
    final countryLabel = RoutingPage.geoCountries[routing.geoCountry] ?? 'Iran';
    final updatedLabel = routing.geoFilesCountry != routing.geoCountry
        ? 'Please Update Geo Files'
        : updatedAt == null
        ? '$countryLabel · $sourceLabel'
        : 'Last updated: ${updatedAt.year.toString().padLeft(4, '0')}-'
              '${updatedAt.month.toString().padLeft(2, '0')}-'
              '${updatedAt.day.toString().padLeft(2, '0')} '
              '${updatedAt.hour.toString().padLeft(2, '0')}:'
              '${updatedAt.minute.toString().padLeft(2, '0')}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Symbols.update_rounded),
          title: const Text('Update Geo assets'),
          subtitle: Text(_updating ? progressLabel : updatedLabel),
          trailing: _updating
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _updating ? null : _update,
        ),
        if (_updating)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: LinearProgressIndicator(value: _progress),
          ),
      ],
    );
  }
}

/// Pretty JSON for display/copy.
String prettyJson(Object value) =>
    const JsonEncoder.withIndent('  ').convert(value);

/// Exports the profile (everything but the WARP account) as a JSON file: shared with an
/// app or saved to Downloads. Device settings and the worker are never included.
class _ExportSettingsTile extends StatelessWidget {
  /// Save to Downloads instead of opening the share sheet.
  final bool download;
  const _ExportSettingsTile({required this.download});

  Future<void> _export(BuildContext context) async {
    final state = AppScope.read(context);
    final name =
        'notdev-settings-${DateTime.now().toIso8601String().substring(0, 10)}.json';
    final content = state.exportSettingsFile();
    try {
      if (download) {
        final where = await VpnChannel.saveFile(name: name, content: content);
        if (where != null) {
          AppToast.showSnackBar(
            context,
            SnackBar(content: Text('Saved to $where')),
          );
        }
      } else {
        await VpnChannel.shareFile(
          name: name,
          content: content,
          title: 'Share settings',
        );
      }
    } on PlatformException catch (e) {
      AppToast.showSnackBar(
        context,
        SnackBar(content: Text("Couldn't export: ${e.message}")),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(download ? Symbols.download_rounded : Symbols.send_rounded),
    title: Text(download ? 'Export settings' : 'Share settings'),
    subtitle: Text(
      download
          ? 'Save settings file to Downloads'
          : 'Send settings file to other users',
    ),
    onTap: () => _export(context),
  );
}

/// Loads settings from a file made by "Share settings" or "Download settings".
class _ImportSettingsTile extends StatelessWidget {
  const _ImportSettingsTile();

  Future<void> _import(BuildContext context) async {
    final state = AppScope.read(context);
    final String? text;
    try {
      text = (await VpnChannel.pickFile())?.content;
    } on PlatformException catch (e) {
      AppToast.showSnackBar(
        context,
        SnackBar(content: Text("Couldn't read the file: ${e.message}")),
      );
      return;
    }
    if (text == null || !context.mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import settings?'),
        content: const Text(
          'Your settings are replaced with the ones in this file. '
          'Your WARP account, worker and this device\'s setup (per-app list, LAN sharing, theme…) stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      state.importSettingsFile(text);
      AppToast.showSnackBar(
        context,
        const SnackBar(content: Text('Settings imported')),
      );
    } on FormatException catch (e) {
      AppToast.showSnackBar(context, SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Symbols.upload_rounded),
    title: const Text('Import settings'),
    subtitle: const Text('Load settings from a file'),
    onTap: () => _import(context),
  );
}
