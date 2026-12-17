import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Orders waiting for delivery and the deliveries (GRVs) recorded so far. Both lists can be searched by the
/// order, purchase request or requisition number, so the person at the gate can find the order from the
/// number on the supplier's paperwork.
class GrvsPage extends ConsumerStatefulWidget {
  const GrvsPage({super.key});

  @override
  ConsumerState<GrvsPage> createState() => _GrvsPageState();
}

class _GrvsPageState extends ConsumerState<GrvsPage> {
  String _q = '';

  bool _hit(List<String> fields) {
    final q = _q.trim().toLowerCase();
    return q.isEmpty || fields.any((f) => f.toLowerCase().contains(q));
  }

  static String _numbers(String pr, String req) => req.isEmpty ? '$pr (restock)' : '$pr | $req';

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final canReceive = me.role == Role.stores || me.role == Role.security;
    return PageBody(
      title: 'Deliveries (GRV)',
      subtitle: 'Security / receiving officer records the delivery, the Stores Controller verifies, the requester signs and the Operations Manager approves. Approval adds the stock.',
      children: [
        Panel(
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search by order, purchase request or requisition number, or supplier',
            ),
          ),
        ),
        if (canReceive)
          AsyncBody<List<PurchaseOrder>>(
            value: ref.watch(posP),
            onRetry: () => ref.invalidate(posP),
            builder: (pos) {
              final open = pos
                  .where((o) => o.status == 'ISSUED' || o.status == 'PARTIALLY_RECEIVED')
                  .where((o) => _hit([o.number, o.prNumber, o.reqNumber, o.supplier]))
                  .toList()
                ..sort((a, b) => b.id.compareTo(a.id));
              return Panel(
                title: 'Awaiting delivery',
                child: open.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(_q.trim().isEmpty
                            ? 'No issued purchase orders are waiting for delivery.'
                            : 'No order waiting for delivery matches "${_q.trim()}".'))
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
                            b: '${_numbers(open[i].prNumber, open[i].reqNumber)} | deliver to ${open[i].deliveryLocation}',
                            date: open[i].expected,
                            chip: StatePill(open[i].status),
                          ),
                        ],
                      ]),
              );
            },
          ),
        AsyncBody<List<Grv>>(
          value: ref.watch(grvsP),
          onRetry: () => ref.invalidate(grvsP),
          builder: (list) {
            final l = list
                .where((g) => _hit([g.number, g.poNumber, g.prNumber, g.reqNumber, g.supplier, g.deliveryNote]))
                .toList()
              ..sort((a, b) => b.id.compareTo(a.id));
            return Panel(
              child: Column(children: [
                const RowHeader(['Reference', 'Supplier', 'Order | request | requisition', '', 'Date', 'Status']),
                if (l.isEmpty)
                  Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(list.isEmpty
                          ? 'No deliveries yet. Open a purchase order and choose "Receive delivery".'
                          : 'No delivery matches "${_q.trim()}".')),
                for (var i = 0; i < l.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListRow(
                    path: '/app/deliveries/${l[i].id}',
                    ref: l[i].number,
                    a: l[i].supplier,
                    b: '${l[i].poNumber} | ${_numbers(l[i].prNumber, l[i].reqNumber)} | received by ${l[i].receivedBy}',
                    date: l[i].deliveryDate,
                    chip: StatePill(l[i].status),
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
