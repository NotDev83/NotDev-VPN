import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../state/app_state.dart';
import 'chip_menu.dart';
import 'theme.dart';

typedef Validator = String? Function(String value);
typedef ListValidator = String? Function(List<String> values);

const _customChoicePref = '__notdev_custom_choice__';

/// Phone-width layout gate. Windows (>= 600 logical px) keeps its layout
/// byte-for-byte; only narrower widths get the stacked/tighter variants.
bool isNarrowSettings(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 600;

bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

/// A scaled-down [Switch] still reserves its full unscaled width in layout,
/// squeezing the tile title on phones. On narrow widths reserve only the
/// painted width; the tile's own onTap still toggles it.
class CompactSwitchSlot extends StatelessWidget {
  final Widget child;

  /// Which edge the painted switch hugs; match the Transform.scale alignment.
  final Alignment alignment;
  const CompactSwitchSlot({
    required this.child,
    this.alignment = Alignment.centerRight,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (!isNarrowSettings(context)) return child;
    // Finite height too: an unbounded-height OverflowBox inside a ListView
    // throws 'infinite size' and red-screens the whole settings page.
    return SizedBox(
      width: 32,
      height: 32,
      child: OverflowBox(
        maxWidth: 64,
        maxHeight: 64,
        alignment: alignment,
        child: child,
      ),
    );
  }
}

// Setting widgets take a path into the settings: "vless.enableTcpFastOpen" (profile)
// or "device.mtu" (this device), read and written through AppState.read/write.

// region validators

final _domainRegex = RegExp(
  r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
  caseSensitive: false,
);

bool isDomain(String v) => _domainRegex.hasMatch(v);

// The app sends the proxy login as "user:pass@" in Dart's proxy string, so ':' can't be in
// the username and neither field can contain ';' (the list separator) or outer spaces.
String? validateProxyUsername(String v) {
  if (v.contains(':') || v.contains(';')) return "Can't contain : or ;";
  if (v.trim() != v) return "Can't start or end with a space";
  return null;
}

String? validateProxyPassword(String v) {
  if (v.contains(';')) return "Can't contain ;";
  if (v.trim() != v) return "Can't start or end with a space";
  return null;
}

// IPv6 is written as Xray reads it: bare where there's no port (clean IPs, CDN addresses,
// routing rules, DNS), in brackets where there can be one (WARP endpoints, proxy IPs).

/// A bare IPv4 or IPv6 address (no brackets).
bool isIp(String v) => InternetAddress.tryParse(v) != null;

class CustomDnsAddress {
  final String protocol;
  final String host;
  final String path;

  const CustomDnsAddress({
    required this.protocol,
    required this.host,
    this.path = '',
  });

  String get dnsType => switch (protocol) {
    'https' => 'doh',
    'quic' => 'doq',
    _ => protocol,
  };
}

/// Parses the supported custom DNS forms: bare IP (UDP), tcp://IP,
/// https://domain-or-IP/any-path, and quic://domain-or-IP. Explicit ports,
/// credentials, queries, fragments, and paths on non-DoH schemes are rejected.
CustomDnsAddress? parseCustomDnsAddress(String value) {
  final input = value.trim();
  if (input.isEmpty) return null;
  if (isIp(input)) return CustomDnsAddress(protocol: 'udp', host: input);

  final uri = Uri.tryParse(input);
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty || uri.hasPort) {
    return null;
  }
  final protocol = uri.scheme.toLowerCase();
  if (!const {'tcp', 'https', 'quic'}.contains(protocol) ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (!isDomain(uri.host) && !isIp(uri.host))) {
    return null;
  }

  if (protocol == 'tcp') {
    if (!isIp(uri.host) || uri.path.isNotEmpty) return null;
  } else if (protocol == 'quic' && uri.path.isNotEmpty) {
    return null;
  }

  return CustomDnsAddress(
    protocol: protocol,
    host: uri.host,
    path: protocol == 'https' ? uri.path : '',
  );
}

String? validateCustomDnsAddress(String value) =>
    parseCustomDnsAddress(value) == null
    ? 'Use an IP, tcp://IP, https://host/path, or quic://host.'
    : null;

bool isCidr(String v) {
  final parts = v.split('/');
  if (parts.length != 2) return false;
  final bits = int.tryParse(parts[1]);
  final addr = InternetAddress.tryParse(parts[0]);
  if (addr == null || bits == null) return false;
  return bits >= 0 &&
      bits <= (addr.type == InternetAddressType.IPv4 ? 32 : 128);
}

String? validateHost(String v) =>
    isDomain(v) || isIp(v) ? null : 'Enter a domain or IP';

/// Domain name used in routing rules.
String? validateDomain(String v) => isDomain(v) ? null : 'Enter a domain';

String? validateNat64Prefix(String value) {
  final parts = value.trim().split('/');
  if (parts.length > 2) return 'Enter one IPv6 NAT64 prefix with /96.';
  final address = InternetAddress.tryParse(parts.first.trim());
  final length = parts.length == 1 ? '96' : parts[1].trim();
  if (address?.type != InternetAddressType.IPv6 || length != '96') {
    return 'Enter an IPv6 NAT64 /96 prefix, e.g. 2a00:1098:2b::/96';
  }
  return null;
}

/// A standard DoH URL (BPB's validateDoH): https, with a path ending in /dns-query.
bool _isDoh(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    uri.path.endsWith('/dns-query') &&
    !uri.hasQuery &&
    !uri.hasFragment;

/// A DNS server URL with one of [schemes]: a standard DoH (https), or tcp:// / quic:// with no
/// path; the host a domain or IP (IPv6 in brackets), with an optional port.
bool _isDnsUrl(String v, Set<String> schemes) {
  final uri = Uri.tryParse(v);
  if (uri == null || !schemes.contains(uri.scheme) || uri.host.isEmpty) {
    return false;
  }
  if (!isDomain(uri.host) && !isIp(uri.host)) return false;
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) return false;
  return uri.scheme == 'https'
      ? _isDoh(uri)
      : uri.path.isEmpty || uri.path == '/';
}

/// A plain IPv4 or IPv6 address (no port, no brackets).
/// Local DNS: "localhost" (the system resolver), an IP (UDP DNS) or tcp://IP, with an optional
/// port (BPB's validateLocalDNS plus TCP; IPs only, so it never needs DNS itself).
String? validateLocalDns(String v) =>
    v == 'localhost' ||
        isIp(v) ||
        _isDnsUrl(v, const {'tcp'}) && isIp(Uri.parse(v).host)
    ? null
    : 'Use an IP, tcp://IP or localhost';

/// ECH DNS (BPB's validateEchDNS, IPv6 allowed too): an IP (IPv4 or bare IPv6), or exactly
/// https://IP/dns-query or https://[IPv6]/dns-query.
String? validateEchDns(String v) {
  if (isIp(v)) return null;
  final uri = Uri.tryParse(v);
  final isDoh =
      _isDoh(uri) &&
      uri!.path == '/dns-query' &&
      !uri.hasPort &&
      isIp(uri.host);
  return isDoh ? null : 'Use an IP or a DoH like https://IP/dns-query';
}

String? validateIp(String v) => InternetAddress.tryParse(v) != null
    ? null
    : 'Enter an IP address, e.g. 8.8.8.8';

/// Routing rules' IPs (BPB: isIPv4CIDR / isIPv6CIDR): an IP, or a CIDR range.
String? validateIpOrCidr(String v) =>
    isIp(v) || isCidr(v) ? null : 'Enter an IP or CIDR';

String? validateBridge(String v) => TorSettings.isBridge(v)
    ? null
    : 'Not a ${TorSettings.transports.join(' / ')} bridge line';

/// host, host:port, [IPv6] or [IPv6]:port (proxy IPs); with [requirePort] only the forms with a
/// port (WARP endpoints, upstream proxy). IPv6 always in brackets here.
String? validateHostPort(String v, {bool requirePort = false}) {
  final match = RegExp(r'^(?:\[([^\]]+)\]|([^:\[\]]+))(?::(\d{1,5}))?$')
      .firstMatch(v);
  final usage = requirePort
      ? 'Use domain:port, IPv4:port, or [IPv6]:port'
      : 'Use a domain, IPv4 or [IPv6] with or without :port';
  if (match == null) return usage;
  final port = match.group(3);
  if (port == null && requirePort) return usage;
  if (port != null && (int.parse(port) < 1 || int.parse(port) > 65535)) {
    return 'Invalid port';
  }
  final ipv6 = match.group(1);
  if (ipv6 != null) {
    return InternetAddress.tryParse(ipv6)?.type == InternetAddressType.IPv6
        ? null
        : 'Invalid IPv6 address';
  }
  final host = match.group(2)!;
  return isDomain(host) ||
          InternetAddress.tryParse(host)?.type == InternetAddressType.IPv4
      ? null
      : 'Enter a domain or IP';
}

/// WARP endpoints and the upstream proxy: the port is required.
String? validateEndpoint(String v) => validateHostPort(v, requirePort: true);

String? validateCleanIps(List<String> values) =>
    values.any(
      (v) => InternetAddress.tryParse(v)?.type == InternetAddressType.IPv4,
    )
    ? null
    : 'Add at least one IPv4 address';

String? validateIpv4Endpoints(List<String> values) {
  final count = values
      .where((v) {
        if (validateEndpoint(v) != null) return false;
        final host = v.substring(0, v.lastIndexOf(':'));
        return InternetAddress.tryParse(host)?.type == InternetAddressType.IPv4;
      })
      .toSet()
      .length;
  return count >= 2 ? null : 'Add at least two IPv4 endpoints';
}

// DNS validators follow BPB panel's (src/settings/validators.ts); IPv6 bare, as everywhere
// without a port.

/// Cloudflare's DNS: a worker can't reach Cloudflare's own addresses (BPB's list).
const _cloudflareDns = {
  '1.1.1.1', '1.0.0.1', '1.1.1.2', '1.0.0.2', '1.1.1.3', '1.0.0.3', //
  '2606:4700:4700::1111', '2606:4700:4700::1001', '2606:4700:4700::1112', //
  '2606:4700:4700::1002', '2606:4700:4700::1113', '2606:4700:4700::1003', //
  'one.one.one.one',
  '1dot1dot1dot1',
  'cloudflare-dns.com',
  'family.cloudflare-dns.com', //
  'security.cloudflare-dns.com',
};

/// VLESS remote DNS (BPB's validateRemoteDNS, stricter, and without DoT, which Xray's DNS
/// doesn't have): https://host/dns-query or tcp://host, the host a domain or IP (IPv6 in
/// brackets), with an optional port; through the worker, so not Cloudflare's.
String? validateRemoteDns(String v) {
  final uri = Uri.tryParse(v);
  if (uri == null || uri.scheme.isEmpty || uri.host.isEmpty) {
    return 'Invalid DoH, Please enter a valid URL.';
  }
  if (!const {'tcp', 'https'}.contains(uri.scheme)) {
    return 'It can be only TCP or DoH servers.';
  }
  if (!isDomain(uri.host) && !isIp(uri.host)) {
    return 'The host should be a domain or IP.';
  }
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    return 'Use https://host/dns-query or tcp://host.';
  }
  if (uri.scheme == 'https' && !_isDoh(uri)) {
    return 'DoH should be like https://dns.example/dns-query';
  }
  if (uri.scheme != 'https' && uri.path.isNotEmpty && uri.path != '/') {
    return 'Use tcp://host, without a path.';
  }
  if (_cloudflareDns.contains(uri.host)) {
    return 'Cloudflare DNS is not allowed for workers. Please use other public DNS servers like Google, Adguard...';
  }
  return null;
}

/// Anti-sanction DNS (used directly): an IP (UDP DNS), tcp://host, quic://host (DoQ) or a
/// standard DoH (https://host/…/dns-query).
String? validateSanctionDns(String v) =>
    isIp(v) || _isDnsUrl(v, const {'https', 'tcp', 'quic'})
    ? null
    : 'Use an IP, tcp://host, quic://host or https://host/dns-query';

/// WARP / MASQUE remote DNS (through the tunnel): an IP (UDP DNS), tcp://host or a standard DoH.
/// No QUIC: Xray only has DoQ in local mode, which wouldn't go through the tunnel.
String? validateTunnelDns(String v) =>
    isIp(v) || _isDnsUrl(v, const {'https', 'tcp'})
    ? null
    : 'Use an IP, tcp://host or https://host/dns-query';

String? validateHttpsUrl(String v) {
  final uri = Uri.tryParse(v);
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
      ? null
      : 'Enter an https URL';
}

String? validateHttpUrlTemplate(String v) {
  final candidate = v.trim().replaceAll('{ip}', '192.0.2.1');
  final uri = Uri.tryParse(candidate);
  return uri != null &&
          const {'http', 'https'}.contains(uri.scheme.toLowerCase()) &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? null
      : 'Enter a valid HTTP(S) URL; use {ip} for a specific address.';
}

// endregion

/// A min–max style field pair: side by side with a dash on wide layouts,
/// stacked full-width on phones so labels never squeeze or break mid-word.
class StackedFieldPair extends StatelessWidget {
  final Widget first;
  final Widget second;

  /// Optional trailing action (e.g. remove), kept beside [second] when stacked.
  final Widget? trailing;
  const StackedFieldPair({
    required this.first,
    required this.second,
    this.trailing,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (!isNarrowSettings(context)) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const Padding(
            padding: EdgeInsets.fromLTRB(kRangeDashGap, 16, kRangeDashGap, 0),
            child: Text('–'),
          ),
          Expanded(child: second),
          ?trailing,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        first,
        const SizedBox(height: 12),
        if (trailing == null)
          second
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: second),
              trailing!,
            ],
          ),
      ],
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? leading;
  const SectionHeader(this.title, {this.leading, super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final narrow = isNarrowSettings(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(narrow ? 20 : 28, 20, 20, 8),
      child: Row(
        mainAxisSize: narrow ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (leading != null) ...[
            SizedBox(width: 24, height: 24, child: leading),
            const SizedBox(width: 8),
          ],
          // Flexible on phones so a long header wraps instead of overflowing.
          if (narrow)
            Flexible(
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.normal,
                ),
              ),
            )
          else
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.normal,
              ),
            ),
        ],
      ),
    );
  }
}

/// Groups a section's fields in a card, with dividers between them.
class SettingsCard extends StatelessWidget {
  final List<Widget> children;
  final bool firefoxMetrics;
  final Color? backgroundColor;
  const SettingsCard({
    required this.children,
    this.firefoxMetrics = false,
    this.backgroundColor,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final device =
        context
            .dependOnInheritedWidgetOfExactType<AppScope>()
            ?.notifier
            ?.device ??
        const DeviceSettings();
    final borderStyle = device.settingsCardBorderStyle;
    final borderColor = cardGlowColor(
      device.settingsCardGlowColor,
      scheme.primary,
    );
    final narrow = isNarrowSettings(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 12),
      child: CardBorderStyleOverlay(
        style: borderStyle,
        glowColor: borderColor,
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
          color:
              backgroundColor ??
              scheme.surfaceContainer.withValues(
                alpha: device.settingsCardsGlass ? 0.58 : 0.80,
              ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 16),
            child: ListTileTheme.merge(
              contentPadding: EdgeInsets.symmetric(
                horizontal: firefoxMetrics
                    ? 0
                    : narrow
                    ? 4
                    : (Platform.isWindows ? 8 : 10),
                vertical: firefoxMetrics ? 14 : (Platform.isWindows ? 4 : 10),
              ),
              minTileHeight: firefoxMetrics
                  ? 68
                  : (Platform.isWindows ? 44 : 0),
              minVerticalPadding: firefoxMetrics
                  ? 14
                  : (Platform.isWindows ? 4 : 10),
              child: IconTheme.merge(
                data: IconThemeData(size: firefoxMetrics ? 22 : null),
                child: Column(
                  children: [
                    for (final (index, child) in children.indexed) ...[
                      child,
                      if (index < children.length - 1)
                        Divider(
                          height: 1,
                          thickness: 0.75,
                          color: borderStyle == 'classic'
                              ? scheme.outlineVariant.withValues(alpha: 0.75)
                              : borderColor.withValues(alpha: 0.30),
                          indent: 16,
                          endIndent: 16,
                        ),
                    ],
                  ],
                ),
              ),
              titleTextStyle: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
      ),
    );
  }
}

Widget? _leading(IconData? icon, [Color? color]) =>
    icon == null ? null : Icon(icon, color: color);

class SwitchPref extends StatelessWidget {
  final String path;
  final String title;
  final String? subtitle;
  final IconData? icon;
  const SwitchPref(
    this.path,
    this.title, {
    this.subtitle,
    this.icon,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final enabled = state.readBool(path);
    return ListTile(
      leading: _leading(icon),
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: _isAndroid ? 1 : null,
              overflow: _isAndroid ? TextOverflow.ellipsis : null,
            ),
      trailing: CompactSwitchSlot(
        child: Transform.scale(
          scale: 0.42,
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

class TextPref extends StatelessWidget {
  final String path;
  final String title;
  final String? hint;
  final String? help;
  final Validator? validator;
  final bool allowEmpty;
  final bool multiline;
  final IconData? icon;
  final Color? iconColor;

  /// Shows dots instead of the value (passwords).
  final bool secret;

  const TextPref(
    this.path,
    this.title, {
    this.hint,
    this.help,
    this.validator,
    this.allowEmpty = false,
    this.multiline = false,
    this.icon,
    this.iconColor,
    this.secret = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final value = state.readString(path);
    final shown = secret ? '•' * value.length.clamp(0, 12) : value;
    return ListTile(
      leading: _leading(icon, iconColor),
      title: Text(title),
      subtitle: Text(
        value.isEmpty ? 'Not set' : shown,
        maxLines: _isAndroid ? 1 : 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () async {
        final result = await showTextInputDialog(
          context,
          title: title,
          initial: value,
          hint: hint,
          help: help,
          multiline: multiline,
          secret: secret,
          validator: (v) {
            if (v.isEmpty) return allowEmpty ? null : 'Required';
            return validator?.call(v);
          },
        );
        if (result != null) state.write(path, result);
      },
    );
  }
}

class IntPref extends StatelessWidget {
  final String path;
  final String title;
  final int min;
  final int max;
  final String suffix;
  final IconData? icon;

  /// Shown under the field in the edit dialog, like [TextPref.help].
  final String? help;
  const IntPref(
    this.path,
    this.title, {
    this.min = 0,
    this.max = 1 << 30,
    this.suffix = '',
    this.icon,
    this.help,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final value = state.readInt(path);
    return ListTile(
      leading: _leading(icon),
      title: Text(title),
      subtitle: Text('$value$suffix', maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () async {
        final result = await showTextInputDialog(
          context,
          title: title,
          initial: '$value',
          help: help,
          number: true,
          validator: (v) {
            final n = int.tryParse(v);
            if (n == null || n < min || n > max) {
              return 'Enter a number between $min and $max';
            }
            return null;
          },
        );
        if (result != null) state.write(path, int.parse(result));
      },
    );
  }
}

/// A dialog row with an explicit hand cursor and persistent selected / hover feedback.
class HoverableDialogOption extends StatefulWidget {
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  const HoverableDialogOption({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  @override
  State<HoverableDialogOption> createState() => HoverableDialogOptionState();
}

class HoverableDialogOptionState extends State<HoverableDialogOption> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = widget.selected
        ? scheme.primary.withValues(alpha: _hovered ? 0.22 : 0.14)
        : _hovered
        ? scheme.primary.withValues(alpha: 0.11)
        : Colors.transparent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(8),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            padding: EdgeInsets.symmetric(
              horizontal: isNarrowSettings(context) ? 16 : 20,
              vertical: 7,
            ),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(8),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A compact settings picker using the same SimpleDialogOption layout as
/// the Firefox TLS ClientHello fragmentation selector.
class CompactDialogDropdown<T> extends StatelessWidget {
  final T value;
  final List<T> values;
  final String Function(T value) labelBuilder;
  final ValueChanged<T> onChanged;
  final InputDecoration decoration;
  final bool enabled;
  final Widget Function(BuildContext context, T value)? optionBuilder;
  final Widget Function(BuildContext context, T value)? selectedBuilder;

  const CompactDialogDropdown({
    super.key,
    required this.value,
    required this.values,
    required this.labelBuilder,
    required this.onChanged,
    required this.decoration,
    this.enabled = true,
    this.optionBuilder,
    this.selectedBuilder,
  });

  Future<void> _showOptions(BuildContext context) async {
    if (!enabled) return;
    final selected = await showDialog<T>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        insetPadding: isNarrowSettings(dialogContext)
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
            : null,
        title: Text(decoration.labelText ?? 'Select'),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final option in values)
            HoverableDialogOption(
              selected: option == value,
              onTap: () => Navigator.of(dialogContext).pop(option),
              child: Row(
                children: [
                  Expanded(
                    child:
                        optionBuilder?.call(dialogContext, option) ??
                        Text(
                          labelBuilder(option),
                          style: Theme.of(dialogContext).textTheme.bodyMedium
                              ?.copyWith(fontSize: 12.5),
                        ),
                  ),
                  if (option == value)
                    const Icon(
                      Icons.check_rounded,
                      color: Color(0xFF16A36A),
                      size: 18,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    if (selected != null && selected != value) onChanged(selected);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: InkWell(
        onTap: enabled ? () => _showOptions(context) : null,
        child: InputDecorator(
          decoration: decoration.copyWith(enabled: enabled),
          isEmpty: false,
          child: Row(
            children: [
              Expanded(
                child:
                    selectedBuilder?.call(context, value) ??
                    Text(
                      labelBuilder(value),
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
              ),
              Icon(
                Icons.arrow_drop_down,
                color: enabled
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.disabledColor,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChoicePref extends StatelessWidget {
  final String path;
  final String title;
  final Map<String, String> options;
  final void Function(AppState state, String value)? onSelected;
  final IconData? icon;
  final Color? iconColor;
  final bool allowCustom;
  final String? customHint;
  final String? customHelp;
  final Validator? customValidator;
  final bool preserveCustomCase;
  final bool showOptionValue;
  final List<String> Function(String value)? badges;

  const ChoicePref(
    this.path,
    this.title,
    this.options, {
    this.onSelected,
    this.icon,
    this.iconColor,
    this.allowCustom = false,
    this.customHint,
    this.customHelp,
    this.customValidator,
    this.preserveCustomCase = false,
    this.showOptionValue = false,
    this.badges,
    super.key,
  });

  Widget _labelled(BuildContext context, String value, Widget label) {
    final tags = badges?.call(value) ?? const <String>[];
    if (tags.isEmpty) return label;
    if (isNarrowSettings(context)) {
      // Badges under the label instead of squeezing it into broken words.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          label,
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [for (final tag in tags) ChipMenu.badge(context, tag)],
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: label),
        for (final (i, tag) in tags.indexed) ...[
          SizedBox(width: i == 0 ? 8 : 4),
          ChipMenu.badge(context, tag),
        ],
      ],
    );
  }

  void _save(AppState state, String value) {
    if (onSelected != null) {
      onSelected!(state, value);
    } else {
      state.write(path, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final value = state.readString(path);
    return ListTile(
      leading: _leading(icon, iconColor),
      title: Text(title),
      subtitle: showOptionValue && options.containsKey(value)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _labelled(context, value, Text(options[value]!)),
                Text(
                  value,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: _isAndroid ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            )
          : _labelled(context, value, Text(options[value] ?? value)),
      onTap: () async {
        final result = await showDialog<String>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            insetPadding: isNarrowSettings(dialogContext)
                ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
                : null,
            title: Text(title),
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final e in options.entries)
                HoverableDialogOption(
                  selected: value == e.key,
                  onTap: () => Navigator.of(dialogContext).pop(e.key),
                  child: Row(
                    children: [
                      Expanded(
                        child: showOptionValue
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _labelled(
                                    context,
                                    e.key,
                                    Text(
                                      e.value,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(fontSize: 12.5),
                                    ),
                                  ),
                                  Text(
                                    e.key,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              )
                            : _labelled(
                                context,
                                e.key,
                                Text(
                                  e.value,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(fontSize: 12.5),
                                ),
                              ),
                      ),
                      if (value == e.key)
                        const Icon(
                          Icons.check_rounded,
                          color: Color(0xFF16A36A),
                          size: 18,
                        ),
                    ],
                  ),
                ),
              if (allowCustom)
                for (final customValue in <String>{
                  ...?state.device.customChoiceValues[path],
                  if (!options.containsKey(value)) value,
                }.where((v) => !options.containsKey(v)))
                  HoverableDialogOption(
                    selected: value == customValue,
                    onTap: () => Navigator.of(dialogContext).pop(customValue),
                    child: Row(
                      children: [
                        Expanded(child: Text(customValue, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 12.5))),
                        if (value == customValue)
                          const Icon(Icons.check_rounded, color: Color(0xFF16A36A), size: 18),
                      ],
                    ),
                  ),
              if (allowCustom)
                HoverableDialogOption(
                  selected: !options.containsKey(value),
                  onTap: () =>
                      Navigator.of(dialogContext).pop(_customChoicePref),
                  child: const Row(
                    children: [
                      Icon(Icons.edit_rounded, size: 18),
                      SizedBox(width: 12),
                      Expanded(child: Text('Enter custom value…')),
                    ],
                  ),
                ),
            ],
          ),
        );
        if (!context.mounted || result == null || result == value) return;
        if (result == _customChoicePref) {
          final custom = await showTextInputDialog(
            context,
            title: 'Custom $title',
            initial: options.containsKey(value) ? '' : value,
            hint: customHint,
            help: customHelp,
            validator: customValidator,
          );
          if (!context.mounted || custom == null || custom.trim().isEmpty) {
            return;
          }
          final normalized =
              preserveCustomCase ? custom.trim() : custom.trim().toLowerCase();
          final history = <String, List<String>>{
            for (final e in state.device.customChoiceValues.entries)
              e.key: [...e.value],
          };
          final list = history.putIfAbsent(path, () => []);
          list.remove(normalized);
          list.insert(0, normalized);
          if (list.length > 20) list.removeRange(20, list.length);
          state.write('device.customChoiceValues', history);
          _save(state, normalized);
          return;
        }
        _save(state, result);
      },
    );
  }
}

class MultiIntPref extends StatelessWidget {
  final String path;
  final String title;
  final List<int> options;
  final IconData? icon;
  const MultiIntPref(
    this.path,
    this.title,
    this.options, {
    this.icon,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final selected = (state.read(path) as List? ?? const [])
        .whereType<int>()
        .toList();
    return ListTile(
      leading: _leading(icon),
      title: Text(title),
      subtitle: Text(
        selected.isEmpty ? 'Not set' : selected.join(', '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () async {
        final result = await showDialog<List<int>>(
          context: context,
          builder: (context) => _MultiSelectDialog(
            title: title,
            options: options,
            selected: selected,
          ),
        );
        if (result != null) state.write(path, result);
      },
    );
  }
}

class _MultiSelectDialog extends StatefulWidget {
  final String title;
  final List<int> options;
  final List<int> selected;
  const _MultiSelectDialog({
    required this.title,
    required this.options,
    required this.selected,
  });

  @override
  State<_MultiSelectDialog> createState() => _MultiSelectDialogState();
}

class _MultiSelectDialogState extends State<_MultiSelectDialog> {
  late final Set<int> _selected = widget.selected.toSet();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: isNarrowSettings(context)
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
          : null,
      title: Text(widget.title),
      contentPadding: const EdgeInsets.symmetric(vertical: 20),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in widget.options)
              CheckboxListTile(
                value: _selected.contains(o),
                title: Text('$o'),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (v) => setState(
                  () => v == true ? _selected.add(o) : _selected.remove(o),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () =>
                    Navigator.of(context)
                        .pop(widget.options.where(_selected.contains).toList()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// List of strings edited as one entry per line.
class ListPref extends StatelessWidget {
  final String path;
  final String title;
  final String? hint;
  final String? help;
  final Validator? itemValidator;
  final ListValidator? listValidator;
  final bool allowEmpty;
  final IconData? icon;

  /// Entries may also be separated by commas; off for entries that contain commas.
  final bool commaSeparated;

  const ListPref(
    this.path,
    this.title, {
    this.hint,
    this.help,
    this.itemValidator,
    this.listValidator,
    this.allowEmpty = true,
    this.icon,
    this.commaSeparated = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final items = state.readList(path);
    return ListTile(
      leading: _leading(icon),
      title: Text(title),
      // The first value, and … when there are more (their count is on the right).
      subtitle: Text(
        items.isEmpty
            ? 'Not set'
            : '${items.first}${items.length > 1 ? '…' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: items.isEmpty ? null : Text('${items.length}'),
      onTap: () async {
        final result = await showTextInputDialog(
          context,
          title: title,
          initial: items.join('\n'),
          hint: hint ?? 'One per line',
          help: help,
          multiline: true,
          validator: (v) {
            final list = _split(v);
            if (list.isEmpty && !allowEmpty) return 'Add at least one entry';
            for (final item in list) {
              final error = itemValidator?.call(item);
              if (error != null) return '$item: $error';
            }
            return listValidator?.call(list);
          },
        );
        if (result != null) state.write(path, _split(result));
      },
    );
  }

  List<String> _split(String v) => v
      .split(commaSeparated ? RegExp(r'[\n,]') : RegExp(r'\n'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();
}

Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  String? help,
  bool multiline = false,
  bool number = false,
  bool secret = false,
  Validator? validator,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextInputDialog(
    title: title,
    initial: initial,
    hint: hint,
    help: help,
    multiline: multiline,
    number: number,
    secret: secret,
    validator: validator,
  ),
);

class _TextInputDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String? hint;
  final String? help;
  final bool multiline;
  final bool number;

  /// Password field: hidden text with a show/hide button.
  final bool secret;
  final Validator? validator;

  const _TextInputDialog({
    required this.title,
    required this.initial,
    this.hint,
    this.help,
    this.multiline = false,
    this.number = false,
    this.secret = false,
    this.validator,
  });

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  /// Hidden text can't span lines (Flutter), and a single-line field would drop a pasted key's
  /// line breaks: a multiline secret (a private key) is shown here, and only masked in its row.
  late final bool _canObscure = widget.secret && !widget.multiline;
  late bool _obscure = _canObscure;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    final error = widget.validator?.call(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final narrow = isNarrowSettings(context);
    return AlertDialog(
      // Long help text and a tall multi-line field must scroll above the keyboard.
      scrollable: true,
      insetPadding: narrow
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
          : null,
      title: Text(widget.title),
      content: SizedBox(
        width: narrow ? MediaQuery.sizeOf(context).width - 64 : 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.help != null) ...[
              Text(widget.help!, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _controller,
              autofocus: true,
              minLines: widget.multiline ? 4 : 1,
              maxLines: widget.multiline ? 10 : 1,
              keyboardType: widget.number
                  ? TextInputType.number
                  : widget.multiline
                  ? TextInputType.multiline
                  : (widget.secret
                        ? TextInputType.visiblePassword
                        : TextInputType.url),
              inputFormatters: widget.number
                  ? [FilteringTextInputFormatter.digitsOnly]
                  : null,
              obscureText: _obscure,
              autocorrect: !widget.secret,
              enableSuggestions: !widget.secret,
              decoration: InputDecoration(
                hintText: widget.hint,
                errorText: _error,
                errorMaxLines: 4,
                suffixIcon: _canObscure
                    ? IconButton(
                        tooltip: _obscure ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure
                              ? Symbols.visibility_rounded
                              : Symbols.visibility_off_rounded,
                        ),
                      )
                    : null,
              ),
              onSubmitted: widget.multiline ? null : (_) => _save(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
