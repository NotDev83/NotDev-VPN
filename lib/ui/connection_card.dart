import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart' show GestureBinding, PointerDownEvent, PointerEvent;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

import '../models/settings.dart';
import '../product.dart';
import '../services/chain_proxy.dart';
import '../services/my_ip.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'chip_menu.dart';
import 'theme.dart';
import 'tv.dart';

/// The connection's settings, above the status card: its type and mode, and where traffic
/// leaves for the internet (the connection itself, the chain proxy, or Psiphon / Tor in a
/// chosen region).
class ConnectionCard extends StatefulWidget {
  final Widget Function(BuildContext context)? overlayHeaderBuilder;

  const ConnectionCard({super.key, this.overlayHeaderBuilder});

  @override
  State<ConnectionCard> createState() => ConnectionCardState();
}

class ConnectionCardState extends State<ConnectionCard> {
  final LayerLink _link = LayerLink();
  final _cardKey = GlobalKey();
  final _panelKey = GlobalKey();
  OverlayEntry? _panelEntry;
  FocusNode? _focusBeforePanel;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointerDown);
  }

  void _onGlobalPointerDown(PointerEvent event) {
    if (event is! PointerDownEvent || _panelEntry == null) return;
    bool inside(GlobalKey key) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return false;
      return (box.localToGlobal(Offset.zero) & box.size).contains(event.position);
    }
    if (!inside(_cardKey) && !inside(_panelKey)) collapse();
  }

  bool _backClose() {
    if (_panelEntry == null) return false;
    collapse();
    return true;
  }

  void collapse() {
    final entry = _panelEntry;
    if (entry == null) return;
    _panelEntry = null;
    TvBackHandlers.unregister(_backClose);
    entry.remove();
    // Remote Back/tap-outside: focus returns to the Connections card.
    if (TvMode.enabled) _focusBeforePanel?.requestFocus();
    if (mounted) setState(() {});
  }

  void _togglePanel() {
    if (_panelEntry != null) {
      collapse();
      return;
    }
    _focusBeforePanel = FocusManager.instance.primaryFocus;
    if (TvMode.enabled) TvBackHandlers.register(_backClose);
    _panelEntry = OverlayEntry(builder: (overlayContext) {
      final media = MediaQuery.of(overlayContext);
      final state = AppScope.of(overlayContext);
      final theme = Theme.of(overlayContext);
      final scheme = theme.colorScheme;
      final exit = state.exitNode;
      final isServerlessDns = state.mode == ConnectionMode.serverless &&
          state.serverlessMode == ServerlessMode.dns;
      final hasExitNode = state.mode != ConnectionMode.psiphon &&
          state.mode != ConnectionMode.tor &&
          state.mode != ConnectionMode.aether &&
          state.mode != ConnectionMode.v2ray &&
          !isServerlessDns;
      final nodes = switch (state.mode) {
        ConnectionMode.serverless => state.serverlessMode == ServerlessMode.domainFronting
            ? [
                ExitNode.worker,
                ExitNode.psiphon,
                if (firefoxAvailableOn(defaultTargetPlatform)) ExitNode.firefox,
              ]
            : [
                ExitNode.worker,
                ExitNode.psiphon,
                ExitNode.tor,
                if (firefoxAvailableOn(defaultTargetPlatform)) ExitNode.firefox,
              ],
        _ => [
            ExitNode.worker,
            if (state.usableChains.isNotEmpty) ExitNode.chain,
            if (firefoxAvailableOn(defaultTargetPlatform) &&
                state.mode != ConnectionMode.firefox &&
                state.mode != ConnectionMode.worker)
              ExitNode.firefox,
            ExitNode.psiphon,
            ExitNode.tor,
          ],
      };
      final chain = state.exitChain;
      return Stack(
        children: [
          if (widget.overlayHeaderBuilder != null)
            CompositedTransformFollower(
              link: _link,
              showWhenUnlinked: false,
              // Keep Apply above the selector panel so it remains directly clickable.
              offset: const Offset(0, -86),
              child: TapRegion(
                groupId: kConnectionMenuTapRegionGroup,
                child: SizedBox(
                  width: media.size.width,
                  child: widget.overlayHeaderBuilder!(overlayContext),
                ),
              ),
            ),
          CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            offset: const Offset(12, 68),
            child: KeyedSubtree(
              key: _panelKey,
              child: FocusScope(
              // On a TV, opening the panel moves the remote into it.
              autofocus: TvMode.enabled,
              child: TapRegion(
              groupId: kConnectionMenuTapRegionGroup,
              child: CardBorderStyleOverlay(
                style: state.device.sidePanelBorderStyle,
                glowColor: cardGlowColor(state.device.sidePanelGlowColor, scheme.primary),
                radius: kHeroRadius,
                strokeWidth: state.device.sidePanelBorderStyle == 'classic' ? 0.9 : 1.25,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kHeroRadius),
                  child: BackdropFilter(
                    enabled: state.device.settingsCardsGlass,
                    filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                    child: Material(
              elevation: 18,
              color: Color.lerp(scheme.surfaceContainer, Colors.black, 0.18)!.withValues(alpha: state.device.settingsCardsGlass ? 0.42 : 1),
              shape: roundedShape(kHeroRadius,
                side: BorderSide(
                  color: state.device.sidePanelBorderStyle == 'classic'
                      ? scheme.outlineVariant.withValues(alpha: 0.9)
                      : cardGlowColor(state.device.sidePanelGlowColor, scheme.primary).withValues(alpha: 0.96),
                  width: state.device.sidePanelBorderStyle == 'classic' ? 0.9 : 1.25,
                )),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: media.size.width - 24,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isDesktopCore ? 16 : 20,
                    10,
                    isDesktopCore ? 16 : 20,
                    12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Row(icon: Symbols.category_rounded, color: const Color(0xFF4F9BFF), label: 'Type',
                        selector: const _TypeSelector()),
                      if (state.mode == ConnectionMode.firefox)
                        const _Row(
                          icon: Symbols.location_on_rounded,
                          color: Color(0xFF62B878),
                          label: 'Region',
                          selector: _FirefoxRegionSelector(),
                        ),
                      if (state.showCoreSelector)
                        _Row(icon: Symbols.memory_rounded, color: const Color(0xFF9B7CFF), label: 'Core',
                          selector: ChipMenu(
                            values: CoreType.values, selected: state.core,
                            label: (core) => core.label, onSelected: state.setCore,
                            enabled: !state.isBusy)),
                      if (state.mode == ConnectionMode.v2ray && state.v2raySubscription != null)
                        _Row(
                          icon: Symbols.subscriptions_rounded,
                          leading: Image.asset(
                            'images/icon/V2ray-Icon.png',
                            width: 20,
                            height: 20,
                            fit: BoxFit.contain,
                          ),
                          color: const Color(0xFF36B7D8),
                          label: 'Subscription',
                          selector: ChipMenu<V2raySubscription>(
                            values: state.profile.v2raySubscriptions,
                            selected: state.v2raySubscription!,
                            label: (item) => item.name,
                            onSelected: state.setV2raySubscription,
                            enabled: !state.isBusy && state.profile.v2raySubscriptions.length > 1,
                          ),
                        ),
                      if (state.mode == ConnectionMode.v2ray && state.v2raySubscription?.configs.isNotEmpty == true)
                        _Row(
                          icon: Symbols.tune_rounded,
                          color: const Color(0xFF9B7CFF),
                          label: 'Config',
                          selector: ChipMenu<ChainProxy>(
                            values: state.v2raySubscription!.configs,
                            selected: state.v2rayConfig ?? state.v2raySubscription!.configs.first,
                            label: (item) => item.name,
                            subtitleBadges: (item) => ChainInfo.of(item.link)?.tags ?? const [],
                            onSelected: state.setV2rayConfig,
                            enabled: !state.isBusy && state.v2raySubscription!.configs.length > 1,
                          ),
                        ),
                      if (state.hasModeOption)
                        const _Row(icon: Symbols.tune_rounded, color: Color(0xFF26BFA5), label: 'Mode',
                          selector: _ModeSelector()),
                      if (hasExitNode)
                        _Row(icon: Symbols.exit_to_app_rounded, color: const Color(0xFFFFA34D), label: 'Exit Node',
                          selector: ChipMenu(
                            values: nodes, selected: exit,
                            label: (n) => switch (n) {
                              ExitNode.worker => 'Default',
                              ExitNode.chain => 'Chain proxy',
                              ExitNode.psiphon => 'Psiphon',
                              ExitNode.tor => 'Tor',
                              ExitNode.firefox => 'Firefox VPN',
                            },
                            badges: (n) => ConnectionCardState._transports(n, state.mode, chain: chain),
                            onSelected: state.setExitNode,
                            enabled: !state.isBusy && nodes.length > 1)),
                      if (!isServerlessDns && (exit == ExitNode.psiphon || exit == ExitNode.tor))
                        _Row(icon: Symbols.location_on_rounded, color: const Color(0xFF62B878), label: 'Region',
                          selector: ChipMenu(
                            values: ['', ...exitRegions.keys],
                            selected: state.device.exitRegion,
                            label: ConnectionCardState._regionLabel,
                            onSelected: state.setExitRegion,
                            enabled: !state.isBusy)),
                      if (!isServerlessDns && exit == ExitNode.firefox)
                        const _Row(
                          icon: Symbols.location_on_rounded,
                          color: Color(0xFF62B878),
                          label: 'Region',
                          selector: _FirefoxRegionSelector(),
                        ),
                      if (state.mode == ConnectionMode.ssh && state.usableChains.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 48, right: 4, bottom: 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              state.profile.chains.isEmpty
                                  ? 'Add a TCP-based chain proxy in Settings → Chain proxies to use it with SSH.'
                                  : 'SSH supports TCP chain proxies only. WireGuard and Hysteria2 use UDP and cannot be carried over SSH.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ),
                      if (exit == ExitNode.chain && chain != null)
                        _Row(icon: Symbols.link_rounded, color: const Color(0xFF36B7D8), label: 'Chain',
                          selector: ChipMenu(
                            values: state.usableChains, selected: chain,
                            label: (c) => c.name,
                            subtitleBadges: (c) => ChainInfo.of(c.link)?.tags ?? const [],
                            onSelected: state.setExitChain,
                            enabled: !state.isBusy && state.usableChains.length > 1)),
                    ],
                  ),
                ),
              ),
              ),
                    ),
                  ),
                ),
            ),
            ),
              ),
          ),
        ],
      );
    });
    Overlay.of(context, rootOverlay: true).insert(_panelEntry!);
    setState(() {});
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointerDown);
    _panelEntry?.remove();
    _panelEntry = null;
    super.dispose();
  }

  static List<String> _transports(
    ExitNode node,
    ConnectionMode mode, {
    required ChainProxy? chain,
  }) => switch (node) {
    ExitNode.worker => switch (mode) {
      ConnectionMode.worker || ConnectionMode.ssh => const ['TCP'],
      ConnectionMode.firefox => const ['TCP', 'UDP'],
      ConnectionMode.warp || ConnectionMode.masque || ConnectionMode.gool => const ['TCP', 'UDP'],
      _ => const [],
    },
    ExitNode.chain => chain == null ? const [] : ChainInfo.of(chain.link)?.carries ?? const [],
    ExitNode.psiphon => mode == ConnectionMode.ssh ? const ['TCP'] : const ['TCP', 'UDP'],
    ExitNode.tor => const ['TCP'],
    ExitNode.firefox => const ['TCP', 'UDP'],
  };

  static String _regionLabel(String code) => code.isEmpty
      ? 'Fastest'
      : '${countryFlag(code)} ${exitRegions[code] ?? code}';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return TapRegion(
      groupId: kConnectionMenuTapRegionGroup,
      consumeOutsideTaps: false,
      onTapOutside: (_) => collapse(),
      child: CompositedTransformTarget(
        link: _link,
        child: KeyedSubtree(
          key: _cardKey,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: CardBorderStyleOverlay(
            style: state.device.homeCardBorderStyle,
            glowColor: cardGlowColor(state.device.homeCardGlowColor, scheme.primary),
            radius: kHeroRadius,
            strokeWidth: 0.75,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(kHeroRadius),
              child: BackdropFilter(
                enabled: state.device.homeCardsGlass,
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Card(
                  margin: EdgeInsets.zero,
              shape: roundedShape(kHeroRadius,
                side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.75), width: 0.75)),
              color: scheme.surfaceContainer.withValues(alpha: state.device.homeCardsGlass ? 0.54 : 1),
              elevation: 0,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                mouseCursor: WidgetStateMouseCursor.clickable,
                onTap: _togglePanel,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  child: Row(
                    children: [
                      Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(color: const Color(0xFF0EA5E9).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12)),
                        child: const Icon(Symbols.wifi_tethering_rounded, color: Color(0xFF0EA5E9), size: 21),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Connections',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.normal)),
                          Text(defaultTargetPlatform == TargetPlatform.android ? 'Configure How to Connect' : 'Configure How to Connect and Routing Options',
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                        ],
                      )),
                      const SizedBox(width: 8),
                      Icon(_panelEntry == null ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_up_rounded,
                        color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
                  ),
                ),
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final Widget? leading;
  final String label;
  final Widget selector;
  final Color color;
  const _Row({
    required this.icon,
    this.leading,
    required this.label,
    required this.selector,
    this.color = Colors.white,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: isDesktopCore ? 42 : 48,
      child: Row(children: [
        leading ?? Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
        const SizedBox(width: 8),
        selector,
      ]),
    );
  }
}

/// Connection types. Every type except Serverless connects with a best-ping config.
class _TypeSelector extends StatelessWidget {
  const _TypeSelector();

  static String _protocol(ConnectionMode m) => switch (m) {
    ConnectionMode.worker => 'HTTPS',
    ConnectionMode.v2ray => 'V2Ray',
    ConnectionMode.warp => 'WireGuard',
    // CONNECT-IP over HTTP/2 or 3: HTTPS either way.
    ConnectionMode.masque => 'HTTPS',
    ConnectionMode.gool => 'WG over MASQUE',
    ConnectionMode.aether => 'MASQUE',
    ConnectionMode.firefox => 'Mozilla VPN',
    ConnectionMode.serverless => 'Direct',
    ConnectionMode.ssh => 'SSH',
    // Psiphon's tunnels are all SSH based, under various obfuscation layers.
    ConnectionMode.psiphon => 'SSH',
    ConnectionMode.tor => 'Onion',
  };

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ChipMenu(
      // Only what's installed (see AppState.availableModes).
      values: state.availableModes,
      selected: state.mode,
      label: (m) => m == ConnectionMode.worker ? 'Worker' : m.label,
      badges: (m) => m == ConnectionMode.worker
          ? const ['VLESS', 'HTTPS']
          : [_protocol(m)],
      onSelected: state.setMode,
      enabled: !state.isBusy,
    );
  }
}

/// Serverless: Packet or Domain Fronting. Tor: bridges. MASQUE: mode. Worker / WARP: variant.
class _ModeSelector extends StatelessWidget {
  const _ModeSelector();

  /// Domain Fronting needs its CA installed: until it exists, choosing it asks first.
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.mode == ConnectionMode.masque && state.core == CoreType.aether) {
      return ChipMenu<bool>(
        values: const [false, true],
        selected: state.device.aetherMasqueFragment,
        label: (fragment) => fragment ? 'Fragment' : 'Normal',
        onSelected: state.setAetherMasqueFragment,
        enabled: !state.isBusy,
      );
    }
    if (state.mode == ConnectionMode.masque) {
      return ChipMenu(
        values: MasqueVariant.values,
        selected: state.masqueVariant,
        label: (v) => v.label(state.profile.masque.transport == 'h3'),
        onSelected: state.setMasqueVariant,
        enabled: !state.isBusy,
      );
    }
    if (state.mode == ConnectionMode.tor) {
      // Direct, Tor's built-in bridges of a transport, or the custom bridges from Settings → Tor.
      return ChipMenu(
        values: torBridges.keys.toList(),
        selected: state.device.torBridge,
        label: (v) {
          final count = state.profile.tor.bridges.length;
          return v == 'custom' && count > 0
              ? 'Custom bridges ($count)'
              : torBridges[v] ?? v;
        },
        onSelected: state.setTorBridge,
        enabled: !state.isBusy,
      );
    }
    if (state.mode == ConnectionMode.v2ray) {
      return ChipMenu<String>(
        values: const ['normal', 'fragment'],
        selected: state.device.v2rayMode,
        label: (mode) => mode == 'fragment' ? 'Fragment' : 'Normal',
        onSelected: state.setV2rayMode,
        enabled: !state.isBusy,
      );
    }
    if (state.mode == ConnectionMode.serverless) {
      return ChipMenu(
        values: ServerlessMode.values,
        selected: state.serverlessMode,
        label: (v) => v.label,
        onSelected: state.setServerlessMode,
        enabled: !state.isBusy,
      );
    }
    return ChipMenu(
      // Browser Dialer is supported on Windows for Proxy and System Proxy.
      // TUN remains intentionally unsupported for Browser Dialer.
      values: ConnectionVariant.of(state.mode)
          .where(
            (v) =>
                isWindowsDesktop ||
                (v != ConnectionVariant.spoof &&
                    v != ConnectionVariant.browserDialer),
          )
          .toList(),
      selected: state.variant,
      label: (v) => v.label(state.mode),
      onSelected: state.setVariant,
      enabled: !state.isBusy,
    );
  }
}

class _FirefoxRegionSelector extends StatefulWidget {
  const _FirefoxRegionSelector();

  @override
  State<_FirefoxRegionSelector> createState() => _FirefoxRegionSelectorState();
}

class _FirefoxRegionSelectorState extends State<_FirefoxRegionSelector> {
  List<Map<String, dynamic>> _locations = [];
  String _selected = 'fastest';
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        VpnChannel.firefoxCommand('locations'),
        VpnChannel.firefoxCommand('settings'),
      ]);
      final raw = results.first['locations'];
      final config = results.last['config'] is Map
          ? Map<String, dynamic>.from(results.last['config'] as Map)
          : <String, dynamic>{};
      final proxy = config['proxy'] is Map
          ? Map<String, dynamic>.from(config['proxy'] as Map)
          : <String, dynamic>{};
      final selected = (proxy['country']?.toString() ?? 'fastest').toLowerCase();
      final locations = raw is List
          ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e))
              .where((e) => (e['code']?.toString().length ?? 0) == 2)
              .toList()
          : <Map<String, dynamic>>[];
      locations.sort((a, b) => (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? ''));
      if (!mounted) return;
      setState(() {
        _locations = locations;
        _selected = selected == 'fastest' || locations.any((e) => e['code'].toString().toLowerCase() == selected)
            ? selected : 'fastest';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _select(String value) async {
    if (_saving) return;
    final appState = AppScope.read(context);
    setState(() => _saving = true);
    try {
      final changed = _selected != value;
      await VpnChannel.firefoxCommand('setLocation', data: {
        'country': value == 'fastest' ? 'fastest' : value.toUpperCase(),
      });
      if (changed) appState.markFirefoxRegionChanged();
      if (mounted) setState(() => _selected = value);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    String regionLabel(String value) {
      if (value == 'fastest') return 'Fastest';
      for (final location in _locations) {
        final code = location['code'].toString().toUpperCase();
        if (code.toLowerCase() == value) {
          return '${countryFlag(code)} ${location['name']?.toString() ?? code}';
        }
      }
      final code = value.toUpperCase();
      return '${countryFlag(code)} $code';
    }

    return ChipMenu<String>(
      values: [
        'fastest',
        ..._locations.map((location) => location['code'].toString().toLowerCase()),
      ],
      selected: _selected,
      label: regionLabel,
      onSelected: _select,
      enabled: !_loading && !_saving && !app.isBusy,
      width: 170,
    );
  }
}
