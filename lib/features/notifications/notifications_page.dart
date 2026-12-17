import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// What is waiting for me: the system tells the next person in the chain when a document reaches them
/// (correction 16 / 23). Opening one marks it read and goes to the document.
class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(notificationsP);
    final unread = data.valueOrNull?.where((n) => n.unread).length ?? 0;
    return PageBody(
      title: 'Notifications',
      subtitle: 'Documents that need you, and news about the ones you raised.',
      actions: [
        if (unread > 0)
          OutlinedButton.icon(
            style: canvasOutlined(context),
            onPressed: () => act(context, ref, () => ref.read(repoProvider).markAllNotificationsRead(), 'All marked as read.'),
            icon: const Icon(Icons.done_all_rounded),
            label: const Text('Mark all read'),
          ),
        RefreshAction(
          watching: [notificationsP],
          label: 'Refresh',
          onPressed: () {
            ref.invalidate(notificationsP);
            ref.invalidate(unreadP);
          },
        ),
      ],
      children: [
        AsyncBody<List<AppNotification>>(
          value: data,
          onRetry: () => ref.invalidate(notificationsP),
          builder: (list) => Panel(
            child: list.isEmpty
                ? const Padding(padding: EdgeInsets.all(16), child: Text('Nothing yet. You will be told here when something needs you.'))
                : Column(children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _Row(list[i]),
                    ],
                  ]),
          ),
        ),
      ],
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row(this.n);
  final AppNotification n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      leading: Icon(n.unread ? Icons.circle : Icons.circle_outlined,
          size: 12, color: n.unread ? t.colorScheme.primary : t.colorScheme.outline),
      title: Text(n.title, style: TextStyle(fontWeight: n.unread ? FontWeight.w700 : FontWeight.w400)),
      subtitle: Text([if (n.body.isNotEmpty) n.body, if (n.createdAt != null) stamp(n.createdAt!)].join('\n')),
      isThreeLine: n.body.isNotEmpty,
      trailing: n.link.isEmpty ? null : const Icon(Icons.chevron_right_rounded),
      onTap: () async {
        if (n.unread) {
          try {
            await ref.read(repoProvider).markNotificationRead(n.id);
          } catch (_) {
            // still open the document
          }
          ref.invalidate(notificationsP);
          ref.invalidate(unreadP);
        }
        if (n.link.startsWith('/app/') && context.mounted) context.go(n.link);
      },
    );
  }
}
