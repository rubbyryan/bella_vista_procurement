import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// What the Stock Controller entered. [body] is the request body for
/// POST and PUT /purchase-requests.
class PrFormResult {
  PrFormResult(this.body, this.submit);
  final Map<String, dynamic> body;

  /// Send it for approval straight away (otherwise keep the draft).
  final bool submit;
}

/// Raise or edit a purchase request.
///
/// With [shortages] it buys what is missing on a requisition: the items are fixed
/// and each quantity is limited to the shortage Stores verified. Without it, it
/// is a restock: any item, with the server's recommended quantity filled in.
Future<PrFormResult?> showPrFormDialog(
  BuildContext context, {
  Requisition? requisition,
  List<(Item, int)>? shortages,
  PurchaseRequest? existing,
  List<Item> catalogue = const [],
  List<Recommendation> recommendations = const [],
  String department = '',
}) {
  return showDialog<PrFormResult>(
    context: context,
    builder: (_) => _PrFormDialog(
      requisition: requisition,
      shortages: shortages,
      existing: existing,
      catalogue: catalogue,
      recommendations: {for (final r in recommendations) r.itemId: r},
      department: department,
    ),
  );
}

/// Saves the draft and, if asked, submits it. If only the second call fails the
/// draft exists on the server, so reload and say so instead of losing it.
Future<void> raisePurchaseRequest(WidgetRef ref, PrFormResult res) async {
  final repo = ref.read(repoProvider);
  final pr = await repo.createPurchaseRequest(res.body);
  if (!res.submit) return;
  try {
    await repo.submitPurchaseRequest(pr.id);
  } on ApiException catch (e) {
    refreshAll(ref);
    throw ApiException('${pr.number} was saved as a draft but not submitted: ${e.message}', e.status);
  }
}

class _Row {
  _Row({this.item, this.max, String quantity = '', String price = '', this.remarks = ''})
      : qtyCtrl = TextEditingController(text: quantity),
        priceCtrl = TextEditingController(text: price);
  final Key key = UniqueKey();
  Item? item;
  final double? max;
  final String remarks;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;

  double get quantity => double.tryParse(qtyCtrl.text.trim()) ?? 0;
  double get price => double.tryParse(priceCtrl.text.trim()) ?? 0;
  bool get overMax => max != null && quantity > max!;
  bool get valid => item != null && quantity >= 0.01 && price >= 0.01 && !overMax;

  /// Shown under a field once something is typed: 0, negatives and non-numbers are refused.
  static String? amountError(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    final v = double.tryParse(t);
    if (v == null) return 'Enter a number';
    return v <= 0 ? 'Must be more than 0' : null;
  }

  void dispose() {
    qtyCtrl.dispose();
    priceCtrl.dispose();
  }
}

class _PrFormDialog extends StatefulWidget {
  const _PrFormDialog({
    required this.requisition,
    required this.shortages,
    required this.existing,
    required this.catalogue,
    required this.recommendations,
    required this.department,
  });
  final Requisition? requisition;
  final List<(Item, int)>? shortages;
  final PurchaseRequest? existing;
  final List<Item> catalogue;
  final Map<int, Recommendation> recommendations;
  final String department;

  @override
  State<_PrFormDialog> createState() => _PrFormDialogState();
}

class _PrFormDialogState extends State<_PrFormDialog> {
  late final bool _linked = widget.shortages != null || (widget.existing?.requisitionId ?? 0) != 0;
  late final _dept = TextEditingController(text: widget.existing?.department ?? widget.department);
  late final _just = TextEditingController(
      text: widget.existing?.justification ??
          (widget.requisition == null ? '' : 'Items not in stock. ${widget.requisition!.purpose}'));
  late final _budget = TextEditingController(text: widget.existing?.budgetLine ?? widget.requisition?.budgetLine ?? '');
  late final _balance = TextEditingController(text: widget.existing?.budgetBalance?.toStringAsFixed(2) ?? '');
  late String? _bucket = kBuckets.containsKey(widget.existing?.bucket) ? widget.existing!.bucket : null;
  late String? _ledger = kLedgerLines.containsKey(widget.existing?.ledgerLine) ? widget.existing!.ledgerLine : null;
  late DateTime? _requiredBy = widget.existing?.requiredBy;
  final _rows = <_Row>[];

  @override
  void initState() {
    super.initState();
    if (widget.existing != null) {
      for (final l in widget.existing!.lines) {
        // On a linked request the recommended quantity is the verified shortage.
        _rows.add(_Row(
          item: l.item,
          max: _linked ? l.recommended : null,
          quantity: qty(l.quantity),
          price: l.unitPrice.toStringAsFixed(2),
          remarks: l.remarks,
        ));
      }
    } else if (widget.shortages != null) {
      for (final (item, short) in widget.shortages!) {
        _rows.add(_Row(item: item, max: short.toDouble(), quantity: '$short', price: _lastPrice(item.id)));
      }
    }
    if (_rows.isEmpty) _rows.add(_Row());
  }

  @override
  void dispose() {
    _dept.dispose();
    _just.dispose();
    _budget.dispose();
    _balance.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  String _lastPrice(int itemId) => widget.recommendations[itemId]?.unitPrice?.toStringAsFixed(2) ?? '';

  void _pick(_Row row, Item item) {
    setState(() {
      row.item = item;
      final q = widget.recommendations[item.id]?.quantity ?? 0;
      row.qtyCtrl.text = q > 0 ? qty(q) : '';
      row.priceCtrl.text = _lastPrice(item.id);
    });
  }

  double get _total => _rows.fold(0.0, (t, r) => t + r.quantity * r.price);

  double? get _left => double.tryParse(_balance.text.trim());
  bool get _outside => _left != null && _total > _left! + 0.001;

  bool get _valid =>
      _rows.every((r) => r.valid) &&
      _budget.text.trim().isNotEmpty &&
      _left != null &&
      _left! >= 0 &&
      _bucket != null &&
      (_bucket != 'FEES' || _ledger != null) &&
      (_linked || (_dept.text.trim().isNotEmpty && _just.text.trim().isNotEmpty));

  void _finish(bool submit) {
    final d = _requiredBy;
    final requisitionId = widget.requisition?.id ?? widget.existing?.requisitionId ?? 0;
    Navigator.pop(
      context,
      PrFormResult({
        if (requisitionId != 0) 'requisitionId': requisitionId,
        if (!_linked) 'requestingDepartment': _dept.text.trim(),
        'justification': _just.text.trim(),
        'budgetLine': _budget.text.trim(),
        'budgetBalance': double.parse(_left!.toStringAsFixed(2)),
        'bucket': _bucket,
        if (_ledger != null) 'ledgerLine': _ledger,
        if (d != null)
          'requiredBy': '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
        'items': [
          for (final r in _rows)
            {
              'itemId': r.item!.id,
              'quantity': r.quantity,
              'estimatedUnitPrice': r.price,
              if (r.remarks.isNotEmpty) 'remarks': r.remarks,
            }
        ],
      }, submit),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = _requiredBy ?? today.add(const Duration(days: 14));
    final d = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(today) ? today : initial,
      firstDate: today,
      lastDate: today.add(const Duration(days: 730)),
    );
    if (d != null && mounted) setState(() => _requiredBy = d);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(widget.existing == null ? 'Raise purchase request' : 'Edit ${widget.existing!.number}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!_linked) ...[
              TextField(
                controller: _dept,
                maxLength: 150,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Department *', counterText: ''),
              ),
              const SizedBox(height: 12),
            ],
            for (final r in _rows) _rowView(r, t),
            if (!_linked)
              TextButton.icon(
                onPressed: () => setState(() => _rows.add(_Row())),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add item'),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _just,
              minLines: 2,
              maxLines: 4,
              maxLength: 1000,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: _linked ? 'Justification' : 'Justification *'),
            ),
            InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(
                    labelText: 'Required by (optional)', suffixIcon: Icon(Icons.calendar_today_rounded)),
                child: Text(_requiredBy == null ? 'Not set' : dmy(_requiredBy!)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _budget,
              maxLength: 150,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Budget line *', counterText: ''),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _balance,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Left on this budget line (USD) *',
                errorText: _balance.text.trim().isEmpty
                    ? null
                    : _left == null
                        ? 'Enter a number'
                        : _left! < 0
                            ? 'Cannot be negative. Enter 0 if nothing is left.'
                            : null,
              ),
            ),
            const SizedBox(height: 12),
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
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _ledger,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Fees ledger line *'),
                items: [for (final e in kLedgerLines.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _ledger = v),
              ),
            ],
            const SizedBox(height: 12),
            Text('Estimated total ${money(_total)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            if (_total <= 0)
              Text('The total must be more than \$0: enter a quantity and price above 0 for every item.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_outside)
              Text('Outside budget: OD1, OD2 and the RA must sign.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            Text('Signatures: ${[
              'Headmaster', // every request (PROC-003 s.7)
              'OM',
              if (_outside || _total > 300) ...['OD1', 'OD2'],
              if (_outside || _total > 1000) 'RA',
            ].join(' > ')}'),
            Text(_total >= 500 ? 'Three written quotations are needed before the order.' : 'No quotation is needed below USD 500.'),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        OutlinedButton(onPressed: _valid ? () => _finish(false) : null, child: const Text('Save draft')),
        FilledButton(onPressed: _valid ? () => _finish(true) : null, child: const Text('Submit for approval')),
      ],
    );
  }

  Widget _rowView(_Row r, TextTheme t) {
    final taken = {for (final o in _rows) if (!identical(o, r) && o.item != null) o.item!.id};
    final rec = r.item == null ? null : widget.recommendations[r.item!.id];
    return Padding(
      key: r.key,
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: _linked
                ? Text(r.item!.label, style: const TextStyle(fontWeight: FontWeight.w600))
                : DropdownButtonFormField<int>(
                    value: r.item?.id,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Item *'),
                    items: [
                      // Keep the current item selectable even if it was deactivated since.
                      if (r.item != null && !widget.catalogue.any((i) => i.id == r.item!.id))
                        DropdownMenuItem(value: r.item!.id, child: Text(r.item!.label, overflow: TextOverflow.ellipsis)),
                      for (final i in widget.catalogue)
                        if (!taken.contains(i.id))
                          DropdownMenuItem(value: i.id, child: Text(i.label, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (id) {
                      final item = widget.catalogue.where((i) => i.id == id).firstOrNull;
                      if (item != null) _pick(r, item);
                    },
                  ),
          ),
          if (_rows.length > 1)
            IconButton(
              tooltip: 'Remove',
              onPressed: () => setState(() {
                _rows.remove(r);
                // The text fields still use the controllers until this frame is rebuilt.
                WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
              }),
              icon: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
            ),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: r.qtyCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Quantity${r.item == null ? '' : ' (${r.item!.uom})'} *',
                errorText: _Row.amountError(r.qtyCtrl) ?? (r.overMax ? 'At most ${qty(r.max!)}' : null),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: r.priceCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Est. unit price (USD) *', errorText: _Row.amountError(r.priceCtrl)),
            ),
          ),
        ]),
        if (!_linked && rec != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Recommended ${qty(rec.quantity)}. ${rec.explanation}', style: t.labelSmall),
          )
        else if (_linked && r.max != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Shortage verified by Stores: ${qty(r.max!)}', style: t.labelSmall),
          ),
      ]),
    );
  }
}
