import 'package:flutter/material.dart';
import 'app_toast.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// SSH endpoint and credentials used by the local SSH SOCKS proxy.
class SshSettingsPage extends StatefulWidget {
  final bool embedded;
  final void Function(VoidCallback save, bool dirty)? onSaveStateChanged;
  const SshSettingsPage({this.embedded = false, this.onSaveStateChanged, super.key});

  @override
  State<SshSettingsPage> createState() => _SshSettingsPageState();
}

class _SshSettingsPageState extends State<SshSettingsPage> {
  final _formKey = GlobalKey<FormState>();
  late SshSettings _initial;
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _user;
  late final TextEditingController _password;
  late final TextEditingController _key;
  late final TextEditingController _passphrase;
  late final TextEditingController _hostKey;
  late final TextEditingController _keepAlive;
  late final TextEditingController _tcpKeepAlive;
  bool _dirty = false;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _initial = AppScope.read(context).profile.ssh;
    _host = TextEditingController(text: _initial.host)..addListener(_updateDirty);
    _port = TextEditingController(text: '${_initial.port}')..addListener(_updateDirty);
    _user = TextEditingController(text: _initial.user)..addListener(_updateDirty);
    _password = TextEditingController(text: _initial.password)..addListener(_updateDirty);
    _key = TextEditingController(text: _initial.privateKey)..addListener(_updateDirty);
    _passphrase = TextEditingController(text: _initial.passphrase)..addListener(_updateDirty);
    _hostKey = TextEditingController(text: _initial.hostKey)..addListener(_updateDirty);
    _keepAlive = TextEditingController(text: '${_initial.keepAliveInterval}')..addListener(_updateDirty);
    _tcpKeepAlive = TextEditingController(
      text: '${_initial.tcpKeepAliveInterval}',
    )..addListener(_updateDirty);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onSaveStateChanged?.call(_save, _dirty);
    });
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _password.dispose();
    _key.dispose();
    _passphrase.dispose();
    _hostKey.dispose();
    _keepAlive.dispose();
    _tcpKeepAlive.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final state = AppScope.read(context);
    state.write('ssh.host', _host.text.trim());
    state.write('ssh.port', int.parse(_port.text));
    state.write('ssh.user', _user.text.trim());
    state.write('ssh.password', _password.text);
    state.write('ssh.privateKey', _key.text.trim());
    state.write('ssh.passphrase', _passphrase.text);
    state.write('ssh.hostKey', _hostKey.text.trim());
    state.write('ssh.keepAliveInterval', int.parse(_keepAlive.text));
    state.write(
      'ssh.tcpKeepAliveInterval',
      int.parse(_tcpKeepAlive.text),
    );
    if (mounted) {
      _initial = state.profile.ssh;
      setState(() => _dirty = false);
      widget.onSaveStateChanged?.call(_save, false);
      if (widget.embedded) {
        AppToast.showSnackBar(context,
          const SnackBar(content: Text('SSH settings saved')),
        );
      }
    }
    if (!widget.embedded) Navigator.of(context).pop();
  }

  void _updateDirty() {
    final dirty = _host.text.trim() != _initial.host ||
        _port.text != '${_initial.port}' ||
        _user.text.trim() != _initial.user ||
        _password.text != _initial.password ||
        _key.text.trim() != _initial.privateKey ||
        _passphrase.text != _initial.passphrase ||
        _hostKey.text.trim() != _initial.hostKey ||
        _keepAlive.text != '${_initial.keepAliveInterval}' ||
        _tcpKeepAlive.text != '${_initial.tcpKeepAliveInterval}';
    if (_dirty != dirty && mounted) {
      setState(() => _dirty = dirty);
      widget.onSaveStateChanged?.call(_save, dirty);
    }
  }

  Future<void> _confirmLeave() async {
    final choice = await showDialog<_LeaveChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save changes?'),
        content: const Text('You have unsaved SSH settings.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_LeaveChoice.cancel),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(_LeaveChoice.discard),
            child: const Text('Discard'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_LeaveChoice.save),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _LeaveChoice.save:
        _save();
        break;
      case _LeaveChoice.discard:
        setState(() => _dirty = false);
        widget.onSaveStateChanged?.call(_save, false);
        Navigator.of(context).pop();
        break;
      case _LeaveChoice.cancel:
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final scheme = baseTheme.colorScheme;
    final compactTheme = baseTheme.copyWith(
      textTheme: baseTheme.textTheme.copyWith(
        titleLarge: baseTheme.textTheme.titleLarge?.copyWith(fontSize: 18),
        titleMedium: baseTheme.textTheme.titleMedium?.copyWith(fontSize: 14),
        titleSmall: baseTheme.textTheme.titleSmall?.copyWith(fontSize: 13),
        bodyLarge: baseTheme.textTheme.bodyLarge?.copyWith(fontSize: 13),
        bodyMedium: baseTheme.textTheme.bodyMedium?.copyWith(fontSize: 12.5),
        bodySmall: baseTheme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
        labelLarge: baseTheme.textTheme.labelLarge?.copyWith(fontSize: 12.5),
        labelMedium: baseTheme.textTheme.labelMedium?.copyWith(fontSize: 11.5),
      ),
      visualDensity: VisualDensity.compact,
      inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      ),
    );
    final form = Theme(
      data: compactTheme,
      child: Form(
      key: _formKey,
      child: ListView(
        shrinkWrap: widget.embedded,
        physics: widget.embedded ? const NeverScrollableScrollPhysics() : null,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          CardBorderStyleOverlay(
            style: AppScope.of(context).device.settingsCardBorderStyle,
            glowColor: cardGlowColor(AppScope.of(context).device.settingsCardGlowColor, scheme.primary),
            radius: kHeroRadius,
            strokeWidth: 0.75,
            child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            shape: StyledCardShape(
              style: AppScope.of(context).device.settingsCardBorderStyle,
              glowColor: scheme.primary,
              gradientColor: scheme.tertiary,
              borderRadius: BorderRadius.circular(kHeroRadius),
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.75),
                width: 0.75,
              ),
            ),
            elevation: 0,
            color: scheme.surfaceContainer.withValues(alpha: AppScope.of(context).device.settingsCardsGlass ? 0.58 : 0.80),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _host,
                      decoration: const InputDecoration(labelText: 'Host / IP'),
                      validator: _required,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _port,
                      decoration: const InputDecoration(labelText: 'Port'),
                      keyboardType: TextInputType.number,
                      validator: (value) => _number(value, 1, 65535),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _user,
                      decoration: const InputDecoration(labelText: 'Username'),
                      validator: _required,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _password,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        suffixIcon: IconButton(
                          tooltip: _showPassword ? 'Hide password' : 'Show password',
                          onPressed: () => setState(() => _showPassword = !_showPassword),
                          icon: Icon(
                            _showPassword ? Symbols.visibility_off_rounded : Symbols.visibility_rounded,
                            color: const Color(0xFF00A6D6),
                          ),
                        ),
                      ),
                      obscureText: !_showPassword,
                      autocorrect: false,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.embedded) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                alignment: Alignment.center,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF173B70),
                    foregroundColor: Colors.white,
                    elevation: 3,
                    shadowColor: const Color(0xFF1685D8).withValues(alpha: 0.30),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: _dirty ? _save : null,
                  icon: const Icon(Symbols.save_rounded, size: 18),
                  label: const Text('Save'),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          CardBorderStyleOverlay(
            style: AppScope.of(context).device.settingsCardBorderStyle,
            glowColor: cardGlowColor(AppScope.of(context).device.settingsCardGlowColor, scheme.primary),
            radius: kHeroRadius,
            strokeWidth: 0.75,
            child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            shape: StyledCardShape(
              style: AppScope.of(context).device.settingsCardBorderStyle,
              glowColor: scheme.primary,
              gradientColor: scheme.tertiary,
              borderRadius: BorderRadius.circular(kHeroRadius),
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.75),
                width: 0.75,
              ),
            ),
            elevation: 0,
            color: scheme.surfaceContainer.withValues(alpha: AppScope.of(context).device.settingsCardsGlass ? 0.58 : 0.80),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
                initiallyExpanded: false,
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                title: const Text('Optional authentication and keep-alive options'),
                children: [
                  TextFormField(
                    controller: _hostKey,
                    decoration: const InputDecoration(
                      labelText: 'SSH host key fingerprint (SHA256)',
                      helperText: 'Optional. Leave empty to verify and save the server key on the first connection.',
                    ),
                    autocorrect: false,
                    validator: _hostKeyValidator,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _key,
                    minLines: 1,
                    maxLines: 1,
                    decoration: const InputDecoration(
                      labelText: 'Private key (optional)',
                      helperText: 'Only needed when the server uses key-based authentication.',
                    ),
                    autocorrect: false,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passphrase,
                    minLines: 1,
                    maxLines: 1,
                    decoration: const InputDecoration(
                      labelText: 'Key passphrase (optional)',
                      helperText: 'Only needed to unlock an encrypted private key.',
                    ),
                    obscureText: true,
                    autocorrect: false,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _keepAlive,
                    decoration: const InputDecoration(
                      labelText: 'SSH keep alive interval (seconds)',
                      helperText: 'SSH session health check interval',
                    ),
                    keyboardType: TextInputType.number,
                    validator: (value) => _number(value, 5, 600),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _tcpKeepAlive,
                    decoration: const InputDecoration(
                      labelText: 'TCP keep alive interval (seconds)',
                      helperText: 'Network TCP keep alive probes',
                    ),
                    keyboardType: TextInputType.number,
                    validator: (value) => _number(value, 1, 600),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
    if (widget.embedded) return form;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && _dirty) await _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('SSH settings'),
          actions: [TextButton(onPressed: _save, child: const Text('Save'))],
        ),
        body: form,
      ),
    );
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  String? _hostKeyValidator(String? value) {
    final fingerprint = value?.trim() ?? '';
    if (fingerprint.isEmpty) return null;
    if (!RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(fingerprint)) {
      return 'Enter a valid SHA256 fingerprint (SHA256: followed by 43 characters)';
    }
    return null;
  }

  String? _number(String? value, int min, int max) {
    final number = int.tryParse(value ?? '');
    return number == null || number < min || number > max
        ? 'Enter a value from $min to $max'
        : null;
  }
}

enum _LeaveChoice { save, discard, cancel }
