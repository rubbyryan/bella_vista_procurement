import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Who did what and when (correction 21): every change made through the system, sign-ins and
/// refused sign-ins. Read-only; nobody can edit or delete an entry.
class AuditPage extends ConsumerStatefulWidget {
  const AuditPage({super.key});
  @override
  ConsumerState<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends ConsumerState<AuditPage> {
  final _user = TextEditingController();
  final _text = TextEditingController();
  String _resource = '';
  late DateTime _from = DateTime.now().subtract(const Duration(days: 7));
  DateTime _to = DateTime.now();
  int _page = 0;
  Future<AuditResults>? _load;

  static const _areas = {
    '': 'Everything',
    'auth': 'Sign-ins',
    'requisitions': 'Requisitions',
    'purchase-requests': 'Purchase requests',
    'purchase-orders': 'Purchase orders',
    'grvs': 'Deliveries (GRVs)',
    'payment-vouchers': 'Payment vouchers',
    'hp4': 'HP4 postings',
    'advances': 'Advances',
    'petty-cash': 'Petty cash',
    'stock-issues': 'Stock issues',
    'stock-movements': 'Stock movements',
    'items': 'Items',
    'users': 'Users',
    'sessions': 'Signed-in devices',
    'departments': 'Departments',
    'categories': 'Categories',
    'stock-locations': 'Store locations',
    'holidays': 'Holidays',
  };

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _user.dispose();
    _text.dispose();
    super.dispose();
  }

  void _search({int page = 0}) {
    setState(() {
      _page = page;
      _load = ref.read(repoProvider).audit(
            username: _user.text,
            resource: _resource,
            text: _text.text,
            from: _from,
            to: _to,
            page: page,
          );
    });
  }

  Future<void> _pick(bool start) async {
    final d = await showDatePicker(
      context: context,
      initialDate: start ? _from : _to,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (d == null) return;
    setState(() => start ? _from = d : _to = d);
    _search();
  }

  @override
  Widget build(BuildContext context) {
    return PageBody(
      title: 'Audit trail',
      subtitle: 'Every change made in the system: who, what, when and from where.',
      actions: [
        OutlinedButton.icon(
          style: canvasOutlined(context),
          onPressed: () => _search(page: _page),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Refresh'),
        ),
      ],
      children: [
        Panel(
          child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 200,
              child: TextField(
                controller: _user,
                decoration: const InputDecoration(isDense: true, labelText: 'Username', prefixIcon: Icon(Icons.person_search_rounded)),
                onSubmitted: (_) => _search(),
              ),
            ),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                value: _resource,
                isDense: true,
                decoration: const InputDecoration(labelText: 'Area'),
                items: [for (final e in _areas.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) {
                  _resource = v ?? '';
                  _search();
                },
              ),
            ),
            SizedBox(
              width: 220,
              child: TextField(
                controller: _text,
                decoration: const InputDecoration(isDense: true, labelText: 'Action or reference', prefixIcon: Icon(Icons.search_rounded)),
                onSubmitted: (_) => _search(),
              ),
            ),
            OutlinedButton.icon(onPressed: () => _pick(true), icon: const Icon(Icons.event_rounded), label: Text('From ${dmy(_from)}')),
            OutlinedButton.icon(onPressed: () => _pick(false), icon: const Icon(Icons.event_rounded), label: Text('To ${dmy(_to)}')),
            FilledButton(onPressed: _search, child: const Text('Search')),
          ]),
        ),
        FutureBuilder<AuditResults>(
          future: _load,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Panel(child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())));
            }
            if (snap.hasError) {
              final e = snap.error;
              return Panel(
                child: Text(e is ApiException ? e.message : '$e', style: TextStyle(color: Theme.of(context).colorScheme.error)),
              );
            }
            final p = snap.data!;
            return Panel(
              title: '${p.total} entr${p.total == 1 ? 'y' : 'ies'}',
              trailing: p.pages <= 1
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: 'Newer',
                        onPressed: _page == 0 ? null : () => _search(page: _page - 1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text('Page ${_page + 1} of ${p.pages}'),
                      IconButton(
                        tooltip: 'Older',
                        onPressed: _page + 1 >= p.pages ? null : () => _search(page: _page + 1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ]),
              child: p.entries.isEmpty
                  ? const Text('Nothing recorded for this search.')
                  : Column(children: [
                      for (var i = 0; i < p.entries.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _EntryRow(p.entries[i]),
                      ],
                    ]),
            );
          },
        ),
      ],
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow(this.e);
  final AuditEntry e;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final who = e.username.isEmpty ? 'Unknown' : e.username;
    final what = [e.action, if (e.resourceId.isNotEmpty) '#${e.resourceId}'].join(' ');
    final where = [if (e.ip.isNotEmpty) e.ip, if (e.device.isNotEmpty) deviceName(e.device)].join(' | ');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(e.failed ? Icons.block_rounded : Icons.check_circle_outline_rounded,
          color: e.failed ? t.colorScheme.error : t.colorScheme.tertiary),
      title: Text('$who: $what'),
      subtitle: Text([
        if (e.at != null) '${dmy(e.at!)} ${hm(e.at!)}',
        if (e.role.isNotEmpty) e.role.replaceAll('_', ' ').toLowerCase(),
        if (where.isNotEmpty) where,
        if (e.failed) 'refused (${e.status})',
        if (e.detail.isNotEmpty) e.detail,
      ].join(' | ')),
    );
  }
}
