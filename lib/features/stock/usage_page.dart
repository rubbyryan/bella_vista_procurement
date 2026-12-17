import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';

/// Usage rate per item, from the stock issued against requisitions, and what the coming weeks need
/// (correction of 17 December; PROC-003 s.3.1: hold a month's cover and requisition ahead).
class UsagePage extends ConsumerStatefulWidget {
  const UsagePage({super.key});

  @override
  ConsumerState<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends ConsumerState<UsagePage> {
  int _days = 90;
  int _forDays = 30;
  bool _onlyToBuy = false;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final key = (_days, _forDays);
    return PageBody(
      title: 'Usage',
      subtitle: 'How fast each item is used, from the stock issued on requisitions, and what the coming weeks need.',
      actions: [
        RefreshAction(watching: [usageP(key)], onPressed: () => ref.invalidate(usageP(key))),
      ],
      children: [
        Panel(
          child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Based on the last'),
            for (final d in const [30, 90, 180, 365])
              ChoiceChip(label: Text('$d days'), selected: _days == d, onSelected: (_) => setState(() => _days = d)),
            const SizedBox(width: 12),
            const Text('Plan for the next'),
            for (final d in const [14, 30, 60, 90])
              ChoiceChip(label: Text('$d days'), selected: _forDays == d, onSelected: (_) => setState(() => _forDays = d)),
            FilterChip(
              label: const Text('Only items to buy'),
              selected: _onlyToBuy,
              onSelected: (v) => setState(() => _onlyToBuy = v),
            ),
            SizedBox(
              width: 220,
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                decoration: const InputDecoration(isDense: true, hintText: 'Search item', prefixIcon: Icon(Icons.search_rounded)),
              ),
            ),
          ]),
        ),
        AsyncBody<UsageReport>(
          value: ref.watch(usageP(key)),
          onRetry: () => ref.invalidate(usageP(key)),
          builder: (r) {
            final q = _q.trim().toLowerCase();
            final rows = r.items
                .where((i) => !_onlyToBuy || i.toBuy > 0)
                .where((i) => q.isEmpty || i.name.toLowerCase().contains(q) || i.code.toLowerCase().contains(q))
                .toList();
            final toBuy = r.items.where((i) => i.toBuy > 0).length;
            return Panel(
              title: '${r.from == null ? '' : dmy(r.from!)} to ${r.to == null ? '' : dmy(r.to!)} (${r.days} days)',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(toBuy == 0
                    ? 'At these rates, stock on hand covers the next ${r.forDays} days for every item.'
                    : '$toBuy item${toBuy == 1 ? '' : 's'} will run short in the next ${r.forDays} days at these rates.'),
                const SizedBox(height: 8),
                if (rows.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No items match.')),
                for (var n = 0; n < rows.length; n++) ...[
                  if (n > 0) const Divider(height: 1),
                  _row(context, rows[n], r.forDays),
                ],
              ]),
            );
          },
        ),
      ],
    );
  }

  Widget _row(BuildContext context, ItemUsage i, int forDays) {
    final u = i.uom;
    final cover = i.daysOfCover == null ? 'not used' : '${i.daysOfCover} days';
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('${i.name} (${i.code})'),
      subtitle: Text('Used ${qty(i.issued)} $u | ${qty(i.perMonth)} $u a month | on hand ${qty(i.onHand)} $u | '
          'lasts $cover'),
      trailing: Wrap(spacing: 6, children: [
        if (i.belowReorder) const StatusChip('Below reorder', StatusKind.danger),
        if (i.toBuy > 0) StatusChip('Buy ${qty(i.toBuy)} $u', StatusKind.pending),
      ]),
      childrenPadding: const EdgeInsets.only(left: 8, bottom: 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('The next $forDays days need about ${qty(i.needed)} $u; reorder level ${qty(i.reorderLevel)} $u.'),
        const SizedBox(height: 6),
        if (i.byDepartment.isEmpty)
          const Text('Nothing issued in this period.')
        else ...[
          const Text('Issued by department:', style: TextStyle(fontWeight: FontWeight.w600)),
          for (final d in i.byDepartment) Text('${d.department}: ${qty(d.issued)} $u'),
        ],
      ],
    );
  }
}
