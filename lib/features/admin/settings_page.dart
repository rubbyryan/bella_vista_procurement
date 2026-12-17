import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/password_rule.dart';
import '../../core/role_guide.dart';
import '../roles/roles_page.dart' show RoleCard;
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});
  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final _server = TextEditingController(text: ref.read(apiBaseProvider));

  @override
  void dispose() {
    _server.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Settings',
      subtitle: 'Me > Appearance',
      children: [
        Panel(
          title: 'Profile',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(me.name),
            Text(me.roleTitle),
            if (me.department.isNotEmpty) Text('Department: ${me.department}'),
            const SizedBox(height: 8),
            const Text('This name is sent with every action so the record shows who did it.'),
          ]),
        ),
        if (guideForCode(ref.watch(sessionProvider)?.roleCode ?? '') case final g?)
          RoleCard(g, showAccounts: false),
        const _PasswordPanel(),
        const _DevicesPanel(),
        Panel(
          title: 'Appearance',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Choose how the app looks on this device.'),
            const SizedBox(height: 12),
            const SingleChildScrollView(scrollDirection: Axis.horizontal, child: AppearancePicker()),
          ]),
        ),
        Panel(
          title: 'Server',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: _server, decoration: const InputDecoration(labelText: 'Server address')),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              FilledButton(
                onPressed: () {
                  ref.read(apiBaseProvider.notifier).set(_server.text);
                  refreshAll(ref);
                  snack(context, 'Saved. Data will reload from ${_server.text.trim()}.');
                },
                child: const Text('Save'),
              ),
              OutlinedButton(
                onPressed: () => ref.read(sessionProvider.notifier).signOut(),
                child: const Text('Sign out'),
              ),
            ]),
          ]),
        ),
      ],
    );
  }
}

/// Change my password. The server then signs the account out on every device, so the user signs in again.
class _PasswordPanel extends ConsumerStatefulWidget {
  const _PasswordPanel();
  @override
  ConsumerState<_PasswordPanel> createState() => _PasswordPanelState();
}

class _PasswordPanelState extends ConsumerState<_PasswordPanel> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _show = false, _busy = false, _open = false;

  @override
  void dispose() {
    for (final c in [_current, _next, _again]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final me = ref.read(sessionProvider)!;
    setState(() => _busy = true);
    final ok = await act(context, ref,
        () => ref.read(repoProvider).changePassword(me.username, _current.text, _next.text),
        'Password changed. Please sign in with the new password.');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) ref.read(sessionProvider.notifier).logout(); // the server already ended every sign-in
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final days = me.passwordDaysLeft;
    return Panel(
      title: 'Password',
      trailing: _open ? null : OutlinedButton(onPressed: () => setState(() => _open = true), child: const Text('Change password')),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(days == null
            ? 'Changing your password signs you out on every device.'
            : 'Administrator passwords expire every 60 days. Yours expires in ${days <= 0 ? 'less than a day' : '$days day${days == 1 ? '' : 's'}'}.'),
        if (_open)
          Form(
            key: _form,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SizedBox(height: 12),
                TextFormField(
                  controller: _current,
                  obscureText: !_show,
                  decoration: InputDecoration(
                    labelText: 'Current password',
                    suffixIcon: IconButton(
                      tooltip: _show ? 'Hide passwords' : 'Show passwords',
                      onPressed: () => setState(() => _show = !_show),
                      icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                    ),
                  ),
                  validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _next,
                  obscureText: !_show,
                  decoration: const InputDecoration(labelText: 'New password', helperText: kPasswordRule, helperMaxLines: 2),
                  validator: (v) {
                    final p = passwordProblem(v ?? '');
                    if (p != null) return p;
                    if (v == _current.text) return 'Choose a password different from the current one.';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _again,
                  obscureText: !_show,
                  decoration: const InputDecoration(labelText: 'Type the new password again'),
                  validator: (v) => v != _next.text ? 'The two passwords are different.' : null,
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 12, children: [
                  FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving...' : 'Save new password')),
                  TextButton(onPressed: _busy ? null : () => setState(() => _open = false), child: const Text('Cancel')),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Devices this account is signed in on (at most 3). Signing one out frees a place.
class _DevicesPanel extends ConsumerWidget {
  const _DevicesPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(mySessionsP);
    return Panel(
      title: 'Signed-in devices',
      trailing: RefreshAction(watching: [mySessionsP], onPressed: () => ref.invalidate(mySessionsP)),
      child: AsyncBody<List<DeviceSession>>(
        value: data,
        onRetry: () => ref.invalidate(mySessionsP),
        builder: (list) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('An account can be signed in on at most 3 devices at a time. '
              'Sign out devices you no longer use, so you can sign in elsewhere.'),
          const SizedBox(height: 8),
          for (final s in list)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(s.current ? Icons.devices_rounded : Icons.computer_rounded),
              title: Text('${s.deviceLabel}${s.current ? ' (this device)' : ''}'),
              subtitle: Text([
                if (s.ip.isNotEmpty) s.ip,
                if (s.createdAt != null) 'signed in ${stamp(s.createdAt!)}',
                if (s.lastSeenAt != null) 'last used ${stamp(s.lastSeenAt!)}',
              ].join(' | ')),
              trailing: s.current
                  ? null
                  : TextButton(
                      onPressed: () async {
                        if (!await confirmDialog(context,
                            title: 'Sign out ${s.deviceLabel}?',
                            message: 'That device will have to sign in again.',
                            confirmLabel: 'Sign out')) {
                          return;
                        }
                        if (!context.mounted) return;
                        await act(context, ref, () => ref.read(repoProvider).endSession(s.id), 'Device signed out.');
                        ref.invalidate(mySessionsP);
                      },
                      child: const Text('Sign out'),
                    ),
            ),
        ]),
      ),
    );
  }
}
