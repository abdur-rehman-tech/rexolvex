import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api.dart';
import '../core/icons.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'account_screens.dart';

/// First launch: three photos that explain the whole app.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  static const _pages = [
    ('faisal', 'Complaint not solved? Post it.', 'Electricity, gas, bank, NADRA, a university or an online store. Share what happened and see who has the same problem.'),
    ('karachi', 'We ask the company', 'Our team asks why it is not solved. Everyone sees who answers and who stays silent.'),
    ('lahore', 'See who solves and who does not', 'Posts become public numbers for every company: who replies, how fast, and what people say about the result.'),
  ];
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _pages.length - 1;
    final finish = context.read<AppSession>().finishOnboarding;
    return Scaffold(
      backgroundColor: context.c.card,
      body: Column(children: [
        Expanded(
          child: PageView.builder(
            controller: _controller,
            itemCount: _pages.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(flex: 6, child: Photo(_pages[i].$1)),
              Expanded(
                flex: 4,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (i == 0) const Padding(padding: EdgeInsets.only(bottom: 16), child: Brand()),
                    Text(_pages[i].$2, style: context.t.headlineMedium),
                    const SizedBox(height: 10),
                    Text(_pages[i].$3, style: context.t.bodyLarge?.copyWith(color: context.c.muted)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: Row(children: [
              for (var i = 0; i < _pages.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.only(right: 6),
                  width: i == _page ? 22 : 8,
                  height: 8,
                  decoration: BoxDecoration(color: i == _page ? context.c.green : context.c.line, borderRadius: BorderRadius.circular(4)),
                ),
              const Spacer(),
              if (!last) TextButton(onPressed: finish, child: const Text('Skip')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: last ? finish : () => _controller.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOut),
                child: Text(last ? 'Get started' : 'Next'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _AuthPage extends StatelessWidget {
  final String title, subtitle;
  final List<Widget> children;
  const _AuthPage({required this.title, required this.subtitle, required this.children});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Brand()),
        body: AutofillGroup(
          child: PageBody(padding: const EdgeInsets.fromLTRB(24, 20, 24, 32), children: [
            Text(title, style: context.t.headlineMedium),
            const SizedBox(height: 8),
            Text(subtitle, style: context.t.bodyLarge?.copyWith(color: context.c.muted)),
            const SizedBox(height: 26),
            ...children,
          ]),
        ),
      );
}

GoTrueClient get _auth => Supabase.instance.client.auth;
void _checkEmail(String e) {
  if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(e)) throw const AppError('Enter a valid email address.');
}

void _checkPassword(String p) {
  if (p.length < 8) throw const AppError('Use a password with at least 8 characters.');
}

/// Shown only when Google is turned on in Supabase, so nobody meets a button that does not work.
/// Google opens in the browser and comes back through the link pk.rexolvex.app://login-callback.
class _GoogleButton extends StatefulWidget {
  const _GoogleButton();
  @override
  State<_GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<_GoogleButton> {
  static bool _on = false;
  bool _waiting = false;
  late final StreamSubscription<AuthState> _sub;

  @override
  void initState() {
    super.initState();
    _sub = _auth.onAuthStateChange.listen((e) {
      if (!mounted || !_waiting || e.event != AuthChangeEvent.signedIn) return;
      _waiting = false;
      Navigator.of(context).popUntil((r) => r.isFirst);
    }, onError: (Object e) {
      if (!mounted || !_waiting) return;
      _waiting = false;
      toast(context, 'Google sign in did not finish. Please try again.');
    });
    if (!kIsWeb && !_on) {
      Api.googleOn().then((v) {
        if (mounted && v) setState(() => _on = true);
      });
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_on
      ? const SizedBox()
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BusyButton(
            label: 'Continue with Google',
            icon: AppIcons.google,
            outlined: true,
            onPressed: () async {
              _waiting = true;
              final ok = await attempt(context, () => _auth.signInWithOAuth(OAuthProvider.google, redirectTo: 'pk.rexolvex.app://login-callback', authScreenLaunchMode: LaunchMode.externalApplication));
              if (!ok) _waiting = false;
            },
          ),
          const SizedBox(height: 8),
          Text('By continuing you promise that your complaints will be true, and you accept the terms and privacy policy.', textAlign: TextAlign.center, style: context.t.bodySmall),
          const SizedBox(height: 16),
          Row(children: [
            const Expanded(child: Divider()),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('or use your email', style: context.t.bodySmall)),
            const Expanded(child: Divider()),
          ]),
          const SizedBox(height: 16),
        ]);
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController(), _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final nav = Navigator.of(context);
    final email = _email.text.trim();
    var unconfirmed = false;
    final ok = await attempt(context, () async {
      _checkEmail(email);
      try {
        await _auth.signInWithPassword(email: email, password: _password.text);
      } on AuthException catch (e) {
        if (!e.message.toLowerCase().contains('not confirmed')) rethrow;
        unconfirmed = true;
        await _auth.resend(type: OtpType.signup, email: email);
      }
    });
    if (!ok) return;
    if (unconfirmed) {
      nav.push(MaterialPageRoute(builder: (_) => CodeScreen(email: email)));
    } else {
      nav.popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) => _AuthPage(title: 'Sign in', subtitle: 'Track your complaints and confirm what was really solved.', children: [
        const _GoogleButton(),
        Field('Email', _email, type: TextInputType.emailAddress),
        Field('Password', _password, hidden: true),
        BusyButton(label: 'Sign in', onPressed: _submit),
        const SizedBox(height: 6),
        TextButton(onPressed: () => push(context, ResetScreen(email: _email.text.trim())), child: const Text('Forgot password?')),
        const Divider(height: 36),
        OutlinedButton(onPressed: () => push(context, const SignUpScreen()), child: const Text('Create an account')),
      ]);
}

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});
  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _name = TextEditingController(), _username = TextEditingController(), _email = TextEditingController(), _password = TextEditingController();
  int? _city;
  bool _agree = false;

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final nav = Navigator.of(context);
    final email = _email.text.trim();
    var needsCode = false;
    final ok = await attempt(context, () async {
      if (_name.text.trim().length < 2) throw const AppError('Enter your full name.');
      if (!await Api.usernameFree(_username.text.trim())) {
        throw const AppError('This username is taken or not allowed. Use 3 to 20 letters, numbers, dots or underscores.');
      }
      _checkEmail(email);
      _checkPassword(_password.text);
      if (_city == null) throw const AppError('Choose your city.');
      if (!_agree) throw const AppError('Please read and accept the terms.');
      final r = await _auth.signUp(email: email, password: _password.text, data: {'full_name': _name.text.trim(), 'username': _username.text.trim().toLowerCase(), 'city_id': '$_city'});
      needsCode = r.session == null;
    });
    if (!ok) return;
    needsCode ? nav.push(MaterialPageRoute(builder: (_) => CodeScreen(email: email))) : nav.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppSession>();
    return _AuthPage(title: 'Create an account', subtitle: 'People see your username. Your real name and email stay private.', children: [
      const _GoogleButton(),
      Field('Username', _username, hint: 'Example: ali_isb', helper: 'Shown on your posts. Do not use your full name if you want to stay private.'),
      Field('Full name', _name, helper: 'Used only in your letters'),
      Field('Email', _email, type: TextInputType.emailAddress),
      Field('Password', _password, hidden: true, helper: 'At least 8 characters'),
      SelectField(
        label: 'City',
        value: _city == null ? null : s.city(_city!).name,
        onTap: () async {
          final r = await pickOne(context, 'Your city', [for (final c in s.cities) Option(c.id, c.name, c.province)]);
          if (r != null) setState(() => _city = r.value);
        },
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _agree,
        onChanged: (v) => setState(() => _agree = v ?? false),
        title: const Text('My complaints will be true, and I accept the terms and privacy policy.'),
      ),
      Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => push(context, const PolicyScreen()), child: const Text('Read terms and privacy'))),
      const SizedBox(height: 10),
      BusyButton(label: 'Create account', onPressed: _submit),
    ]);
  }
}

/// Email code after sign up (only when "Confirm email" is on in Supabase).
class CodeScreen extends StatefulWidget {
  final String email;
  const CodeScreen({super.key, required this.email});
  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  final _code = TextEditingController();
  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _AuthPage(title: 'Check your email', subtitle: 'Enter the code we sent to ${widget.email}.', children: [
        Field('Code', _code, type: TextInputType.number),
        BusyButton(
          label: 'Confirm',
          onPressed: () async {
            final nav = Navigator.of(context);
            if (await attempt(context, () => _auth.verifyOTP(email: widget.email, token: _code.text.trim(), type: OtpType.signup))) {
              nav.popUntil((r) => r.isFirst);
            }
          },
        ),
        TextButton(
          onPressed: () => attempt(context, () => _auth.resend(type: OtpType.signup, email: widget.email), done: 'A new code is on its way.'),
          child: const Text('Send the code again'),
        ),
      ]);
}

class ResetScreen extends StatefulWidget {
  final String email;
  const ResetScreen({super.key, required this.email});
  @override
  State<ResetScreen> createState() => _ResetScreenState();
}

class _ResetScreenState extends State<ResetScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController(), _password = TextEditingController();
  bool _sent = false;

  @override
  void dispose() {
    for (final c in [_email, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _AuthPage(
        title: 'Reset your password',
        subtitle: _sent ? 'Enter the code from your email and a new password.' : 'We will email you a code.',
        children: [
          Field('Email', _email, type: TextInputType.emailAddress),
          if (_sent) ...[Field('Code', _code, type: TextInputType.number), Field('New password', _password, hidden: true, helper: 'At least 8 characters')],
          BusyButton(
            label: _sent ? 'Save new password' : 'Send code',
            onPressed: () async {
              final nav = Navigator.of(context);
              final email = _email.text.trim();
              if (!_sent) {
                final ok = await attempt(context, () async {
                  _checkEmail(email);
                  await _auth.resetPasswordForEmail(email);
                }, done: 'If this email has an account, a code is on its way.');
                if (ok && mounted) setState(() => _sent = true);
                return;
              }
              final ok = await attempt(context, () async {
                _checkPassword(_password.text);
                if (_auth.currentUser == null) await _auth.verifyOTP(email: email, token: _code.text.trim(), type: OtpType.recovery);
                await _auth.updateUser(UserAttributes(password: _password.text));
              }, done: 'Password changed. You are signed in.');
              if (ok) nav.popUntil((r) => r.isFirst);
            },
          ),
        ],
      );
}
