import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../state/app_state.dart';
import 'app_toast.dart';
import 'prefs.dart';
import 'theme.dart';

/// SSH endpoint and credentials used by the local SSH SOCKS proxy.
class SshSettingsPage extends StatefulWidget {
  final bool embedded;
  final void Function(VoidCallback save, bool dirty)? onSaveStateChanged;
  const SshSettingsPage({
    this.embedded = false,
    this.onSaveStateChanged,
    super.key,
  });

  @override
  State<SshSettingsPage> createState() => _SshSettingsPageState();
}

class _SshSettingsPageState extends State<SshSettingsPage> {
  final _formKey = GlobalKey<FormState>();
  late SshSettings _initial;

  /// Stored name of the selected profile, and its editable field. The
  /// built-in 'Default' name is shown as an empty field with a placeholder,
  /// not as hardcoded text; typing a name and pressing Save renames it.
  String _initialProfileName = '';
  late final TextEditingController _profileName;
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
  bool _suppressDirty = false;
  String _selectedProfileId = '';

  @override
  void initState() {
    super.initState();
    final state = AppScope.read(context);
    var profiles = state.device.sshProfiles;
    var selectedProfileId = state.device.sshSelectedProfileId;
    final pendingWrites = <(String, Object?)>[];

    if (profiles.isEmpty) {
      final initialProfile = SshProfile(
        id: 'default',
        name: 'Default',
        settings: state.profile.ssh,
      );
      profiles = [initialProfile];
      selectedProfileId = initialProfile.id;
      pendingWrites.add((
        'device.sshProfiles',
        profiles.map((profile) => profile.toJson()).toList(),
      ));
      pendingWrites.add((
        'device.sshSelectedProfileId',
        initialProfile.id,
      ));
    }

    final selected = profiles
            .where((profile) => profile.id == selectedProfileId)
            .firstOrNull ??
        profiles.first;
    _selectedProfileId = selected.id;
    if (selectedProfileId != selected.id) {
      pendingWrites.add(('device.sshSelectedProfileId', selected.id));
    }
    _initial = selected.settings;
    _initialProfileName = selected.name;
    _profileName = TextEditingController(
      text: selected.name == 'Default' ? '' : selected.name,
    )..addListener(_updateDirty);
    if (!_sameSettings(state.profile.ssh, _initial)) {
      pendingWrites.add(('ssh', _initial.toJson()));
    }

    _host = TextEditingController(text: _initial.host)
      ..addListener(_updateDirty);
    _port = TextEditingController(text: '${_initial.port}')
      ..addListener(_updateDirty);
    _user = TextEditingController(text: _initial.user)
      ..addListener(_updateDirty);
    _password = TextEditingController(text: _initial.password)
      ..addListener(_updateDirty);
    _key = TextEditingController(text: _initial.privateKey)
      ..addListener(_updateDirty);
    _passphrase = TextEditingController(text: _initial.passphrase)
      ..addListener(_updateDirty);
    _hostKey = TextEditingController(text: _initial.hostKey)
      ..addListener(_updateDirty);
    _keepAlive = TextEditingController(text: '${_initial.keepAliveInterval}')
      ..addListener(_updateDirty);
    _tcpKeepAlive = TextEditingController(
      text: '${_initial.tcpKeepAliveInterval}',
    )..addListener(_updateDirty);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final (path, value) in pendingWrites) {
        state.write(path, value);
      }
      widget.onSaveStateChanged?.call(_save, _dirty);
    });
  }

  @override
  void dispose() {
    _profileName.dispose();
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

  SshSettings _currentSettings() => SshSettings(
    host: _host.text.trim(),
    port: int.parse(_port.text),
    user: _user.text.trim(),
    password: _password.text,
    privateKey: _key.text.trim(),
    passphrase: _passphrase.text,
    hostKey: _hostKey.text.trim(),
    keepAliveInterval: int.parse(_keepAlive.text),
    tcpKeepAliveInterval: int.parse(_tcpKeepAlive.text),
  );

  bool _sameSettings(SshSettings a, SshSettings b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  void _loadSettings(SshSettings settings) {
    _suppressDirty = true;
    _host.text = settings.host;
    _port.text = '${settings.port}';
    _user.text = settings.user;
    _password.text = settings.password;
    _key.text = settings.privateKey;
    _passphrase.text = settings.passphrase;
    _hostKey.text = settings.hostKey;
    _keepAlive.text = '${settings.keepAliveInterval}';
    _tcpKeepAlive.text = '${settings.tcpKeepAliveInterval}';
    _suppressDirty = false;
  }

  bool _saveCurrent({bool showFeedback = false}) {
    if (!_formKey.currentState!.validate()) return false;
    final settings = _currentSettings();
    final state = AppScope.read(context);
    state.write('ssh', settings.toJson());
    final enteredName = _profileName.text.trim();
    final savedName = enteredName.isEmpty ? 'Default' : enteredName;
    var found = false;
    final updatedProfiles = state.device.sshProfiles.map((profile) {
      if (profile.id != _selectedProfileId) return profile.toJson();
      found = true;
      return SshProfile(
        id: profile.id,
        name: savedName,
        settings: settings,
      ).toJson();
    }).toList();
    if (!found) {
      updatedProfiles.add(
        SshProfile(
          id: _selectedProfileId.isEmpty ? 'default' : _selectedProfileId,
          name: savedName.isEmpty ? 'Default' : savedName,
          settings: settings,
        ).toJson(),
      );
    }
    state.write('device.sshProfiles', updatedProfiles);
    _initial = settings;
    _initialProfileName = savedName;
    if (mounted) {
      setState(() => _dirty = false);
      widget.onSaveStateChanged?.call(_save, false);
      if (showFeedback && widget.embedded) {
        AppToast.showSnackBar(
          context,
          const SnackBar(content: Text('SSH settings saved')),
        );
      }
    }
    return true;
  }

  void _save() {
    if (!_saveCurrent(showFeedback: true)) return;
    if (!widget.embedded) Navigator.of(context).pop();
  }

  Future<bool> _confirmProfileChange() async {
    if (!_dirty) return true;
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
    if (!mounted) return false;
    switch (choice) {
      case _LeaveChoice.save:
        return _saveCurrent();
      case _LeaveChoice.discard:
        setState(() => _dirty = false);
        widget.onSaveStateChanged?.call(_save, false);
        return true;
      case _LeaveChoice.cancel:
      case null:
        return false;
    }
  }

  Future<void> _selectProfile(String id) async {
    if (id == _selectedProfileId || !await _confirmProfileChange() || !mounted) {
      return;
    }
    final state = AppScope.read(context);
    final selected = state.device.sshProfiles
        .where((profile) => profile.id == id)
        .firstOrNull;
    if (selected == null) return;
    state.write('device.sshSelectedProfileId', id);
    state.write('ssh', selected.settings.toJson());
    _initial = selected.settings;
    _initialProfileName = selected.name;
    _selectedProfileId = id;
    _loadSettings(_initial);
    _suppressDirty = true;
    _profileName.text = selected.name == 'Default' ? '' : selected.name;
    _suppressDirty = false;
    setState(() {
      _dirty = false;
      _showPassword = false;
    });
    widget.onSaveStateChanged?.call(_save, false);
  }

  Future<void> _addProfile() async {
    if (!await _confirmProfileChange() || !mounted) return;
    var enteredName = '';
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add SSH profile'),
        content: TextField(
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Profile name'),
          onChanged: (value) => enteredName = value,
          onSubmitted: (value) =>
              Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(enteredName.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    final state = AppScope.read(context);
    final profile = SshProfile(
      id: 'ssh-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
    );
    state.write('device.sshProfiles', [
      ...state.device.sshProfiles.map((item) => item.toJson()),
      profile.toJson(),
    ]);
    state.write('device.sshSelectedProfileId', profile.id);
    state.write('ssh', profile.settings.toJson());
    _selectedProfileId = profile.id;
    _initial = profile.settings;
    _initialProfileName = profile.name;
    _loadSettings(_initial);
    _suppressDirty = true;
    _profileName.text = profile.name;
    _suppressDirty = false;
    setState(() {
      _dirty = false;
      _showPassword = false;
    });
    widget.onSaveStateChanged?.call(_save, false);
  }

  Future<void> _deleteProfile() async {
    final state = AppScope.read(context);
    final profiles = state.device.sshProfiles;
    if (profiles.length <= 1) return;
    final current = profiles.where((e) => e.id == _selectedProfileId).firstOrNull;
    final name = current == null || current.name == 'Default' ? 'Unnamed profile' : current.name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete profile?'),
        content: Text('Delete SSH profile "$name"?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final remaining = profiles.where((e) => e.id != _selectedProfileId).toList();
    if (remaining.isEmpty) return;
    final next = remaining.first;
    state.write('device.sshProfiles', remaining.map((e) => e.toJson()).toList());
    state.write('device.sshSelectedProfileId', next.id);
    state.write('ssh', next.settings.toJson());
    _selectedProfileId = next.id;
    _initial = next.settings;
    _initialProfileName = next.name;
    _loadSettings(_initial);
    _suppressDirty = true;
    _profileName.text = next.name == 'Default' ? '' : next.name;
    _suppressDirty = false;
    setState(() { _dirty = false; _showPassword = false; });
    widget.onSaveStateChanged?.call(_save, false);
  }

  void _updateDirty() {
    if (_suppressDirty) return;
    final dirty =
        ((_profileName.text.trim().isEmpty
                ? 'Default'
                : _profileName.text.trim()) !=
            _initialProfileName) ||
        _host.text.trim() != _initial.host ||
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
    final state = AppScope.read(context);
    final profiles = state.device.sshProfiles.isEmpty
        ? [
            SshProfile(
              id: _selectedProfileId,
              name: _profileName.text.trim().isEmpty
                  ? 'Profile name'
                  : _profileName.text.trim(),
              settings: _initial,
            ),
          ]
        : state.device.sshProfiles;
    final fontFactor =
        defaultTargetPlatform == TargetPlatform.android ? 1.1 : 1.0;
    final compactTheme = baseTheme.copyWith(
      textTheme: baseTheme.textTheme.copyWith(
        titleLarge: baseTheme.textTheme.titleLarge?.copyWith(
          fontSize: 18 * fontFactor,
        ),
        titleMedium: baseTheme.textTheme.titleMedium?.copyWith(
          fontSize: 14 * fontFactor,
        ),
        titleSmall: baseTheme.textTheme.titleSmall?.copyWith(
          fontSize: 13 * fontFactor,
        ),
        bodyLarge: baseTheme.textTheme.bodyLarge?.copyWith(
          fontSize: 13 * fontFactor,
        ),
        bodyMedium: baseTheme.textTheme.bodyMedium?.copyWith(
          fontSize: 12.5 * fontFactor,
        ),
        bodySmall: baseTheme.textTheme.bodySmall?.copyWith(
          fontSize: 11.5 * fontFactor,
        ),
        labelLarge: baseTheme.textTheme.labelLarge?.copyWith(
          fontSize: 12.5 * fontFactor,
        ),
        labelMedium: baseTheme.textTheme.labelMedium?.copyWith(
          fontSize: 11.5 * fontFactor,
        ),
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final dropdown = CompactDialogDropdown<String>(
                  key: ValueKey(_selectedProfileId),
                  value: _selectedProfileId,
                  values: profiles.map((profile) => profile.id).toList(),
                  labelBuilder: (id) {
                    final n = profiles.firstWhere((profile) => profile.id == id).name;
                    return n == 'Default' ? 'Unnamed profile' : n;
                  },
                  onChanged: _selectProfile,
                  decoration: const InputDecoration(labelText: 'SSH profile'),
                );
                final addButton = FilledButton.icon(
                  onPressed: _addProfile,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Profile'),
                );
                final deleteButton = profiles.length > 1
                    ? OutlinedButton.icon(
                        onPressed: _deleteProfile,
                        icon: const Icon(Icons.delete_rounded, size: 18),
                        label: const Text('Delete Profile'),
                      )
                    : null;
                // Selector only appears once a second profile exists.
                if (constraints.maxWidth < 600) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (profiles.length > 1) ...[dropdown, const SizedBox(height: 12)],
                      addButton,
                      if (deleteButton != null) ...[const SizedBox(height: 12), deleteButton],
                    ],
                  );
                }
                return Row(
                  children: [
                    if (profiles.length > 1) ...[Expanded(child: dropdown), const SizedBox(width: 12)],
                    addButton,
                    if (deleteButton != null) ...[const SizedBox(width: 12), deleteButton],
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: TextFormField(
              key: const ValueKey('ssh-profile-name'),
              controller: _profileName,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Profile name',
                hintText: 'Enter a profile name',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: CardBorderStyleOverlay(
              style: AppScope.of(context).device.settingsCardBorderStyle,
              glowColor: cardGlowColor(AppScope.of(context).device.settingsCardGlowColor, scheme.primary),
              radius: kHeroRadius,
              strokeWidth: 0.75,
              child: Card(
            margin: EdgeInsets.zero,
            shape: roundedShape(
              kHeroRadius,
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.75),
                width: 0.75,
              ),
            ),
            elevation: 0,
            color: scheme.surfaceContainer.withValues(alpha: AppScope.of(context).device.settingsCardsGlass ? 0.58 : 0.80),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: EdgeInsets.all(isNarrowSettings(context) ? 16 : 18),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const ValueKey('ssh-host'),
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
                  key: const ValueKey('ssh-save'),
                  onPressed: _dirty ? _save : null,
                  icon: const Icon(Symbols.save_rounded, size: 18),
                  label: const Text('Save'),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: CardBorderStyleOverlay(
              style: AppScope.of(context).device.settingsCardBorderStyle,
              glowColor: cardGlowColor(AppScope.of(context).device.settingsCardGlowColor, scheme.primary),
              radius: kHeroRadius,
              strokeWidth: 0.75,
              child: Card(
            margin: EdgeInsets.zero,
            shape: roundedShape(
              kHeroRadius,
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
