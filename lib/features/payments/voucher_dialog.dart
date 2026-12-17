import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/widgets.dart';

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Supplier invoice and classification. Returns the body for POST /payment-vouchers.
class VoucherDialog extends StatefulWidget {
  const VoucherDialog({super.key, required this.order, required this.match});
  final PurchaseOrder order;
  final ThreeWayMatch match;

  @override
  State<VoucherDialog> createState() => _VoucherDialogState();
}

class _VoucherDialogState extends State<VoucherDialog> {
  final _invoice = TextEditingController();
  late final _amount = TextEditingController(text: widget.match.payable.toStringAsFixed(2));
  late final _payee = TextEditingController(text: widget.order.supplier);
  late final _budget = TextEditingController(text: widget.order.budgetLine);
  final _description = TextEditingController();
  DateTime? _date;
  late String? _bucket = kBuckets.containsKey(widget.order.bucket) ? widget.order.bucket : null;
  late String? _ledger = kLedgerLines.containsKey(widget.order.ledgerLine) ? widget.order.ledgerLine : null;
  String _expenditure = 'OPEX';

  @override
  void dispose() {
    for (final c in [_invoice, _amount, _payee, _budget, _description]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _value => double.tryParse(_amount.text.trim()) ?? 0;
  bool get _tooMuch => _value > widget.match.payable + 0.001;
  bool get _valid =>
      _invoice.text.trim().isNotEmpty &&
      _payee.text.trim().isNotEmpty &&
      _budget.text.trim().isNotEmpty &&
      _date != null &&
      _value >= 0.01 &&
      !_tooMuch &&
      _bucket != null &&
      (_bucket != 'FEES' || _ledger != null);

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context, initialDate: _date ?? now, firstDate: DateTime(now.year - 2), lastDate: now);
    if (d != null && mounted) setState(() => _date = d);
  }

  @override
  Widget build(BuildContext context) {
    void changed(String _) => setState(() {});
    const gap = SizedBox(height: 12);
    return AlertDialog(
      title: const Text('Raise payment voucher'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${widget.order.number}: ${money(widget.match.payable)} of goods received is still to be paid.'),
            gap,
            TextField(controller: _invoice, maxLength: 100, onChanged: changed, decoration: const InputDecoration(labelText: 'Supplier invoice number *', counterText: '')),
            gap,
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Invoice date *', suffixIcon: Icon(Icons.calendar_today_rounded)),
                child: Text(_date == null ? 'Choose a date' : dmy(_date!)),
              ),
            ),
            gap,
            TextField(
              controller: _amount,
              onChanged: changed,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Invoice amount (USD) *',
                errorText: _tooMuch ? 'More than the goods received: at most ${money(widget.match.payable)}' : null,
              ),
            ),
            gap,
            TextField(controller: _payee, maxLength: 200, onChanged: changed, decoration: const InputDecoration(labelText: 'Pay to *', counterText: '')),
            gap,
            DropdownButtonFormField<String>(
              value: _bucket,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Fee income type that funds it *'),
              items: [for (final e in kBuckets.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() {
                _bucket = v;
                if (v != 'FEES') _ledger = null;
              }),
            ),
            if (_bucket == 'FEES') ...[
              gap,
              DropdownButtonFormField<String>(
                value: _ledger,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Fees ledger line *'),
                items: [for (final e in kLedgerLines.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _ledger = v),
              ),
            ],
            gap,
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'OPEX', label: Text('Opex')),
                ButtonSegment(value: 'CAPEX', label: Text('Capex')),
              ],
              selected: {_expenditure},
              onSelectionChanged: (s) => setState(() => _expenditure = s.first),
            ),
            gap,
            TextField(controller: _budget, maxLength: 150, onChanged: changed, decoration: const InputDecoration(labelText: 'Budget line *', counterText: '')),
            gap,
            TextField(controller: _description, maxLength: 1000, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'Description', counterText: '')),
            gap,
            Text(_value > 1000
                ? 'The Operations Manager, OD1 and OD2, then the RA must sign (above USD 1,000).'
                : _value > 300
                    ? 'The Operations Manager, OD1 and OD2 must all sign (above USD 300).'
                    : 'Only the Operations Manager signs (USD 300 or less), unless the purchase was outside budget.'),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !_valid
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'purchaseOrderId': widget.order.id,
                    'payee': _payee.text.trim(),
                    'description': _description.text.trim(),
                    'invoiceNumber': _invoice.text.trim(),
                    'invoiceDate': isoDate(_date!),
                    'amount': double.parse(_value.toStringAsFixed(2)),
                    'bucket': _bucket,
                    if (_ledger != null) 'ledgerLine': _ledger,
                    'expenditureType': _expenditure,
                    'budgetLine': _budget.text.trim(),
                  }),
          child: const Text('Raise voucher'),
        ),
      ],
    );
  }
}
