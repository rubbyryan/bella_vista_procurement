import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/user_store.dart';
import '../../core/widgets.dart';

/// The Operations Manager buys an approved purchase request with cash instead of a purchase order
/// (BVC-BOP-FIN-028 s.6). Returns the body for POST /advances, or null.
Future<Map<String, dynamic>?> showAdvanceDialog(BuildContext context, PurchaseRequest p) =>
    showDialog<Map<String, dynamic>>(context: context, builder: (_) => _AdvanceDialog(p));

class _AdvanceDialog extends ConsumerStatefulWidget {
  const _AdvanceDialog(this.p);
  final PurchaseRequest p;
  @override
  ConsumerState<_AdvanceDialog> createState() => _AdvanceDialogState();
}

class _AdvanceDialogState extends ConsumerState<_AdvanceDialog> {
  late final _amount = TextEditingController(text: widget.p.total.toStringAsFixed(2));
  final _what = TextEditingController();
  String? _holder;

  @override
  void dispose() {
    _amount.dispose();
    _what.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final holders = ref.watch(holdersP);
    final v = double.tryParse(_amount.text.trim());
    final err = _amount.text.trim().isEmpty
        ? null
        : v == null
            ? 'Enter a number'
            : v <= 0
                ? 'Must be more than 0'
                : v > widget.p.total + 0.001
                    ? 'At most the ${money(widget.p.total)} approved'
                    : null;
    final ok = _holder != null && v != null && err == null;
    return AlertDialog(
      title: Text('Buy ${widget.p.number} with cash'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('A purchase advance replaces the purchase order, for cash-only purchases. The person buys only '
              'what was approved and returns the receipts and change within 2 working days. Nobody can hold two '
              'advances at once.'),
          const SizedBox(height: 12),
          holders.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('$e', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            data: (l) => DropdownButtonFormField<String>(
              value: _holder,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Give the cash to *'),
              items: [for (final h in l) DropdownMenuItem(value: h.username, child: Text('${h.name} (${roleLabel(h.role)})'))],
              onChanged: (x) => setState(() => _holder = x),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: 'Amount (USD) *', errorText: err),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _what,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Where and what to buy', counterText: ''),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'purchaseRequestId': widget.p.id,
                    'holderUsername': _holder,
                    'amount': double.parse(v!.toStringAsFixed(2)),
                    if (_what.text.trim().isNotEmpty) 'description': _what.text.trim(),
                  }),
          child: const Text('Give advance'),
        ),
      ],
    );
  }
}
