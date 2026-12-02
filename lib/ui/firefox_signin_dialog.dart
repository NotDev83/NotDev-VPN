import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../services/vpn_channel.dart';

Future<bool?> showFirefoxDirectSignInDialog(
  BuildContext context, {
  String email = '',
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _FirefoxDirectSignInDialog(email: email),
);

class _FirefoxDirectSignInDialog extends StatefulWidget {
  const _FirefoxDirectSignInDialog({this.email = ''});
  final String email;

  @override
  State<_FirefoxDirectSignInDialog> createState() => _FirefoxDirectSignInDialogState();
}

class _FirefoxDirectSignInDialogState extends State<_FirefoxDirectSignInDialog> {
  late final _email = TextEditingController(text: widget.email);
  final _password = TextEditingController();
  final _answer = TextEditingController();
  final _form = GlobalKey<FormState>();
  Timer? _poll;
  Map<String, dynamic>? _state;
  String? _error;
  bool _busy = false;
  bool _showPassword = false;
  bool _polling = false;

  String get _step => _state?['step']?.toString() ?? '';
  String get _id => _state?['id']?.toString() ?? '';
  bool get _finished => const {'done', 'failed', 'cancelled'}.contains(_step);
  bool get _needsAnswer => const {
    'need_email_code', 'need_totp', 'need_unblock_code', 'need_captcha',
  }.contains(_step);

  @override
  void dispose() {
    _poll?.cancel();
    _email.dispose();
    _password.dispose();
    _answer.dispose();
    super.dispose();
  }

  Map<String, dynamic> _map(Object? value) {
    if (value is! Map) throw StateError('Mozilla returned an invalid sign-in response.');
    return Map<String, dynamic>.from(value);
  }

  void _schedulePolling() {
    _poll?.cancel();
    if (_id.isNotEmpty && !_finished) {
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    }
  }

  Future<void> _start() async {
    if (!_form.currentState!.validate() || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await VpnChannel.firefoxCommand('signInStart', data: {
        'email': _email.text.trim(),
        'password': _password.text,
      });
      if (!mounted) return;
      setState(() => _state = _map(result));
      _schedulePolling();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    if (_id.isEmpty || _polling || _finished) return;
    _polling = true;
    try {
      final result = await VpnChannel.firefoxCommand('signInPoll', data: {'id': _id});
      if (!mounted) return;
      final next = _map(result);
      final stepChanged = next['step'] != _step;
      setState(() => _state = next);
      if (stepChanged) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _step == next['step']) _answer.clear();
        });
      }
      if (_finished) _poll?.cancel();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      _polling = false;
    }
  }

  Future<void> _submitAnswer() async {
    final value = _answer.text.trim();
    if (value.isEmpty || _id.isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await VpnChannel.firefoxCommand('signInAnswer', data: {
        'id': _id,
        'value': value,
      });
      if (!mounted) return;
      final next = _map(result);
      final stepChanged = next['step'] != _step;
      setState(() => _state = next);
      if (stepChanged) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _step == next['step']) _answer.clear();
        });
      }
      _schedulePolling();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    if (_id.isNotEmpty && !_finished) {
      try {
        await VpnChannel.firefoxCommand('signInCancel', data: {'id': _id});
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  void _retry() {
    _poll?.cancel();
    setState(() {
      _state = null;
      _error = null;
      _answer.clear();
    });
  }

  String _instruction() => switch (_step) {
    'need_email_code' => 'Enter the verification code sent to ${_state?['email'] ?? _email.text}.',
    'need_totp' => 'Enter the code from your authenticator app.',
    'need_unblock_code' => 'Mozilla flagged this sign-in as unusual and sent an unblock code to your email.',
    'need_captcha' => 'Enter the characters shown in the security image.',
    'need_email_link' => 'Open the confirmation link sent by Mozilla. This window will update when confirmation is complete.',
    'working' => _state?['message']?.toString() ?? 'Signing in securely…',
    'failed' => _state?['error']?.toString() ?? 'Mozilla sign-in failed.',
    'cancelled' => 'Sign-in was cancelled.',
    _ => _state?['message']?.toString() ?? '',
  };

  String _errorText() {
    final code = _state?['error_code']?.toString() ?? '';
    switch (code) {
      case 'no_account': return 'No Mozilla account was found for this email.';
      case 'wrong_password': return 'The password was not accepted. Check it and try again.';
      case 'wrong_code': return 'The verification code was not accepted. Try again.';
      case 'wrong_totp': return 'The authenticator code was not accepted. Try again.';
      case 'unblock_code_rejected': return 'The unblock code was not accepted. Check the latest email from Mozilla.';
      case 'too_many_attempts': return 'Too many attempts. Wait a while before trying again.';
      case 'no_password': return 'This account does not have a Mozilla password. Set a password for it before adding it here.';
      case 'timed_out': return 'The sign-in session expired. Start again.';
      case 'network': return 'Mozilla could not be reached. Check your connection and try again.';
      default: return _state?['error']?.toString() ?? _error ?? '';
    }
  }

  Widget _credentials() {
    return Form(
      key: _form,
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Sign in to your Mozilla account. Your credentials are submitted directly to the Firefox VPN core; they are not entered into a browser page.'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _email,
              autofocus: widget.email.isEmpty,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email, AutofillHints.username],
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'Email address', border: OutlineInputBorder()),
              validator: (value) => (value ?? '').contains('@') ? null : 'Enter a valid email address.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: !_showPassword,
              enableSuggestions: false,
              autocorrect: false,
              autofillHints: const [AutofillHints.password],
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'Password',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: _showPassword ? 'Hide password' : 'Show password',
                  icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
              ),
              validator: (value) => (value ?? '').isEmpty ? 'Enter your password.' : null,
              onFieldSubmitted: (_) => _start(),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _progress() {
    final captcha = _state?['captcha']?.toString() ?? '';
    final instruction = _instruction();
    final failed = _step == 'failed' || _step == 'cancelled';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_step == 'done')
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 32),
            title: Text('Account added successfully'),
            subtitle: Text('Your Mozilla account is ready to use in Firefox VPN.'),
          )
        else if (_step == 'working' || _step == 'need_email_link')
          Row(children: [
            const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 12),
            Expanded(child: Text(instruction)),
          ])
        else
          Text(instruction),
        if (_step == 'need_captcha' && captcha.startsWith('data:image') && captcha.contains(','))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(child: Image.memory(base64Decode(captcha.substring(captcha.indexOf(',') + 1)), height: 110)),
          ),
        if (_needsAnswer) ...[
          const SizedBox(height: 16),
          TextField(
            controller: _answer,
            autofocus: true,
            keyboardType: _step == 'need_email_code' || _step == 'need_totp' ? TextInputType.number : TextInputType.text,
            autofillHints: _step == 'need_captcha' ? null : const [AutofillHints.oneTimeCode],
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: _step == 'need_captcha' ? 'Security code' : 'Verification code',
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submitAnswer(),
          ),
        ],
        if (_state?['error']?.toString().isNotEmpty == true && failed)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_errorText(), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasState = _state != null;
    final done = _step == 'done';
    final failed = _step == 'failed' || _step == 'cancelled';
    return AlertDialog(
      scrollable: true,
      title: Text(hasState ? (_state?['email']?.toString() ?? 'Mozilla account') : 'Add Mozilla account'),
      content: SizedBox(
        width: 420,
        child: AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: hasState ? _progress() : _credentials(),
        ),
      ),
      actions: [
        if (done)
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Done'))
        else ...[
          TextButton(onPressed: _close, child: Text(failed ? 'Close' : 'Cancel')),
          if (failed)
            FilledButton(onPressed: _retry, child: const Text('Try again'))
          else if (!hasState)
            FilledButton(
              onPressed: _busy ? null : _start,
              child: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Sign in'),
            )
          else if (_needsAnswer)
            FilledButton(
              onPressed: _busy || _answer.text.trim().isEmpty ? null : _submitAnswer,
              child: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Continue'),
            ),
        ],
      ],
    );
  }
}
