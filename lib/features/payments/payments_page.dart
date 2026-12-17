import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';
import 'po_payments_panel.dart';

/// Payment vouchers and the HP4 running balance.
class PaymentsPage extends ConsumerStatefulWidget {
  const PaymentsPage({super.key});
  @override
  ConsumerState<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends ConsumerState<PaymentsPage> {
  String _tab = 'vouchers';

  Future<void> _post() async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _Hp4Dialog());
    if (body == null || !mounted) return;
    await act(context, ref, () => ref.read(repoProvider).postHp4(body), 'HP4 balance updated.');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Payments',
      subtitle: 'Head Office Admin matches and raises > OM authorises > OD1 + OD2 co-sign above USD 300 > '
          'RA signs last above USD 1,000 or outside budget > paid from HP4. '
          'Also pays purchase advances and the petty cash imprest.',
      actions: [
        if (me.role == Role.hoa && _tab == 'hp4')
          FilledButton.icon(
            style: ctaStyle(context),
            onPressed: _post,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Post to HP4'),
          ),
      ],
      children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'vouchers', label: Text('Payment vouchers')),
            ButtonSegment(value: 'hp4', label: Text('HP4 balance')),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
        if (_tab == 'vouchers')
          AsyncBody<List<PaymentVoucher>>(
            value: ref.watch(vouchersP),
            onRetry: () => ref.invalidate(vouchersP),
            builder: (l) => Panel(
              child: Column(children: [
                const RowHeader(['Reference', 'Pay to', 'Order and invoice', 'Amount', 'Date', 'Status']),
                if (l.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No payment vouchers yet. The Head Office Admin raises one from a purchase order after the delivery.'),
                  ),
                for (var i = 0; i < l.length; i++) ...[if (i > 0) const Divider(height: 1), VoucherRow(l[i])],
              ]),
            ),
          )
        else ...[
          AsyncBody<Map<String, double>>(
            value: ref.watch(hp4BalancesP),
            onRetry: () => ref.invalidate(hp4BalancesP),
            builder: (b) => ResponsiveGrid(children: [
              for (final e in kBuckets.entries)
                KpiCard(label: e.value, value: money(b[e.key] ?? 0), icon: Icons.account_balance_wallet_rounded),
              KpiCard(
                  label: 'HP4 total', value: money(b.values.fold(0.0, (t, x) => t + x)), icon: Icons.account_balance_rounded),
            ]),
          ),
          AsyncBody<List<Hp4Entry>>(
            value: ref.watch(hp4EntriesP),
            onRetry: () => ref.invalidate(hp4EntriesP),
            builder: (l) => Panel(
              title: 'Running balance',
              child: l.isEmpty
                  ? const Text('Nothing posted yet. The Head Office Admin starts by posting the current balance of each fee income type.')
                  : Column(children: [
                      for (final e in l)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${e.voucherNumber.isEmpty ? e.description : '${e.voucherNumber} | ${e.description}'}'
                              '${e.reference.isEmpty ? '' : ' | ${e.reference}'}'),
                          subtitle: Text('${fundingLabel(e.bucket, e.ledgerLine)} | ${e.at == null ? '' : stamp(e.at!)} | ${e.by}'),
                          trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('${e.amount < 0 ? '-' : '+'}${money(e.amount.abs())}',
                                    style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text('Balance ${money(e.balanceAfter)}', style: Theme.of(context).textTheme.labelSmall),
                              ]),
                        ),
                    ]),
            ),
          ),
        ],
      ],
    );
  }
}

/// Money received into HP4, or a correction. Returns the body for POST /hp4/entries.
class _Hp4Dialog extends StatefulWidget {
  const _Hp4Dialog();
  @override
  State<_Hp4Dialog> createState() => _Hp4DialogState();
}

class _Hp4DialogState extends State<_Hp4Dialog> {
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _description = TextEditingController();
  String _type = 'RECEIPT';
  String? _bucket;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = double.tryParse(_amount.text.trim()) ?? 0;
    final cents = double.parse(value.toStringAsFixed(2));
    final ok = _bucket != null && _description.text.trim().isNotEmpty && (_type == 'RECEIPT' ? cents > 0 : cents != 0);
    const gap = SizedBox(height: 12);
    return AlertDialog(
      title: const Text('Post to HP4'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'RECEIPT', label: Text('Money received')),
                ButtonSegment(value: 'CORRECTION', label: Text('Correction')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            gap,
            DropdownButtonFormField<String>(
              value: _bucket,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Fee income type *'),
              items: [for (final e in kBuckets.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _bucket = v),
            ),
            gap,
            TextField(
              controller: _amount,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(
                  labelText: 'Amount (USD) *', helperText: _type == 'CORRECTION' ? 'Use a minus sign to reduce the balance' : null),
            ),
            gap,
            TextField(
              controller: _description,
              maxLength: 500,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Description *', counterText: ''),
            ),
            gap,
            TextField(controller: _reference, maxLength: 120, decoration: const InputDecoration(labelText: 'Reference', counterText: '')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'bucket': _bucket,
                    'type': _type,
                    'amount': cents,
                    'reference': _reference.text.trim(),
                    'description': _description.text.trim(),
                  }),
          child: const Text('Post'),
        ),
      ],
    );
  }
}
