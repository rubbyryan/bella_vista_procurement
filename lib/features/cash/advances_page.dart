import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';

/// Purchase cash advances (BVC-BOP-FIN-028 s.6). Approvers see them all; anyone else sees their own.
class AdvancesPage extends ConsumerWidget {
  const AdvancesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Purchase advances',
      subtitle: 'Cash to buy approved items without a purchase order. Receipts and change come back within 2 working days.',
      children: [
        AsyncBody<List<Advance>>(
          value: ref.watch(advancesP),
          onRetry: () => ref.invalidate(advancesP),
          builder: (l) => Panel(
            child: Column(children: [
              const RowHeader(['Reference', 'Given to', 'Purchase request', 'Amount', 'Date', 'Status']),
              if (l.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(me.role == Role.om
                      ? 'No advances yet. Open an approved purchase request and choose Buy with cash.'
                      : 'No advances yet.'),
                ),
              for (var i = 0; i < l.length; i++) ...[if (i > 0) const Divider(height: 1), AdvanceRow(l[i])],
            ]),
          ),
        ),
      ],
    );
  }
}

class AdvanceRow extends StatelessWidget {
  const AdvanceRow(this.a, {super.key});
  final Advance a;

  @override
  Widget build(BuildContext context) => ListRow(
        path: '/app/advances/${a.id}',
        ref: a.number,
        a: a.holderName,
        b: '${a.prNumber} | ${a.funding}${a.status == 'ISSUED' && a.dueBy != null ? ' | due ${dmy(a.dueBy!)}' : ''}',
        amount: a.amount,
        date: a.createdAt,
        chip: a.overdue ? const StatusChip('Overdue', StatusKind.danger) : StatePill(a.status),
      );
}
