import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';
import 'voucher_dialog.dart';

/// Three-way match and payment vouchers of one purchase order.
class PoPaymentsPanel extends ConsumerWidget {
  const PoPaymentsPanel(this.order, {super.key});
  final PurchaseOrder order;

  Future<void> _raise(BuildContext context, WidgetRef ref, ThreeWayMatch m) async {
    final body = await showDialog<Map<String, dynamic>>(
        context: context, builder: (_) => VoucherDialog(order: order, match: m));
    if (body == null || !context.mounted) return;
    await act(context, ref, () => ref.read(repoProvider).createVoucher(body),
        'Payment voucher raised. The Operations Manager authorises it next.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isHoa = ref.watch(sessionProvider)?.role == Role.hoa;
    final vouchers = (ref.watch(vouchersP).valueOrNull ?? const <PaymentVoucher>[]).where((v) => v.poId == order.id).toList();
    return AsyncBody<ThreeWayMatch>(
      value: ref.watch(matchP(order.id)),
      onRetry: () => ref.invalidate(matchP(order.id)),
      builder: (m) => Column(children: [
        Panel(
          title: 'Three-way match',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final l in m.lines)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(l.item),
                subtitle: Text('Ordered ${qty(l.ordered)} ${l.uom} | accepted ${qty(l.accepted)} at ${money(l.unitPrice)}'),
                trailing: StatusChip(
                  l.accepted >= l.ordered ? 'Received' : (l.accepted > 0 ? 'Part received' : 'Not received'),
                  l.accepted >= l.ordered ? StatusKind.success : StatusKind.pending,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 32, runSpacing: 8, children: [
              Fact('Order total', money(m.orderTotal)),
              Fact('Goods received (with tax)', money(m.received)),
              Fact('Already vouchered', money(m.vouchered)),
              Fact('Can still be paid', money(m.payable)),
            ]),
            const SizedBox(height: 12),
            Text(m.received == 0
                ? 'Nothing can be paid until a delivery has been approved.'
                : m.payable == 0
                    ? 'Everything received so far already has a voucher.'
                    : isHoa
                        ? 'Compare the supplier invoice with these figures. It may not be more than ${money(m.payable)}.'
                        : 'Waiting for the Head Office Admin to match the invoice and raise the payment voucher.'),
            if (isHoa) ...[
              const SizedBox(height: 12),
              Builder(builder: (c) => FilledButton(
                  style: ctaStyle(c),
                  onPressed: m.payable > 0 ? () => _raise(context, ref, m) : null,
                  child: const Text('Raise payment voucher'))),
            ],
          ]),
        ),
        if (vouchers.isNotEmpty) ...[
          const SizedBox(height: 16),
          Panel(
            title: 'Payment vouchers',
            child: Column(children: [for (final v in vouchers) VoucherRow(v)]),
          ),
        ],
      ]),
    );
  }
}

/// A voucher in a list.
class VoucherRow extends StatelessWidget {
  const VoucherRow(this.v, {super.key});
  final PaymentVoucher v;

  @override
  Widget build(BuildContext context) => ListRow(
        path: '/app/payments/${v.id}',
        ref: v.number,
        a: v.payee,
        b: v.isSupplierInvoice
            ? '${v.poNumber} | ${v.prNumber} | invoice ${v.invoiceNumber} | ${v.funding}'
            : '${v.purposeLabel} ${v.invoiceNumber} | ${v.funding}',
        amount: v.amount,
        date: v.raisedAt,
        chip: StatePill(v.status),
      );
}
