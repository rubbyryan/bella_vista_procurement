import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// The Head Office Admin pays and the payee signs on the same screen.
/// Returns the body for POST /payment-vouchers/{id}/pay.
class PayDialog extends ConsumerStatefulWidget {
  const PayDialog(this.voucher, {super.key});
  final PaymentVoucher voucher;

  @override
  ConsumerState<PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends ConsumerState<PayDialog> {
  final _pad = GlobalKey<SignatureFieldState>();
  final _name = TextEditingController();
  final _reference = TextEditingController();
  String _method = 'CASH';
  bool _signed = false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    setState(() => _busy = true);
    try {
      final image = await _pad.currentState!.capture();
      if (!mounted) return;
      Navigator.pop(context, <String, dynamic>{
        'paymentMethod': _method,
        'paymentReference': _reference.text.trim(),
        'payeeName': _name.text.trim(),
        'payeeSignature': {'image': image},
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.voucher;
    final balance = ref.watch(hp4BalancesP).valueOrNull?[v.bucket];
    final short = balance != null && balance < v.amount;
    final bucket = kBuckets[v.bucket] ?? v.bucket;
    const gap = SizedBox(height: 12);
    return AlertDialog(
      title: Text('Pay ${money(v.amount)} from HP4'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('To ${v.payee}, from ${v.funding}.'),
            if (balance != null)
              Text(
                short
                    ? 'The $bucket bucket holds only ${money(balance)}. Post the money received into HP4 first.'
                    : '$bucket balance: ${money(balance)}, then ${money(balance - v.amount)} after this payment.',
                style: short ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
              ),
            gap,
            DropdownButtonFormField<String>(
              value: _method,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Payment method'),
              items: [for (final e in kPaymentMethods.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (x) => setState(() => _method = x ?? _method),
            ),
            gap,
            TextField(controller: _reference, maxLength: 120, decoration: const InputDecoration(labelText: 'Payment reference', counterText: '')),
            gap,
            TextField(
              controller: _name,
              maxLength: 150,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Name of the person signing for the payee *', counterText: ''),
            ),
            gap,
            const Text('Payee signs here to confirm receipt'),
            const SizedBox(height: 8),
            SignatureField(key: _pad, onChanged: (x) => setState(() => _signed = x)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: (_busy || !_signed || short || _name.text.trim().isEmpty) ? null : _finish,
          child: const Text('Pay & stamp PAID'),
        ),
      ],
    );
  }
}
