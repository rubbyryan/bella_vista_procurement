import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Every account's signed-in devices (correction 26: at most 3 per account). The administrator can
/// sign a device out, e.g. a lost phone or a shared computer someone forgot to sign out of.
class SessionsPage extends ConsumerStatefulWidget {
  const SessionsPage({super.key});
  @override
  ConsumerState<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends ConsumerState<SessionsPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(allSessionsP);
    return PageBody(
      title: 'Signed-in devices',
      subtitle: 'Each account may be signed in on 3 devices at a time. Signing a device out frees a place.',
      actions: [
        RefreshAction(watching: [allSessionsP], label: 'Refresh', onPressed: () => ref.invalidate(allSessionsP)),
      ],
      children: [
        AsyncBody<List<DeviceSession>>(
          value: data,
          onRetry: () => ref.invalidate(allSessionsP),
          builder: (all) {
            final q = _q.trim().toLowerCase();
            final list = all.where((s) => q.isEmpty || s.username.toLowerCase().contains(q)).toList();
            final byUser = <String, List<DeviceSession>>{};
            for (final s in list) {
              byUser.putIfAbsent(s.username, () => []).add(s);
            }
            return Panel(
              title: '${all.length} device${all.length == 1 ? '' : 's'} signed in',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    onChanged: (v) => setState(() => _q = v),
                    decoration: const InputDecoration(isDense: true, hintText: 'Find a username', prefixIcon: Icon(Icons.search_rounded)),
                  ),
                ),
                const SizedBox(height: 8),
                if (byUser.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Nobody is signed in.')),
                for (final e in byUser.entries) ...[
                  const Divider(),
                  Text('${e.key} (${e.value.length} of 3)', style: Theme.of(context).textTheme.titleSmall),
                  for (final s in e.value)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.computer_rounded),
                      title: Text(s.deviceLabel),
                      subtitle: Text([
                        if (s.ip.isNotEmpty) s.ip,
                        if (s.createdAt != null) 'signed in ${stamp(s.createdAt!)}',
                        if (s.lastSeenAt != null) 'last used ${stamp(s.lastSeenAt!)}',
                      ].join(' | ')),
                      trailing: TextButton(
                        style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: () async {
                          if (!await confirmDialog(context,
                              title: 'Sign ${s.username} out of ${s.deviceLabel}?',
                              message: 'That device will have to sign in again.',
                              confirmLabel: 'Sign out')) {
                            return;
                          }
                          if (!context.mounted) return;
                          await act(context, ref, () => ref.read(repoProvider).endSession(s.id), 'Device signed out.');
                        },
                        child: const Text('Sign out'),
                      ),
                    ),
                ],
              ]),
            );
          },
        ),
      ],
    );
  }
}
