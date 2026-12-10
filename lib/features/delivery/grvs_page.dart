import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/requisition_progress.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

class GrvsPage extends ConsumerWidget {
  const GrvsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final canReceive = me.role == Role.stores || me.role == Role.security;
    return PageBody(
      title: 'Deliveries (GRV)',
      subtitle: 'Security / receiving officer records the delivery, the Stores Controller verifies, the Operations Manager approves. Approval adds the stock.',
      children: [
        if (canReceive)
          AsyncBody<List<PurchaseOrder>>(
            value: ref.watch(posP),
            onRetry: () => ref.invalidate(posP),
            builder: (pos) {
              final open = pos.where((o) => o.status == 'ISSUED' || o.status == 'PARTIALLY_RECEIVED').toList()
                ..sort((a, b) => b.id.compareTo(a.id));
              return Panel(
                title: 'Awaiting delivery',
                child: open.isEmpty
                    ? const Padding(padding: EdgeInsets.all(8), child: Text('No issued purchase orders are waiting for delivery.'))
                    : Column(children: [
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text('Open a purchase order and choose "Receive delivery" when the goods arrive.'),
                        ),
                        for (var i = 0; i < open.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          ListRow(
                            path: '/app/purchase-orders/${open[i].id}',
                            ref: open[i].number,
                            a: open[i].supplier,
                            b: 'Deliver to ${open[i].deliveryLocation}',
                            date: open[i].expected,
                            chip: StatePill(open[i].status),
                          ),
                          StepRow(open[i].steps),
                        ],
                      ]),
              );
            },
          ),
        AsyncBody<List<Grv>>(
          value: ref.watch(grvsP),
          onRetry: () => ref.invalidate(grvsP),
          builder: (list) {
            final l = [...list]..sort((a, b) => b.id.compareTo(a.id));
            return Panel(
              child: Column(children: [
                const RowHeader(['Reference', 'Supplier', 'Purchase order', '', 'Date', 'Status']),
                if (l.isEmpty)
                  const Padding(padding: EdgeInsets.all(16), child: Text('No deliveries yet. Open a purchase order and choose "Receive delivery".')),
                for (var i = 0; i < l.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListRow(
                    path: '/app/deliveries/${l[i].id}',
                    ref: l[i].number,
                    a: l[i].supplier,
                    b: '${l[i].poNumber} | received by ${l[i].receivedBy}',
                    date: l[i].deliveryDate,
                    chip: StatePill(l[i].status),
                  ),
                  StepRow(l[i].steps),
                ],
              ]),
            );
          },
        ),
      ],
    );
  }
}
