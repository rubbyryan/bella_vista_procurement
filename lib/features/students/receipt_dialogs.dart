import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/open_file.dart';
import '../../core/student_store.dart';
import '../../core/widgets.dart';

/// Receipts a payment against invoices of one fee income type (BVC-BOP-FIN-028 s.3.8, s.5).
class ReceivePaymentDialog extends StatefulWidget {
  const ReceivePaymentDialog(this.account, {super.key});
  final StudentAccount account;
  @override
  State<ReceivePaymentDialog> createState() => _ReceivePaymentDialogState();
}

class _ReceivePaymentDialogState extends State<ReceivePaymentDialog> {
  late final List<StudentCharge> _open = widget.account.charges.where((c) => c.balance > 0).toList().reversed.toList();
  late final List<String> _buckets = kBuckets.keys.where((b) => _open.any((c) => c.bucket == b)).toList();
  late String _bucket = _buckets.first;
  late final Map<int, TextEditingController> _amounts = {
    for (final c in _open) c.id: TextEditingController(text: c.balance.toStringAsFixed(2)),
  };
  late final _payer = TextEditingController(text: widget.account.student.guardianName);
  final _tendered = TextEditingController();
  final _reference = TextEditingController();
  String _method = 'CASH';
  bool _imprest = false, _shared = false;

  @override
  void dispose() {
    for (final c in [..._amounts.values, _payer, _tendered, _reference]) {
      c.dispose();
    }
    super.dispose();
  }

  List<StudentCharge> get _shown => _open.where((c) => c.bucket == _bucket).toList();

  /// Whole cents, so that adding up never drifts.
  static int? _cents(String text) {
    final v = double.tryParse(text.trim());
    return v == null ? null : (v * 100).round();
  }

  int _amount(StudentCharge c) => _cents(_amounts[c.id]!.text) ?? 0;

  String? _error(StudentCharge c) {
    final t = _amounts[c.id]!.text.trim();
    if (t.isEmpty) return null; // not paid now
    final v = _cents(t);
    if (v == null || v < 0) return 'Enter a number';
    return v > (c.balance * 100).round() ? 'Only ${money(c.balance)} owing' : null;
  }

  int get _total => _shown.fold(0, (a, c) => a + _amount(c));
  bool get _cash => _method == 'CASH';
  int get _change => _cash ? (_cents(_tendered.text) ?? 0) - _total : 0;

  bool get _ok =>
      _total > 0 &&
      _shown.every((c) => _error(c) == null) &&
      _payer.text.trim().isNotEmpty &&
      (_cash ? _cents(_tendered.text) != null && _change >= 0 : _reference.text.trim().isNotEmpty);

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return AlertDialog(
      title: Text('Receive payment: ${widget.account.student.name}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_buckets.length > 1) ...[
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [for (final b in _buckets) ButtonSegment(value: b, label: Text(kBuckets[b]!))],
                selected: {_bucket},
                onSelectionChanged: (x) => setState(() => _bucket = x.first),
              ),
              const SizedBox(height: 6),
              const Text('Each fee income type gets its own receipt.'),
              gap,
            ],
            for (final c in _shown) ...[
              TextField(
                controller: _amounts[c.id],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: c.title,
                  helperText: '${c.number}, ${money(c.balance)} owing. Leave empty to skip.',
                  errorText: _error(c),
                ),
              ),
              gap,
            ],
            Text('To pay: ${money(_total / 100)}', style: Theme.of(context).textTheme.titleMedium),
            gap,
            DropdownButtonFormField<String>(
              value: _method,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Paid by *'),
              items: [for (final e in kPaymentMethods.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _method = v ?? 'CASH'),
            ),
            gap,
            if (_cash) ...[
              TextField(
                controller: _tendered,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Cash handed over (USD) *',
                  errorText: _cents(_tendered.text) != null && _change < 0 ? 'Less than the amount to pay' : null,
                ),
              ),
              if (_change > 0 && _cents(_tendered.text) != null) ...[
                gap,
                Text('Change due: ${money(_change / 100)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _imprest,
                  onChanged: (v) => setState(() => _imprest = v),
                  title: const Text('Change comes from the change imprest'),
                  subtitle: const Text("Only when the day's receipts cannot make exact change. "
                      'Put the full cash in the drop safe.'),
                ),
              ],
            ] else ...[
              TextField(
                controller: _reference,
                maxLength: 120,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Transaction or cheque reference *', counterText: ''),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _shared,
                onChanged: (v) => setState(() => _shared = v ?? false),
                title: const Text('This transfer also paid another receipt'),
              ),
            ],
            gap,
            TextField(
              controller: _payer,
              maxLength: 150,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Name of the person paying *', counterText: ''),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !_ok
              ? null
              : () => Navigator.pop(context, {
                    'studentId': widget.account.student.id,
                    'method': _method,
                    'lines': [
                      for (final c in _shown)
                        if (_amount(c) > 0) {'chargeId': c.id, 'amount': _amount(c) / 100},
                    ],
                    if (_cash) 'tendered': _cents(_tendered.text)! / 100,
                    'changeFromImprest': _cash && _change > 0 && _imprest,
                    if (!_cash) 'reference': _reference.text.trim(),
                    'sharedTransfer': !_cash && _shared,
                    'paidBy': _payer.text.trim(),
                  }),
          child: const Text('Issue receipt'),
        ),
      ],
    );
  }
}

/// A receipt on screen, with a printable copy for the payer.
class ReceiptDialog extends StatelessWidget {
  const ReceiptDialog(this.r, {super.key});
  final StudentReceipt r;

  List<(String, String)> get _facts => [
        ('Student', '${r.studentName} (${r.studentNumber}), ${r.className}'),
        if (r.receivedAt != null) ('Date', '${dmy(r.receivedAt!)} ${hm(r.receivedAt!)}'),
        ('Fee income type', kBuckets[r.bucket] ?? r.bucket),
        ('Paid by', r.paidBy),
        ('Method', '${kPaymentMethods[r.method] ?? r.method}${r.reference.isEmpty ? '' : ', ref. ${r.reference}'}'),
        if (r.tendered != null) ('Cash handed over', money(r.tendered!)),
        if (r.tendered != null) ('Change given', '${money(r.change)}${r.fromImprest ? ' (change imprest)' : ''}'),
        ('Received by', r.receivedBy),
        if (r.reversed) ('REVERSED', '${r.reversalReason} (${r.reversedBy})'),
      ];

  Future<void> _print(BuildContext context) async {
    String e(String s) => const HtmlEscape().convert(s);
    final html = '<!DOCTYPE html><html><head><meta charset="utf-8"><title>${e(r.number)}</title><style>'
        'body{font-family:sans-serif;max-width:480px;margin:24px auto;color:#1b1b1b}'
        'h1{font-size:20px;margin:0}table{width:100%;border-collapse:collapse;margin:16px 0}'
        'td{padding:6px 0;border-bottom:1px solid #ddd;vertical-align:top}td:last-child{text-align:right}'
        '</style></head><body><h1>Bella Vista College</h1><p>Receipt <b>${e(r.number)}</b></p><table>'
        '${_facts.map((f) => '<tr><td>${e(f.$1)}</td><td>${e(f.$2)}</td></tr>').join()}</table><table>'
        '${r.lines.map((l) => '<tr><td>${e(l.title)}<br><small>${e(l.invoice)}</small></td><td>${e(money(l.amount))}</td></tr>').join()}'
        '<tr><td><b>Total paid</b></td><td><b>${e(money(r.amount))}</b></td></tr></table></body></html>';
    final opened = await openBytes(utf8.encode(html), 'text/html;charset=utf-8', '${r.number}.html');
    if (!opened && context.mounted) snack(context, 'Open the web app to print a receipt.');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Receipt ${r.number}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final f in _facts) Padding(padding: const EdgeInsets.only(bottom: 8), child: Fact(f.$1, f.$2)),
              const Divider(),
              for (final l in r.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(child: Text('${l.title} (${l.invoice})')),
                    Text(money(l.amount)),
                  ]),
                ),
              const Divider(),
              Row(children: [
                const Expanded(child: Text('Total paid', style: TextStyle(fontWeight: FontWeight.w600))),
                Text(money(r.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
              ]),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          FilledButton.icon(
              onPressed: () => _print(context), icon: const Icon(Icons.print_rounded), label: const Text('Print copy')),
        ],
      );
}

/// One receipt in a list; tap to open it.
class ReceiptTile extends StatelessWidget {
  const ReceiptTile(this.r, {super.key, this.showStudent = false, this.onReverse});
  final StudentReceipt r;
  final bool showStudent;
  final VoidCallback? onReverse;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        onTap: () => showDialog<void>(context: context, builder: (_) => ReceiptDialog(r)),
        title: Text(showStudent ? '${r.number} | ${r.studentName}' : r.number),
        subtitle: Text([
          if (r.receivedAt != null) stamp(r.receivedAt!),
          kBuckets[r.bucket] ?? r.bucket,
          kPaymentMethods[r.method] ?? r.method,
          r.lines.map((l) => l.title).join('; '),
          if (r.reversed) 'Reversed: ${r.reversalReason}',
        ].join(' | ')),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(money(r.amount),
              style: TextStyle(
                  fontWeight: FontWeight.w600, decoration: r.reversed ? TextDecoration.lineThrough : null)),
          if (onReverse != null && !r.reversed)
            IconButton(tooltip: 'Reverse ${r.number}', onPressed: onReverse, icon: const Icon(Icons.undo_rounded)),
        ]),
      );
}
