// ignore_for_file: use_build_context_synchronously

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_toast.dart';

import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/cf_account.dart';
import '../models/settings.dart';
import '../services/cloudflare_api.dart';
import '../services/cloudflare_client.dart';
import '../services/net_errors.dart';
import '../services/vpn_channel.dart';
import '../state/app_state.dart';
import 'cf_accounts_page.dart';
import 'tv.dart';

bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

const _signUpUrl = 'https://dash.cloudflare.com/sign-up';

/// A checked API token: the token, its user's email and the accounts it can access.
typedef CheckedToken = ({String token, String email, List<CfAccount> accounts});

/// First-run setup, like BPB-Wizard's three steps: Cloudflare account → API token →
/// install the VPN worker. Shown instead of the home page until a worker is set up, and pushed
/// by Cloudflare accounts → Add account ([addingAccount]); every run deploys a fresh worker.
class SetupWizard extends StatefulWidget {
  final bool addingAccount;
  const SetupWizard({super.key, this.addingAccount = false});

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

enum _Step { account, token, install, done }

class _SetupWizardState extends State<SetupWizard> {
  _Step _step = _Step.account;

  /// Tapped "No" on step 1: sign-up page opened, waiting for the user to come back.
  bool _signingUp = false;

  CheckedToken? _token;

  /// Installing has started: no going back to the token.
  bool _installing = false;

  /// What the install step did, for the last page.
  Map<_Item, _Row> _results = const {};

  void _go(_Step step) => setState(() => _step = step);

  void _back() => switch (_step) {
    _Step.account => setState(() => _signingUp = false),
    _Step.token => _go(_Step.account),
    _Step.install => _installing ? null : _go(_Step.token),
    _Step.done => null,
  };

  @override
  Widget build(BuildContext context) {
    final canGoBack =
        _step != _Step.done &&
        !_installing &&
        (_step != _Step.account || _signingUp);

    return PopScope(
      canPop: !canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _back();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF050B14),
        body: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.85, -0.65),
                    radius: 1.35,
                    colors: [
                      Color(0xFF062C2A),
                      Color(0xFF071321),
                      Color(0xFF050B14),
                    ],
                    stops: [0, 0.42, 1],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(30, 20, 30, 16),
                    child: Column(
                      children: [
                        const SizedBox(height: 4),
                        Text(
                          _isAndroid ? 'S E T U P   W I Z A R D' : 'N O T D E V   V P N   ·   S E T U P   W I Z A R D',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF21DCC2),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.4,
                          ),
                        ),
                        const SizedBox(height: 28),
                        _StepBar(current: _step.index),
                        const SizedBox(height: 22),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 250),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween(
                                      begin: const Offset(0.025, 0),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: KeyedSubtree(
                              key: ValueKey(_step),
                              child: switch (_step) {
                                _Step.account => _AccountStep(
                                  signingUp: _signingUp,
                                  onNo: () async {
                                    setState(() => _signingUp = true);
                                    await _openUrl(context, _signUpUrl);
                                  },
                                  onYes: () => _go(_Step.token),
                                  onBack: _back,
                                ),
                                _Step.token => _TokenStep(
                                  onBack: _back,
                                  onNext: (token) {
                                    _token = token;
                                    _go(_Step.install);
                                  },
                                ),
                                _Step.install => _InstallStep(
                                  token: _token!,
                                  addingAccount: widget.addingAccount,
                                  onBack: _back,
                                  onStarted: () =>
                                      setState(() => _installing = true),
                                  onDone: (rows) {
                                    _results = rows;
                                    _go(_Step.done);
                                  },
                                ),
                                _Step.done => _DoneStep(
                                  rows: _results,
                                  addingAccount: widget.addingAccount,
                                ),
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'INSPIRED BY BPB VPN',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF7890A8),
                            fontSize: 11,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Four-step indicator matching the reference wizard.
class _StepBar extends StatelessWidget {
  final int current;
  const _StepBar({required this.current});

  static const _labels = ['Welcome', 'Token', 'Install', 'Done'];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < _labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: i <= current
                    ? const Color(0xFF12D9B0)
                    : const Color(0xFF203448),
              ),
            ),
          _StepLabel(
            label: _labels[i],
            active: i == current,
            complete: i < current,
          ),
        ],
      ],
    );
  }
}

class _StepLabel extends StatelessWidget {
  final String label;
  final bool active;
  final bool complete;
  const _StepLabel({
    required this.label,
    required this.active,
    required this.complete,
  });

  @override
  Widget build(BuildContext context) {
    final color = active || complete
        ? const Color(0xFF18D9AC)
        : const Color(0xFF657D96);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: active ? 11 : 8,
          height: active ? 11 : 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active || complete
                ? const Color(0xFF18D9AC)
                : const Color(0xFF071321),
            border: Border.all(color: color, width: active ? 2.5 : 1.8),
            boxShadow: active
                ? [
                    const BoxShadow(
                      color: Color(0xAA16DDB5),
                      blurRadius: 10,
                      spreadRadius: 2,
                    ),
                  ]
                : null,
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// Centered wizard content with a restrained glass panel and pinned actions.
class _WizardHeading extends StatelessWidget {
  final String title;
  final bool compact;
  const _WizardHeading({required this.title, required this.compact});

  @override
  Widget build(BuildContext context) {
    final (first, accent) = switch (title) {
      'Welcome to NotDev VPN' =>
        _isAndroid ? ('', 'NotDev VPN') : ('Welcome to ', 'NotDev VPN'),
      'Building your Server' => ('Building your ', 'Server'),
      'Link your Cloudflare' => ('Link your ', 'Cloudflare'),
      'Building your private server' => ('Building your ', 'private server'),
      "You're all set" => ("You're ", 'all set'),
      _ => (title, ''),
    };
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: first,
            style: const TextStyle(color: Color(0xFFEAF4FC)),
          ),
          if (accent.isNotEmpty)
            TextSpan(
              text: accent,
              style: const TextStyle(color: Color(0xFF19DCC0)),
            ),
        ],
      ),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: compact ? 25 : 31,
        height: 1.15,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _StepLayout extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget> buttons;
  const _StepLayout({
    required this.title,
    required this.children,
    required this.buttons,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 620;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Theme(
              data: Theme.of(context).copyWith(
                filledButtonTheme: FilledButtonThemeData(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF16D9A8),
                    foregroundColor: const Color(0xFF05202A),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 26,
                      vertical: 17,
                    ),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      fontSize: 11,
                    ),
                  ),
                ),
                outlinedButtonTheme: OutlinedButtonThemeData(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFC9D8E6),
                    side: const BorderSide(color: Color(0xFF14515A)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 14,
                    ),
                    shape: const StadiumBorder(),
                  ),
                ),
                textButtonTheme: TextButtonThemeData(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF20DCC0),
                  ),
                ),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 8),
                          _WizardHeading(title: title, compact: compact),
                          const SizedBox(height: 18),
                          DefaultTextStyle.merge(
                            style: const TextStyle(
                              color: Color(0xFFB7C8D8),
                              fontSize: 15,
                              height: 1.5,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: children,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (buttons.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Row(children: buttons),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "1. Do this" lines.
class _Instruction extends StatelessWidget {
  final int number;
  final InlineSpan text;
  const _Instruction(this.number, this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: const Color(0xFF18DCC0),
            child: Text(
              '$number',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFF05202A),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text.rich(text)),
        ],
      ),
    );
  }
}

TextSpan _bold(String text) => TextSpan(
  text: text,
  style: const TextStyle(fontWeight: FontWeight.w700),
);

Future<void> _openUrl(BuildContext context, String url) async {
  if (!await VpnChannel.openUrl(url)) {
    await Clipboard.setData(ClipboardData(text: url));
    AppToast.showSnackBar(
      context,
      const SnackBar(content: Text('Link copied. Open it in your browser.')),
    );
  }
}

// region step 1: account

class _GradientActionButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  const _GradientActionButton({required this.onPressed, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF13D99C), Color(0xFF19C9E8)],
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
      ),
      borderRadius: BorderRadius.circular(40),
      boxShadow: const [
        BoxShadow(
          color: Color(0x3313D9B0),
          blurRadius: 18,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: FilledButton(
      // Wizard primary action: the remote starts here on a TV.
      autofocus: TvMode.enabled,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: const Color(0xFF04202A),
        shadowColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
          fontSize: 13,
        ),
      ),
      child: child,
    ),
  );
}

class _WelcomeFeature extends StatelessWidget {
  final IconData icon;
  final String label;
  const _WelcomeFeature({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(icon, color: const Color(0xFF18DDB5), size: 23),
      const SizedBox(height: 8),
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFFB8C9D9), fontSize: 12),
      ),
    ],
  );
}

class _WelcomeDivider extends StatelessWidget {
  const _WelcomeDivider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 42,
    margin: const EdgeInsets.symmetric(horizontal: 3),
    color: const Color(0xFF203448),
  );
}

class _AccountStep extends StatelessWidget {
  final bool signingUp;
  final VoidCallback onNo;
  final VoidCallback onYes;
  final VoidCallback onBack;
  const _AccountStep({
    required this.signingUp,
    required this.onNo,
    required this.onYes,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    if (signingUp) {
      return _StepLayout(
        title: 'Create your Cloudflare account',
        buttons: [
          TextButton(onPressed: onBack, child: const Text('Back')),
          const SizedBox(width: 12),
          // Takes the rest of the row, so the label stays on one line (and can't overflow).
          Expanded(
            child: FilledButton(
              autofocus: TvMode.enabled,
              onPressed: onYes,
              child: const Text("I've verified it"),
            ),
          ),
        ],
        children: [
          const _Instruction(
            1,
            TextSpan(text: 'Sign up on the Cloudflare page that just opened.'),
          ),
          const _Instruction(
            2,
            TextSpan(
              text: 'Open the email Cloudflare sends you and verify your address.',
            ),
          ),
          const _Instruction(3, TextSpan(text: 'Come back here and continue.')),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => _openUrl(context, _signUpUrl),
            icon: const Icon(Symbols.open_in_new_rounded, size: 18),
            label: const Text('Open sign-up page again'),
          ),
        ],
      );
    }
    return _StepLayout(
      title: 'Welcome to NotDev VPN',
      buttons: const [],
      children: [
        const SizedBox(height: 6),
        Center(
          child: Image.asset(
            'images/icon/NotDev-Icon-all.png',
            width: 150,
            height: 118,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _isAndroid
              ? 'Your private gateway to free internet'
              : 'Your own private gateway to a freer internet.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFA8BBCD), fontSize: 16),
        ),
        const SizedBox(height: 34),
        const Row(
          children: [
            Expanded(
              child: _WelcomeFeature(
                icon: Symbols.verified_user_rounded,
                label: 'Private by design',
              ),
            ),
            _WelcomeDivider(),
            Expanded(
              child: _WelcomeFeature(
                icon: Symbols.public_rounded,
                label: 'Rock-solid links',
              ),
            ),
            _WelcomeDivider(),
            Expanded(
              child: _WelcomeFeature(
                icon: Symbols.bolt_rounded,
                label: 'Ready in minutes',
              ),
            ),
          ],
        ),
        SizedBox(height: _isAndroid ? 48 : 26),
        Text(
          _isAndroid
              ? 'Already have a Cloudflare account?\nJust tap the button below.'
              : 'Already have a Cloudflare account? Just tap the button below.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFA8BBCD), fontSize: 13),
        ),
        Center(
          child: TextButton(
            onPressed: onNo,
            child: const Text(
              'New here? Create a free account',
              style: TextStyle(
                color: Color(0xFF20DCC0),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: SizedBox(
              width: double.infinity,
              child: _GradientActionButton(
                onPressed: onYes,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text("LET'S GET STARTED"),
                      SizedBox(width: 9),
                      Icon(Symbols.arrow_forward_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// endregion

// region step 2: token

class _TokenStep extends StatefulWidget {
  final VoidCallback onBack;
  final void Function(CheckedToken token) onNext;
  const _TokenStep({required this.onBack, required this.onNext});

  @override
  State<_TokenStep> createState() => _TokenStepState();
}

class _TokenStepState extends State<_TokenStep> {
  final _token = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isNotEmpty) {
      setState(() => _token.text = text);
    }
  }

  Future<void> _next() async {
    if (_token.text.trim().isEmpty) {
      return setState(() => _error = 'Paste your API token first');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      widget.onNext(await AppScope.read(context).checkCfToken(_token.text));
    } on StateError catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _StepLayout(
      title: 'Link your Cloudflare',
      buttons: [
        TextButton(
          onPressed: _busy ? null : widget.onBack,
          child: const Text('Back'),
        ),
        const Spacer(),
        _GradientActionButton(
          onPressed: _busy ? null : _next,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF05202A),
                  ),
                )
              : const Text('CONTINUE'),
        ),
      ],
      children: [
        const Text(
          "One token is all it takes. We'll handle the rest.",
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFA8BBCD), fontSize: 15),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF0B1928),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF124A50)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Grab your token',
                style: TextStyle(
                  color: Color(0xFFE7F2FA),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              _Instruction(
                1,
                TextSpan(
                  children: [
                    const TextSpan(text: 'Tap '),
                    _bold('Create token'),
                    const TextSpan(
                      text: ' below. The permissions are filled in for you.',
                    ),
                  ],
                ),
              ),
              _Instruction(
                2,
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Log in if asked, scroll down and tap ',
                    ),
                    _bold('Continue to summary'),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
              _Instruction(
                3,
                TextSpan(
                  children: [
                    const TextSpan(text: 'Tap '),
                    _bold('Create Token'),
                    const TextSpan(text: ', then copy the token.'),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: () => openTokenPage(context),
                icon: const Icon(Symbols.open_in_new_rounded, size: 18),
                label: const Text('Create token'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _token,
          enabled: !_busy,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFF050F1A),
            hintText: 'Paste your Cloudflare API token',
            hintStyle: const TextStyle(color: Color(0xFF71869B), fontSize: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(color: Color(0xFF14515A)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: const BorderSide(
                color: Color(0xFF19DCC0),
                width: 1.4,
              ),
            ),
            errorText: _error,
            errorMaxLines: 4,
            helper: Container(
              margin: const EdgeInsets.only(top: 7),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFD94B55),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Stored only on this device.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Paste',
                  onPressed: _busy ? null : _paste,
                  icon: const Icon(Symbols.content_paste_rounded),
                ),
                IconButton(
                  tooltip: _obscure ? 'Show' : 'Hide',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure
                        ? Symbols.visibility_rounded
                        : Symbols.visibility_off_rounded,
                  ),
                ),
              ],
            ),
          ),
          onSubmitted: (_) => _next(),
        ),
      ],
    );
  }
}

// endregion

// region step 3: install

/// What the wizard installs, one after another.
enum _Item {
  workers('Workers deployment'),
  pages('Pages deployment'),
  warp('WARP registration'),
  masque('MASQUE registration'),
  aether('Aether identities');

  final String label;
  const _Item(this.label);
}

enum _Status { waiting, running, done, failed, skipped }

class _Row {
  _Status status = _Status.waiting;
  String? message;

  /// It failed to reach the server (Tor may help), rather than being refused.
  bool network = false;
}

/// The Tor bridges the build embedded for "Retry with Tor" (assets/tor/bridges.json, written by
/// scripts/fetch_tor_bridges.sh), or null without them. Only the wizard uses them.
Future<List<String>?> _embeddedBridges() async {
  try {
    final json = jsonDecode(
      await rootBundle.loadString('assets/tor/bridges.json'),
    ) as Map;
    final bridges = (json['bridges'] as List).whereType<String>().toList();
    return bridges.isEmpty ? null : bridges;
  } catch (_) {
    return null;
  }
}

class _InstallStep extends StatefulWidget {
  final CheckedToken token;
  final bool addingAccount;
  final VoidCallback onBack;

  /// Called once installing starts (no going back after that).
  final VoidCallback onStarted;

  /// Called when every item is done, or the failed ones were skipped.
  final void Function(Map<_Item, _Row> rows) onDone;
  const _InstallStep({
    required this.token,
    required this.addingAccount,
    required this.onBack,
    required this.onStarted,
    required this.onDone,
  });

  @override
  State<_InstallStep> createState() => _InstallStepState();
}

class _InstallStepState extends State<_InstallStep> {
  late CfAccount _account = widget.token.accounts.first;

  /// The account's UUID, in both deployments' ENV.
  final _uuid = generateUuid();

  /// What's deployed so far: the account is saved only once it has both.
  final _deployed = <WorkerType, Deployment>{};
  bool _saved = false;

  /// Adding an account only deploys; WARP and MASQUE belong to the device.
  late final _rows = {
    for (final i in _Item.values)
      if (!widget.addingAccount || i == _Item.workers || i == _Item.pages)
        i: _Row(),
  };
  bool _started = false;
  bool _busy = false;
  List<String>? _bridges;

  /// Tor's bootstrap progress while "Retry with Tor" connects.
  int? _torProgress;
  String? _torError;

  @override
  void initState() {
    super.initState();
    _embeddedBridges().then((b) {
      if (mounted) {
        setState(() => _bridges = b);
      }
    });
  }

  Iterable<_Item> get _failed => [
    for (final e in _rows.entries)
      if (e.value.status == _Status.failed) e.key,
  ];

  Future<void> _install(_Item item) async {
    final row = _rows[item]!;
    final state = AppScope.read(context);
    setState(() {
      row
        ..status = _Status.running
        ..message = null
        ..network = false;
    });
    try {
      switch (item) {
        case _Item.workers || _Item.pages:
          final type = item == _Item.workers
              ? WorkerType.workers
              : WorkerType.pages;
          _deployed[type] = await state.deployFresh(
            token: widget.token.token,
            accountId: _account.id,
            type: type,
            uuid: _uuid,
          );
        case _Item.warp:
          await state.renewWarpAccount();
        case _Item.masque:
          await state.renewMasqueAccount();
        case _Item.aether:
          await state.ensureAetherIdentitiesRegistered();
      }
      row.status = _Status.done;
    } catch (e) {
      row
        ..status = _Status.failed
        ..network = isNetworkError(e)
        ..message = isNetworkError(e)
            ? "Can't reach the server"
            : (e is StateError ? e.message : '$e');
    }
    if (mounted) {
      setState(() {});
    }
  }

  /// Installs [items] side by side; when nothing failed, moves on.
  Future<void> _run(Iterable<_Item> items) async {
    if (!_started) {
      _started = true;
      widget.onStarted();
      // First run: keep the wizard on screen until its last page, though things now exist.
      if (!widget.addingAccount) {
        AppScope.read(context).setSetupInProgress(true);
      }
    }
    setState(() => _busy = true);
    final pending = items.toList();
    // Aether reuses the WARP and MASQUE endpoints registered above, so it must run last.
    final installAetherLast = pending.remove(_Item.aether);
    await Future.wait([for (final item in pending) _install(item)]);
    if (installAetherLast) await _install(_Item.aether);
    if (!mounted) {
      return;
    }
    // The account is added only with both its workers deployed.
    if (!_saved && _deployed.length == WorkerType.values.length) {
      try {
        await AppScope.read(context).addCfAccount(
          token: widget.token.token,
          email: widget.token.email,
          account: _account,
          uuid: _uuid,
          deployments: _deployed.values.toList(),
        );
        _saved = true;
      } catch (e) {
        _rows[_Item.workers]!
          ..status = _Status.failed
          ..message = '$e';
      }
      if (!mounted) {
        return;
      }
    }
    setState(() => _busy = false);
    if (_failed.isEmpty) {
      widget.onDone(_rows);
    }
  }

  /// Starts Tor with the embedded bridges, then retries the failed items through it.
  Future<void> _retryWithTor() async {
    setState(() {
      _busy = true;
      _torProgress = 0;
      _torError = null;
    });
    try {
      final port = await VpnChannel.startSetupTor(_bridges!);
      var last = -1;
      var since = DateTime.now();
      while (true) {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!mounted) {
          return;
        }
        final status = await VpnChannel.setupTorStatus();
        if (!status.running) throw StateError(status.error ?? 'Tor stopped');
        if (status.progress != last) {
          last = status.progress;
          since = DateTime.now();
        }
        setState(() => _torProgress = status.progress);
        if (status.progress >= 100) {
          break;
        }
        if (DateTime.now().difference(since) > const Duration(minutes: 2)) {
          throw StateError("Tor couldn't connect with the built-in bridges");
        }
      }
      setState(() => _torProgress = null);
      await CloudflareClient.viaTor(port, () => _run(_failed));
    } catch (e) {
      if (mounted) {
        setState(() {
          _torError = e is StateError ? e.message : '$e';
          _torProgress = null;
          _busy = false;
        });
      }
    } finally {
      await VpnChannel.stopSetupTor();
    }
  }

  /// Skips what failed. Half a worker deployment isn't kept: what did deploy is deleted from
  /// Cloudflare again (best effort), and the account isn't added.
  Future<void> _skip() async {
    if (!_saved && _deployed.isNotEmpty) {
      setState(() => _busy = true);
      await AppScope.read(context)
          .deleteFresh(
            token: widget.token.token,
            accountId: _account.id,
            deployments: _deployed.values.toList(),
          )
          .catchError((_) {});
      _deployed.clear();
      if (!mounted) {
        return;
      }
      for (final item in [_Item.workers, _Item.pages]) {
        if (_rows[item]?.status == _Status.done) {
          _rows[item]!.status = _Status.skipped;
        }
      }
    }
    for (final item in _failed.toList()) {
      _rows[item]!.status = _Status.skipped;
    }
    widget.onDone(_rows);
  }

  @override
  void dispose() {
    VpnChannel.stopSetupTor();
    super.dispose();
  }

  Widget _rowTile(BuildContext context, _Item item, _Row row) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final icon = switch (row.status) {
      _Status.waiting when item == _Item.aether && _started && _busy =>
        const SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: Color(0xFF16D9B1),
          ),
        ),
      _Status.waiting => const Icon(
        Symbols.radio_button_unchecked_rounded,
        color: Color(0xFF58748D),
      ),
      _Status.running => const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: Color(0xFF16D9B1),
        ),
      ),
      _Status.done => const Icon(
        Symbols.check_circle_rounded,
        color: Color(0xFF16D9A8),
        fill: 1,
      ),
      _Status.failed => const Icon(
        Symbols.cancel_rounded,
        color: Color(0xFFFF647C),
        fill: 1,
      ),
      _Status.skipped => const Icon(
        Symbols.do_not_disturb_on_rounded,
        color: Color(0xFF58748D),
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          icon,
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.label,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: const Color(0xFFDCE9F4),
                  ),
                ),
                if (row.message != null)
                  Text(
                    row.message!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = widget.token.accounts;
    final failed = _failed.toList();
    final canContinueWithoutRegistration =
        !widget.addingAccount &&
        _saved &&
        failed.any((i) => i == _Item.warp || i == _Item.masque) &&
        failed.every(
          (i) => i == _Item.warp || i == _Item.masque || i == _Item.aether,
        ) &&
        failed.any((i) => _rows[i]!.network);
    final offerTor =
        defaultTargetPlatform == TargetPlatform.android &&
        _bridges != null &&
        failed.any((i) => _rows[i]!.network);
    final List<Widget> buttons;
    if (!_started) {
      buttons = [
        TextButton(onPressed: widget.onBack, child: const Text('Back')),
        const Spacer(),
        FilledButton.icon(
          autofocus: TvMode.enabled,
          onPressed: () => _run(_rows.keys),
          icon: const Icon(Symbols.cloud_upload_rounded),
          label: const Text('Install'),
        ),
      ];
    } else if (!_busy && failed.isNotEmpty) {
      // One set of choices for whatever failed.
      buttons = [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canContinueWithoutRegistration) ...[
                Center(
                  child: TextButton(
                    onPressed: _skip,
                    child: const Text('Continue'),
                  ),
                ),
                const SizedBox(height: 8),
              ] else if (!failed.contains(_Item.aether) || _isAndroid) ...[
                Center(
                  child: TextButton(
                    onPressed: _skip,
                    child: const Text('Skip for now'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  if (offerTor) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _retryWithTor,
                        child: const Text('Retry with Tor'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ] else
                    const Spacer(),
                  Expanded(
                    child: FilledButton(
                      autofocus: TvMode.enabled,
                      onPressed: () => _run(failed),
                      child: const Text('Retry'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ];
    } else {
      buttons = const [];
    }
    return _StepLayout(
      title: _isAndroid
          ? 'Building your Server'
          : 'Building your private server',
      buttons: buttons,
      children: [
        Text(
          widget.addingAccount
              ? 'Your proxy will be deployed to Cloudflare as a Worker and a Pages project.'
              : 'Sit tight — this usually takes a minute or two.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFFA8BBCD), fontSize: 15),
        ),
        if (!widget.addingAccount) ...[
          const SizedBox(height: 10),
          const Text(
            'You might need a VPN to register WARP',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFFF5252),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        SizedBox(height: _isAndroid ? 64 : 24),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF0B1928),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF124A50)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (accounts.length > 1 && !_started) ...[
                DropdownMenu<CfAccount>(
                  initialSelection: _account,
                  expandedInsets: EdgeInsets.zero,
                  label: const Text('Cloudflare account'),
                  dropdownMenuEntries: [
                    for (final a in accounts)
                      DropdownMenuEntry(value: a, label: a.name),
                  ],
                  onSelected: (a) {
                    if (a != null) {
                      setState(() => _account = a);
                    }
                  },
                ),
                const SizedBox(height: 8),
              ],
              for (final MapEntry(key: item, value: row) in _rows.entries)
                _rowTile(context, item, row),
              if (_torProgress case final progress?) ...[
                const SizedBox(height: 12),
                Text(
                  'Connecting through Tor… $progress%',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: progress / 100),
              ],
              if (_torError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _torError!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              if (!_busy && failed.any((i) => _rows[i]!.network)) ...[
                const SizedBox(height: 12),
                Text(
                  canContinueWithoutRegistration
                      ? 'Connect to a VPN, or click Continue to finish setup. You can register WARP and MASQUE later from inside NotDev VPN.'
                      : "Some steps couldn't reach the server. Connect through another VPN or proxy and retry"
                            '${offerTor ? ', retry through Tor' : ''}, or skip them and finish later from Settings.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                ),
              ],
              if (!_busy &&
                  failed.any(
                    (i) =>
                        (i == _Item.workers || i == _Item.pages) &&
                        !_rows[i]!.network,
                  )) ...[
                const SizedBox(height: 12),
                Text(
                  'Workers could not be deployed. Please check your Cloudflare account or use another account.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_started && !_busy && failed.isEmpty) ...[
          const SizedBox(height: 18),
          const LinearProgressIndicator(
            value: 1,
            minHeight: 5,
            color: Color(0xFF16D9B1),
            backgroundColor: Color(0xFF203448),
          ),
        ] else if (_busy) ...[
          const SizedBox(height: 18),
          const LinearProgressIndicator(
            minHeight: 5,
            color: Color(0xFF16D9B1),
            backgroundColor: Color(0xFF203448),
          ),
        ],
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Please keep the app open while we set things up.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF8299AE), fontSize: 12),
            ),
          ),
      ],
    );
  }
}

// endregion

// region done

class _DoneStep extends StatelessWidget {
  final Map<_Item, _Row> rows;
  final bool addingAccount;
  const _DoneStep({required this.rows, required this.addingAccount});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    final skipped = [
      for (final e in rows.entries)
        if (e.value.status == _Status.skipped) e.key,
    ];
    final deploySkipped = skipped.any(
      (i) => i == _Item.workers || i == _Item.pages,
    );
    final registerSkipped = skipped.any(
      (i) => i == _Item.warp || i == _Item.masque,
    );
    return _StepLayout(
      title: skipped.isEmpty ? "You're all set" : 'Almost done',
      buttons: skipped.isEmpty
          ? const []
          : [
              Center(
                child: SizedBox(
                  width: 320,
                  child: addingAccount
                      ? _GradientActionButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('DONE'),
                        )
                      : _GradientActionButton(
                          onPressed: state.finishSetup,
                          child: const Text('START USING NOTDEV VPN'),
                        ),
                ),
              ),
            ],
      children: [
        if (skipped.isEmpty) ...[
          const SizedBox(height: 4),
          const Center(
            child: CircleAvatar(
              radius: 39,
              backgroundColor: Color(0xFF16D9B1),
              child: Icon(
                Symbols.check_rounded,
                color: Color(0xFF05202A),
                size: 42,
                weight: 700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Your private connection is live. Welcome aboard.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFFA8BBCD), fontSize: 15),
          ),
          SizedBox(height: _isAndroid ? 20 : 18),
          Center(
            child: SizedBox(
              width: 320,
              child: addingAccount
                  ? _GradientActionButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('DONE'),
                    )
                  : _GradientActionButton(
                      onPressed: state.finishSetup,
                      child: const Text('START USING NOTDEV VPN'),
                    ),
            ),
          ),
        ],
        if (skipped.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1928),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFF124A50)),
            ),
            child: Column(
              children: [
                for (final MapEntry(key: item, value: row) in rows.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        row.status == _Status.done
                            ? const Icon(
                                Symbols.check_circle_rounded,
                                color: Color(0xFF16D9A8),
                                fill: 1,
                              )
                            : const Icon(
                                Symbols.do_not_disturb_on_rounded,
                                color: Color(0xFF58748D),
                              ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            row.status == _Status.done
                                ? item.label
                                : '${item.label} (skipped)',
                            style: const TextStyle(color: Color(0xFFDCE9F4)),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (skipped.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            "These protocols will be available once you finish setting them up:",
            style: TextStyle(color: Color(0xFFDCE9F4)),
          ),
          if (deploySkipped)
            const Text(
              '• Worker: add a Cloudflare account in Settings → VLESS → Cloudflare accounts.',
              style: TextStyle(color: Color(0xFFA8BBCD)),
            ),
          if (registerSkipped)
            const Text(
              '• WARP / MASQUE: Settings → Warp or Masque → Register.',
              style: TextStyle(color: Color(0xFFA8BBCD)),
            ),
          if (!addingAccount)
            const Text(
              'Psiphon, Tor and Serverless work without them.',
              style: TextStyle(color: Color(0xFFA8BBCD)),
            ),
        ],
      ],
    );
  }
}

// endregion
