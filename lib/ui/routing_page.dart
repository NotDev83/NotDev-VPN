import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'app_toast.dart';
import 'prefs.dart';

class _RoutingSwitchPref extends StatelessWidget {
  const _RoutingSwitchPref(this.path, this.title, {this.subtitle});
  final String path;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final enabled = state.readBool(path);
    return ListTile(
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: CompactSwitchSlot(
        child: Transform.scale(
          scale: 0.5,
          alignment: Alignment.centerRight,
          child: Switch(
            value: enabled,
            activeTrackColor: const Color(0xFF16A34A),
            activeThumbColor: Colors.white,
            onChanged: (value) => state.write(path, value),
          ),
        ),
      ),
      onTap: () => state.write(path, !enabled),
    );
  }
}

class RoutingPageConfig {
  final String title;
  final String group;
  final Map<String, String> labels;
  final String domainHint;
  final String? ipHint;
  final String? help;

  const RoutingPageConfig({
    required this.title,
    required this.group,
    required this.labels,
    required this.domainHint,
    this.ipHint,
    this.help,
  });
}

class RoutingNavigationScope extends InheritedWidget {
  final ValueChanged<RoutingPageConfig> onOpen;

  const RoutingNavigationScope({
    super.key,
    required this.onOpen,
    required super.child,
  });

  static RoutingNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RoutingNavigationScope>();

  @override
  bool updateShouldNotify(RoutingNavigationScope oldWidget) =>
      onOpen != oldWidget.onOpen;
}

/// One routing group: its built-in presets (`routing.<group>.presets.<name>`), then its custom
/// domains (`routing.<group>.domains`) and, unless [ipHint] is null, IPs (`routing.<group>.ips`).
class RoutingPage extends StatelessWidget {
  final RoutingPageConfig config;

  const RoutingPage({super.key, required this.config});

  String get title => config.title;
  String get group => config.group;
  Map<String, String> get labels => config.labels;
  String get domainHint => config.domainHint;
  String? get ipHint => config.ipHint;
  String? get help => config.help;

  /// When the sanction rules apply (see XrayConfigBuilder._antiSanction).
  static const sanctionHelp =
      'These rules only apply to Serverless, WARP and MASQUE connections when Exit node is set to Default.';

  /// Direct connection, resolved with the local DNS.
  static const bypassLabels = {
    'bittorrent': 'BitTorrent',
  };

  static const geoCountries = {
    'iran': 'Iran',
    'china': 'China',
    'russia': 'Russia',
  };

  /// Direct connection, resolved with the anti-sanction DNS.
  static const sanctionBypassLabels = {
    'openAi': 'ChatGPT',
    'googleAi': 'Google AIs',
    'microsoft': 'Microsoft',
    'oracle': 'Oracle',
    'docker': 'Docker',
    'adobe': 'Adobe',
    'epicGames': 'Epic Games',
    'intel': 'Intel',
    'amd': 'AMD',
    'nvidia': 'Nvidia',
    'asus': 'Asus',
    'hp': 'HP',
    'lenovo': 'Lenovo',
  };

  static const blockLabels = {
    'ads': 'Ads',
    'porn': 'Porn',
    'malware': 'Malware',
    'phishing': 'Phishing',
    'cryptominers': 'Cryptominers',
    'quic': 'QUIC',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 1, bottom: 24),
        children: [
          if (help != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: Text(
                help!,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          if (group == 'bypass') ...[
            const SectionHeader('Country'),
            Builder(builder: (context) {
              final selected = AppScope.of(context).profile.routing.geoCountry;
              return SettingsCard(
                children: [
                  RadioGroup<String>(
                    groupValue: selected,
                    onChanged: (value) {
                      if (value == null || value == selected) return;
                      AppScope.read(context).write('routing.country', value);
                      AppToast.show(context, 'Please Update Geo Files');
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final entry in geoCountries.entries)
                          RadioListTile<String>(
                            value: entry.key,
                            title: Text(entry.value),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            }),
            const SectionHeader('Other rules'),
          ] else
            const SectionHeader('Presets'),
          SettingsCard(
            children: [
              for (final e in labels.entries)
                _RoutingSwitchPref(
                  'routing.$group.presets.${e.key}',
                  e.value,
                  subtitle: e.key == 'quic' ? 'VLESS always blocks UDP, this only applies to other protocols' : null,
                ),
            ],
          ),
          const SectionHeader('Manual'),
          SettingsCard(
            children: [
              ListPref('routing.$group.domains', 'Domains', hint: domainHint, itemValidator: validateDomain),
              if (ipHint != null)
                ListPref('routing.$group.ips', 'IPs or CIDRs', hint: ipHint, itemValidator: validateIpOrCidr),
            ],
          ),
        ],
    );
  }
}
