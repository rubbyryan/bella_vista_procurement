import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Supplier quotations on a purchase request, cheapest first. The Stock Controller
/// and the Head Office Admin record them; [onUse] starts an order from one.
class QuotationsPanel extends ConsumerWidget {
  const QuotationsPanel(this.request, {super.key, this.onUse});
  final PurchaseRequest request;
  final void Function(Quotation)? onUse;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final v = await askFields(context,
        title: 'Add quotation',
        labels: const ['Supplier', 'Quoted total (USD)', 'Quotation number', 'Supplier contact', 'Notes'],
        required: const [true, true, false, false, false],
        confirm: 'Save quotation');
    if (v == null || !context.mounted) return;
    final amount = double.tryParse(v[1].replaceAll(',', ''));
    if (amount == null || amount < 0.01) {
      snack(context, 'Enter the quoted total as a number, e.g. 250.00.');
      return;
    }
    await act(context, ref, () => ref.read(repoProvider).addQuotation(request.id, {
          'supplierName': v[0],
          'amount': double.parse(amount.toStringAsFixed(2)),
          'reference': v[2],
          'supplierContact': v[3],
          'notes': v[4],
        }), 'Quotation saved.');
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Quotation q) async {
    final yes = await confirmDialog(context,
        title: 'Remove quotation?', message: '${q.supplier}, ${money(q.amount)}', confirmLabel: 'Remove');
    if (yes && context.mounted) {
      await act(context, ref, () => ref.read(repoProvider).deleteQuotation(request.id, q.id), 'Quotation removed.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionProvider)?.role;
    final canEdit = (role == Role.stores || role == Role.hoa) && !request.isClosed;
    final canDelete = canEdit && request.status != 'CONVERTED_TO_PO';
    final quotes = ref.watch(quotationsP(request.id));
    final list = quotes.valueOrNull ?? const <Quotation>[];
    final needed = request.quotationsNeeded;
    final suppliers = {for (final q in list) q.supplier.trim().toLowerCase()}.length;
    final enough = suppliers >= needed;

    return Panel(
      title: 'Quotations',
      trailing: canEdit
          ? TextButton.icon(
              onPressed: () => _add(context, ref), icon: const Icon(Icons.add_rounded), label: const Text('Add quotation'))
          : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (quotes.hasError)
          Text('${quotes.error}')
        else if (quotes.isLoading && list.isEmpty)
          const Text('Loading...')
        else if (list.isEmpty)
          const Text('No quotations recorded yet.'),
        if (!enough && !request.isClosed)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(needed == 3
                ? 'Purchases of USD 500 or more need written quotations from three suppliers before the order ($suppliers of 3).'
                : 'One quotation is needed before the order.'),
          )
        else if (onUse != null)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Compare the quotations, then choose the supplier to order from.'),
          ),
        for (final q in list)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${q.supplier} | ${money(q.amount)}'),
            subtitle: Text([
              if (q.reference.isNotEmpty) q.reference,
              if (q.contact.isNotEmpty) q.contact,
              if (q.notes.isNotEmpty) q.notes,
              'recorded by ${q.by}',
            ].join(' | ')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (onUse != null && enough) TextButton(onPressed: () => onUse!(q), child: const Text('Order from')),
              if (canDelete)
                IconButton(
                    tooltip: 'Remove quotation',
                    onPressed: () => _delete(context, ref, q),
                    icon: const Icon(Icons.delete_outline_rounded)),
            ]),
          ),
      ]),
    );
  }
}
