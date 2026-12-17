import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/password_rule.dart';
import '../../core/state.dart';
import '../../core/user_store.dart';
import '../../core/widgets.dart';

/// Sign in (POST /api/auth/login). There is no self-registration: the System Administrator creates
/// every account on the Users page, with its role and department.
class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key});
  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final _loginForm = GlobalKey<FormState>();

  // sign in
  final _username = TextEditingController();
  final _pw = TextEditingController();

  late final _server = TextEditingController(text: ref.read(apiBaseProvider));

  // expired password (administrators): change it here, then sign in with the new one
  final _changeForm = GlobalKey<FormState>();
  final _newPw = TextEditingController();
  final _newPw2 = TextEditingController();
  bool _mustChange = false;

  bool _showPw = false;
  bool _busy = false;
  String? _error;
  String? _serverStatus;
  bool _serverOk = false, _testing = false;

  @override
  void dispose() {
    for (final c in [_username, _pw, _server, _newPw, _newPw2]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  static String _str(dynamic v) => v == null ? '' : '$v';

  // ------------------------------------------------------------ sign in
  Future<void> _signIn() async {
    // After an expired password is changed the sign-in form is not on screen yet, so skip validation then.
    if (_busy || _loginForm.currentState?.validate() == false) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final base = _server.text.trim();
      final r = await ApiClient(base).post('/api/auth/login', body: {
        'username': _username.text.trim(),
        'password': _pw.text,
      });
      final j = Map<String, dynamic>.from(r as Map);
      final token = _str(j['accessToken']);
      if (token.isEmpty) throw ApiException('The server did not return an access token.');
      final code = _str(j['role']);
      final name = '${_str(j['firstName'])} ${_str(j['lastName'])}'.trim();
      final expires = j['expiresIn'] is num ? (j['expiresIn'] as num).toInt() : 86400;

      ref.read(apiBaseProvider.notifier).set(base);
      ref.read(sessionProvider.notifier).login(
        name: name.isEmpty ? _str(j['username']) : name,
        role: appRoleFor(code),
        roleCode: code,
        userId: j['userId'] is num ? (j['userId'] as num).toInt() : 0,
        username: _str(j['username']),
        token: token,
        expiresInSeconds: expires,
        department: _str(j['department']),
        passwordExpiresInDays: j['passwordExpiresInDays'] is num ? (j['passwordExpiresInDays'] as num).toInt() : null,
      );
      if (!mounted) return;
      context.go('/app/dashboard');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code == 'PASSWORD_EXPIRED') {
          _mustChange = true;
          _error = null;
          return;
        }
        _error = switch (e.status) {
          _ when e.code == 'TOO_MANY_DEVICES' => e.message,
          401 => 'Incorrect username or password.',
          403 => 'This account is not active, or it is locked. Ask the System Administrator.',
          _ => e.message,
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------ expired password
  Future<void> _changeExpired() async {
    if (_busy || !_changeForm.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiClient(_server.text.trim()).post('/api/auth/change-password', body: {
        'username': _username.text.trim(),
        'currentPassword': _pw.text,
        'newPassword': _newPw.text,
      });
      _pw.text = _newPw.text;
      _newPw.clear();
      _newPw2.clear();
      setState(() {
        _mustChange = false;
        _busy = false;
      });
      await _signIn();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _changeExpiredForm(BuildContext c, ThemeData t) => Form(
        key: _changeForm,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Change your password', style: t.textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text('Administrator passwords must be changed every 60 days. Choose a new password for '
              '${_username.text.trim()} to continue.'),
          const SizedBox(height: 16),
          TextFormField(
            controller: _newPw,
            obscureText: !_showPw,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: 'New password',
              helperText: kPasswordRule,
              helperMaxLines: 2,
              prefixIcon: const Icon(Icons.lock_reset_rounded),
              suffixIcon: _pwToggle(),
            ),
            validator: (v) {
              final p = passwordProblem(v ?? '');
              if (p != null) return p;
              if (v == _pw.text) return 'Choose a password different from the old one.';
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _newPw2,
            obscureText: !_showPw,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Type the new password again', prefixIcon: Icon(Icons.lock_outline_rounded)),
            validator: (v) => v != _newPw.text ? 'The two passwords are different.' : null,
            onFieldSubmitted: (_) => _changeExpired(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: t.colorScheme.error)),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 8, children: [
            FilledButton(
              style: ctaStyle(c),
              onPressed: _busy ? null : _changeExpired,
              child: Text(_busy ? 'Saving...' : 'Change password and sign in'),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _mustChange = false),
              child: const Text('Back'),
            ),
          ]),
        ]),
      );

  // ------------------------------------------------------ server address
  Future<void> _testServer() async {
    setState(() {
      _testing = true;
      _serverStatus = null;
    });
    try {
      await ApiClient(_server.text).ping();
      setState(() {
        _serverOk = true;
        _serverStatus = 'Connected. The server is reachable.';
      });
    } catch (e) {
      setState(() {
        _serverOk = false;
        _serverStatus = '$e';
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  // ---------------------------------------------------------------- UI
  Widget _pwToggle() => IconButton(
    tooltip: _showPw ? 'Hide password' : 'Show password',
    onPressed: () => setState(() => _showPw = !_showPw),
    icon: Icon(_showPw ? Icons.visibility_off_rounded : Icons.visibility_rounded),
  );

  Widget _signInForm(BuildContext c, ThemeData t) => Form(
    key: _loginForm,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Welcome back', style: t.textTheme.headlineMedium),
      const SizedBox(height: 4),
      const Text('Sign in to manage requisitions'),
      const SizedBox(height: 16),
      TextFormField(
        controller: _username,
        autocorrect: false,
        enabled: !_busy,
        decoration: const InputDecoration(labelText: 'Username', prefixIcon: Icon(Icons.person_outline_rounded)),
        validator: _required,
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _pw,
        obscureText: !_showPw,
        enabled: !_busy,
        decoration: InputDecoration(
          labelText: 'Password',
          prefixIcon: const Icon(Icons.lock_outline_rounded),
          suffixIcon: _pwToggle(),
        ),
        validator: _required,
        onFieldSubmitted: (_) => _signIn(),
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(_error!, style: TextStyle(color: t.colorScheme.error)),
      ],
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: ctaStyle(c),
          onPressed: _busy ? null : _signIn,
          child: Text(_busy ? 'Signing in...' : 'Sign in'),
        ),
      ),
      const SizedBox(height: 12),
      const Text('No account? Ask the System Administrator to create one for you.'),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(children: [
                const Align(alignment: Alignment.centerRight, child: AppearanceMenuButton()),
                const LogoBadge(size: 96),
                const SizedBox(height: 16),
                Panel(
                  padding: const EdgeInsets.all(24),
                  child: Builder(builder: (c) {
                    final t = Theme.of(c);
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (_mustChange) _changeExpiredForm(c, t) else _signInForm(c, t),
                      const Divider(height: 32),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Server address'),
                        subtitle: const Text('Where the backend is running'),
                        children: [
                          TextFormField(
                            controller: _server,
                            decoration: const InputDecoration(
                                labelText: 'Server address', prefixIcon: Icon(Icons.dns_rounded)),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: _testing ? null : _testServer,
                              icon: const Icon(Icons.wifi_tethering_rounded),
                              label: Text(_testing ? 'Testing...' : 'Test connection'),
                            ),
                          ),
                          if (_serverStatus != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(_serverStatus!,
                                  style: TextStyle(color: _serverOk ? t.colorScheme.tertiary : t.colorScheme.error)),
                            ),
                        ],
                      ),
                    ]);
                  }),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}