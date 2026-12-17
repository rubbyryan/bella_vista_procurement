import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';
import 'pr_form_dialog.dart';

/// Purchase requests and purchase orders in one place.
class PurchasesPage extends ConsumerStatefulWidget {
  const PurchasesPage({super.key, this.initialTab});
  final String? initialTab;
  @override
  ConsumerState<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends ConsumerState<PurchasesPage> {
  late String _tab = widget.initialTab == 'orders' ? 'orders' : 'requests';

  bool _busy = false;

  /// Restock: not tied to a requisition. Quantities start at the recommendation.
  Future<void> _newRequest(Session me) async {
    setState(() => _busy = true);
    try {
      final items = await ref.read(itemsP.future);
      final recs = await ref.read(recommendationsP.future);
      if (!mounted) return;
      final res = await showPrFormDialog(
        context,
        catalogue: items.where((i) => i.active).toList(),
        recommendations: recs,
        department: me.department.isEmpty ? 'Stores' : me.department,
      );
      if (res == null || !mounted) return;
      await act(context, ref, () => raisePurchaseRequest(ref, res),
          res.submit ? 'Submitted for approval.' : 'Draft saved.');
    } on ApiException catch (e) {
      if (mounted) snack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Purchases',
      subtitle: 'Purchase request: Stock Controller raises > Headmaster and OM approve > OD1 + OD2 above USD 300 > RA above USD 1,000 or outside budget. Then the Operations Manager raises the purchase order and the Head Office Admin pays.',
      actions: [
        // Only the Stock Controller raises purchase requests (the server enforces it).
        if (me.role == Role.stores)
          FilledButton.icon(
            style: ctaStyle(context),
            onPressed: _busy ? null : () => _newRequest(me),
            icon: const Icon(Icons.add_rounded),
            label: const Text('New purchase request'),
          ),
      ],
      children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'requests', label: Text('Purchase requests')),
            ButtonSegment(value: 'orders', label: Text('Purchase orders')),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
        if (_tab == 'requests')
          AsyncBody<List<PurchaseRequest>>(
            value: ref.watch(prsP),
            onRetry: () => ref.invalidate(prsP),
            builder: (list) {
              // Urgent and high-priority requests still being worked on come first.
              int rank(PurchaseRequest p) {
                const done = ['CONVERTED_TO_PO', 'CONVERTED_TO_ADVANCE', 'REJECTED', 'CANCELLED'];
                if (done.contains(p.status)) return 2;
                return p.priority == 'URGENT' ? 0 : (p.priority == 'HIGH' ? 1 : 2);
              }
              final l = [...list]..sort((a, b) {
                  final r = rank(a).compareTo(rank(b));
                  return r != 0 ? r : b.id.compareTo(a.id);
                });
              return Panel(
                child: Column(children: [
                  const RowHeader(['Reference', 'Requisition', 'Items', 'Value', 'Date', 'Status']),
                  if (l.isEmpty)
                    const Padding(padding: EdgeInsets.all(16), child: Text('No purchase requests yet. The Stock Controller raises one to restock, or from a requisition with items not in stock.')),
                  for (var i = 0; i < l.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListRow(
                      path: '/app/purchase-requests/${l[i].id}',
                      ref: priorityRef(l[i].number, l[i].priority),
                      a: l[i].requisitionNumber.isEmpty ? 'Restock' : l[i].requisitionNumber,
                      b: l[i].summary,
                      amount: l[i].total,
                      date: l[i].date,
                      chip: StatePill(l[i].status),
                    ),
                  ],
                ]),
              );
            },
          )
        else
          AsyncBody<List<PurchaseOrder>>(
            value: ref.watch(posP),
            onRetry: () => ref.invalidate(posP),
            builder: (list) {
              final l = [...list]..sort((a, b) => b.id.compareTo(a.id));
              return Panel(
                child: Column(children: [
                  const RowHeader(['Reference', 'Supplier', 'Purchase request', 'Total', 'Date', 'Status']),
                  if (l.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No purchase orders yet.')),
                  for (var i = 0; i < l.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListRow(
                      path: '/app/purchase-orders/${l[i].id}',
                      ref: l[i].number,
                      a: l[i].supplier,
                      b: l[i].reqNumber.isEmpty ? l[i].prNumber : '${l[i].prNumber} | ${l[i].reqNumber}',
                      amount: l[i].total,
                      date: l[i].orderDate,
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
