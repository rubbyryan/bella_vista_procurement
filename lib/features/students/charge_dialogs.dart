import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart' show qty;
import '../../core/state.dart';
import '../../core/student_store.dart';
import '../../core/widgets.dart';
import 'student_dialog.dart';

/// The fields that every charge has: fee, period, amount when the price list has none, and dates.
class _ChargeFields extends StatefulWidget {
  const _ChargeFields({super.key, required this.fees, required this.prices, required this.onChanged});
  final List<FeeType> fees;

  /// Prices the chosen fee has for the students being charged; null where there is none.
  final Set<double?> Function(FeeType fee) prices;

  /// The request body, or null while something is missing.
  final ValueChanged<Map<String, dynamic>?> onChanged;

  @override
  State<_ChargeFields> createState() => _ChargeFieldsState();
}

class _ChargeFieldsState extends State<_ChargeFields> {
  FeeType? _fee;
  final _period = TextEditingController();
  final _amount = TextEditingController();
  DateTime? _due, _from, _to;

  @override
  void dispose() {
    _period.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _changed(VoidCallback f) {
    setState(f);
    final fee = _fee;
    final amount = double.tryParse(_amount.text.trim());
    final needsAmount = fee != null && widget.prices(fee).contains(null);
    final ok = fee != null &&
        _period.text.trim().isNotEmpty &&
        (!needsAmount || (amount != null && amount > 0)) &&
        (!fee.isMeals || (_from != null && _to != null && !_to!.isBefore(_from!)));
    widget.onChanged(!ok
        ? null
        : {
            'feeTypeId': fee.id,
            'period': _period.text.trim(),
            if (needsAmount) 'amount': amount,
            if (_due != null) 'dueDate': isoDate(_due!),
            if (fee.isMeals) 'coversFrom': isoDate(_from!),
            if (fee.isMeals) 'coversTo': isoDate(_to!),
          });
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    final fee = _fee;
    final prices = fee == null ? <double?>{} : widget.prices(fee);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      DropdownButtonFormField<FeeType>(
        value: widget.fees.contains(fee) ? fee : null,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'What is it for? *'),
        items: [for (final f in widget.fees) DropdownMenuItem(value: f, child: Text(f.name))],
        onChanged: (v) => _changed(() => _fee = v),
      ),
      gap,
      TextField(
        controller: _period,
        maxLength: 60,
        onChanged: (_) => _changed(() {}),
        decoration: const InputDecoration(labelText: 'Term or month, e.g. Term 1 2027 *', counterText: ''),
      ),
      gap,
      if (prices.contains(null))
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => _changed(() {}),
          decoration: const InputDecoration(
              labelText: 'Amount (USD) *', helperText: 'The price list has no price for this fee yet.'),
        )
      else if (fee != null)
        Text('Price list: ${prices.map((p) => money(p!)).join(' or ')}'),
      if (fee != null) gap,
      if (fee != null && fee.isMeals) ...[
        DateField('First lunch day *', _from, (d) => _changed(() => _from = d)),
        gap,
        DateField('Last lunch day *', _to, (d) => _changed(() => _to = d)),
        const SizedBox(height: 4),
        const Text('The student is on the diners list for these days once this is fully paid.'),
        gap,
      ],
      DateField('Pay by', _due, (d) => _changed(() => _due = d)),
    ]);
  }
}

/// Invoices one student.
class ChargeDialog extends ConsumerStatefulWidget {
  const ChargeDialog(this.student, {super.key});
  final Student student;
  @override
  ConsumerState<ChargeDialog> createState() => _ChargeDialogState();
}

class _ChargeDialogState extends ConsumerState<ChargeDialog> {
  Map<String, dynamic>? _body;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Charge ${widget.student.name}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: AsyncBody<List<FeeType>>(
              value: ref.watch(feeTypesP),
              onRetry: () => ref.invalidate(feeTypesP),
              builder: (fees) => _ChargeFields(
                fees: fees.where((f) => f.active && f.appliesTo(widget.student.residence)).toList(),
                prices: (f) => {f.priceFor(widget.student.section)},
                onChanged: (b) => setState(() => _body = b),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed:
                _body == null ? null : () => Navigator.pop(context, {..._body!, 'studentId': widget.student.id}),
            child: const Text('Charge'),
          ),
        ],
      );
}

/// The same charge for a class, a school section or everyone.
class BulkChargeDialog extends ConsumerStatefulWidget {
  const BulkChargeDialog(this.students, {super.key});
  final List<Student> students;
  @override
  ConsumerState<BulkChargeDialog> createState() => _BulkChargeDialogState();
}

class _BulkChargeDialogState extends ConsumerState<BulkChargeDialog> {
  String _section = '', _residence = '', _class = '';
  Map<String, dynamic>? _body;

  List<Student> get _matching => widget.students
      .where((s) => s.active)
      .where((s) => _section.isEmpty || s.section == _section)
      .where((s) => _residence.isEmpty || s.residence == _residence)
      .where((s) => _class.isEmpty || s.className == _class)
      .toList();

  Widget _pick(String label, String value, Map<String, String> options, ValueChanged<String> set) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          value: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            const DropdownMenuItem(value: '', child: Text('All')),
            for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          // the prices depend on who is charged, so the fee is chosen again
          onChanged: (v) => setState(() {
            set(v ?? '');
            _body = null;
          }),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final classes = widget.students.where((s) => s.active).map((s) => s.className).toSet().toList()..sort();
    final n = _matching.length;
    return AlertDialog(
      title: const Text('Charge a class'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 6),
            _pick('School', _section, kSections, (v) => _section = v),
            _pick('Grade or form', _class, {for (final c in classes) c: c}, (v) => _class = v),
            _pick('Boarders or day scholars', _residence, kResidences, (v) => _residence = v),
            Text(n == 1 ? '1 student matches.' : '$n students match.'),
            const SizedBox(height: 12),
            AsyncBody<List<FeeType>>(
              value: ref.watch(feeTypesP),
              onRetry: () => ref.invalidate(feeTypesP),
              builder: (fees) => _ChargeFields(
                key: ValueKey('$_section|$_class|$_residence'),
                fees: fees.where((f) => f.active && _matching.any((s) => f.appliesTo(s.residence))).toList(),
                prices: (f) =>
                    {for (final s in _matching.where((s) => f.appliesTo(s.residence))) f.priceFor(s.section)},
                onChanged: (b) => setState(() => _body = b),
              ),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _body == null || n == 0
              ? null
              : () => Navigator.pop(context, {
                    ..._body!,
                    if (_section.isNotEmpty) 'section': _section,
                    if (_class.isNotEmpty) 'className': _class,
                    if (_residence.isNotEmpty) 'residence': _residence,
                  }),
          child: const Text('Charge'),
        ),
      ],
    );
  }
}

/// Invoices uniforms by item and size at the listed price. Stores hands them over once it is paid.
class UniformInvoiceDialog extends ConsumerStatefulWidget {
  const UniformInvoiceDialog(this.student, {super.key});
  final Student student;
  @override
  ConsumerState<UniformInvoiceDialog> createState() => _UniformInvoiceDialogState();
}

class _UniformInvoiceDialogState extends ConsumerState<UniformInvoiceDialog> {
  final Map<int, int> _qty = {};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final prices = ref.watch(uniformPricesP).valueOrNull ?? const <UniformPrice>[];
    final total = prices.fold(0.0, (a, p) => a + p.price * (_qty[p.itemId] ?? 0));
    return AlertDialog(
      title: Text('Uniforms for ${widget.student.name}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: AsyncBody<List<UniformPrice>>(
            value: ref.watch(uniformPricesP),
            onRetry: () => ref.invalidate(uniformPricesP),
            builder: (l) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (l.isEmpty)
                const Text('No uniform has a selling price yet. The Operations Manager or HOA sets prices under '
                    'Student payments, Price list.')
              else ...[
                TextField(
                  onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                  decoration: const InputDecoration(labelText: 'Search item or size', prefixIcon: Icon(Icons.search_rounded)),
                ),
                const SizedBox(height: 8),
                for (final p in l.where((p) => _q.isEmpty || '${p.code} ${p.name}'.toLowerCase().contains(_q)))
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name),
                        Text('${money(p.price)} | ${qty(p.inStock)} in stock', style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                    IconButton(
                      tooltip: 'One less ${p.name}',
                      onPressed: (_qty[p.itemId] ?? 0) == 0
                          ? null
                          : () => setState(() => _qty[p.itemId] = _qty[p.itemId]! - 1),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                    SizedBox(width: 24, child: Text('${_qty[p.itemId] ?? 0}', textAlign: TextAlign.center)),
                    IconButton(
                      tooltip: 'One more ${p.name}',
                      onPressed: () => setState(() => _qty[p.itemId] = (_qty[p.itemId] ?? 0) + 1),
                      icon: const Icon(Icons.add_circle_outline_rounded),
                    ),
                  ]),
                const SizedBox(height: 12),
                Text('Total ${money(total)}', style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: total <= 0
              ? null
              : () => Navigator.pop(context, [
                    for (final e in _qty.entries)
                      if (e.value > 0) {'itemId': e.key, 'quantity': e.value},
                  ]),
          child: const Text('Create invoice'),
        ),
      ],
    );
  }
}
