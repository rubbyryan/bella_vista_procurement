import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/student_store.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';
import 'receipt_dialogs.dart';
import 'student_dialog.dart';

/// Money received per fee income type, the change imprest register (FRM-76) and the price list.
class StudentMoneyPage extends ConsumerStatefulWidget {
  const StudentMoneyPage({super.key, this.initialTab});
  final String? initialTab;
  @override
  ConsumerState<StudentMoneyPage> createState() => _StudentMoneyPageState();
}

class _StudentMoneyPageState extends ConsumerState<StudentMoneyPage> {
  static DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  late String _tab = widget.initialTab == 'hp4' ? 'hp4' : 'collections';
  DateTime _from = _today, _to = _today;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Student payments',
      subtitle: 'Money received from students, kept apart by fee income type.',
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'collections', label: Text('Received')),
              ButtonSegment(value: 'hp4', label: Text('To post to HP4')),
              ButtonSegment(value: 'imprest', label: Text('Change imprest')),
              ButtonSegment(value: 'prices', label: Text('Price list')),
            ],
            selected: {_tab},
            onSelectionChanged: (x) => setState(() => _tab = x.first),
          ),
        ),
        ...switch (_tab) {
          'hp4' => [_Hp4Tab(canPost: me.role == Role.hoa)],
          'imprest' => [_ImprestTab(canRestore: me.role == Role.om)],
          'prices' => [_FeesPanel(canEdit: canSetPrices(me.role)), _UniformPricesPanel(canEdit: canSetPrices(me.role))],
          _ => _collections(),
        },
      ],
    );
  }

  List<Widget> _collections() {
    final range = (from: _from, to: _to);
    return [
      Panel(
        child: Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(width: 200, child: DateField('From', _from, (d) => setState(() {
                _from = d;
                if (_to.isBefore(d)) _to = d;
              }))),
          SizedBox(width: 200, child: DateField('To', _to, (d) => setState(() {
                _to = d;
                if (_from.isAfter(d)) _from = d;
              }))),
        ]),
      ),
      AsyncBody<StudentCollections>(
        value: ref.watch(studentCollectionsP(range)),
        onRetry: () => ref.invalidate(studentCollectionsP(range)),
        builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ResponsiveGrid(children: [
            KpiCard(label: 'Received', value: money(c.total), icon: Icons.payments_rounded),
            for (final b in kBuckets.entries)
              KpiCard(
                label: b.value,
                value: money(c.byBucket.where((x) => x.bucket == b.key).fold(0.0, (a, x) => a + x.amount)),
                icon: switch (b.key) {
                  'TRANSPORT' => Icons.directions_bus_rounded,
                  'FEES' => Icons.school_rounded,
                  _ => Icons.checkroom_rounded,
                },
              ),
          ]),
          const SizedBox(height: 16),
          ResponsiveGrid(minWidth: 300, children: [
            _Totals('Received by ledger line', {for (final b in c.byBucket) fundingLabel(b.bucket, b.ledgerLine): b.amount}),
            _Totals('Received by method', {for (final m in c.byMethod.entries) kPaymentMethods[m.key] ?? m.key: m.value}),
            _Totals('Still owing today', {for (final b in c.owing) fundingLabel(b.bucket, b.ledgerLine): b.amount}),
          ]),
          const SizedBox(height: 16),
          Panel(
            title: 'Receipts',
            child: Column(children: [
              if (c.receipts.isEmpty) const Text('No receipts in these days.'),
              for (final r in c.receipts) ReceiptTile(r, showStudent: true),
            ]),
          ),
        ]),
      ),
    ];
  }
}

class _Totals extends StatelessWidget {
  const _Totals(this.title, this.rows);
  final String title;
  final Map<String, double> rows;

  @override
  Widget build(BuildContext context) => Panel(
        title: title,
        child: Column(children: [
          if (rows.isEmpty) const Text('Nothing.'),
          for (final e in rows.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [Expanded(child: Text(e.key)), Text(money(e.value))]),
            ),
        ]),
      );
}

/// Money receipted but not yet in the HP4 balance. The HOA posts it when it arrives.
class _Hp4Tab extends ConsumerWidget {
  const _Hp4Tab({required this.canPost});
  final bool canPost;

  static double _sum(Iterable<Hp4Waiting> l) => l.fold(0, (a, x) => a + x.amount);

  Future<void> _post(BuildContext context, WidgetRef ref, String bucket, List<Hp4Waiting> days) async {
    final upTo = await showDialog<DateTime>(
      context: context,
      builder: (_) => _PostToHp4Dialog(kBuckets[bucket] ?? bucket, days),
    );
    if (upTo == null || !context.mounted) return;
    final amount = (_sum(days.where((d) => !d.day.isAfter(upTo))) * 100).round() / 100;
    await act(context, ref, () => ref.read(repoProvider).postStudentMoneyToHp4(bucket, upTo, amount),
        '${money(amount)} posted to HP4.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncBody<List<Hp4Waiting>>(
        value: ref.watch(hp4WaitingP),
        onRetry: () => ref.invalidate(hp4WaitingP),
        builder: (l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ResponsiveGrid(children: [
            KpiCard(label: 'Not yet in HP4', value: money(_sum(l)), icon: Icons.move_to_inbox_rounded),
          ]),
          if (l.isEmpty) ...[
            const SizedBox(height: 16),
            const Panel(child: Text('All student money has been posted to HP4.')),
          ],
          for (final b in kBuckets.entries)
            if (l.any((x) => x.bucket == b.key)) ...[
              const SizedBox(height: 16),
              Panel(
                title: '${b.value}: ${money(_sum(l.where((x) => x.bucket == b.key)))}',
                trailing: canPost
                    ? FilledButton(
                        onPressed: () => _post(context, ref, b.key, l.where((x) => x.bucket == b.key).toList()),
                        child: const Text('Post to HP4'))
                    : null,
                child: Column(children: [
                  for (final x in l.where((x) => x.bucket == b.key))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(child: Text('${dmy(x.day)}, ${x.receipts} receipt${x.receipts == 1 ? '' : 's'}')),
                        Text(money(x.amount)),
                      ]),
                    ),
                ]),
              ),
            ],
        ]),
      );
}

class _PostToHp4Dialog extends StatefulWidget {
  const _PostToHp4Dialog(this.bucket, this.days);
  final String bucket;
  final List<Hp4Waiting> days; // oldest first
  @override
  State<_PostToHp4Dialog> createState() => _PostToHp4DialogState();
}

class _PostToHp4DialogState extends State<_PostToHp4Dialog> {
  late DateTime _upTo = widget.days.last.day;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Post ${widget.bucket} to HP4'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 6),
            DropdownButtonFormField<DateTime>(
              value: _upTo,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Money received up to'),
              items: [for (final d in widget.days) DropdownMenuItem(value: d.day, child: Text(dmy(d.day)))],
              onChanged: (v) => setState(() => _upTo = v ?? _upTo),
            ),
            const SizedBox(height: 12),
            Text('Amount: ${money(_Hp4Tab._sum(widget.days.where((d) => !d.day.isAfter(_upTo))))}',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('Post only once the money has arrived and you have checked this amount.'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _upTo), child: const Text('It has arrived, post it')),
        ],
      );
}

class _ImprestTab extends ConsumerWidget {
  const _ImprestTab({required this.canRestore});
  final bool canRestore;

  Future<void> _restore(BuildContext context, WidgetRef ref, ChangeImprest c) async {
    final from = c.restoreFrom.map((b) => '${money(b.amount)} from ${kBuckets[b.bucket]}').join(', ');
    final ok = await confirmDialog(context,
        title: 'Restore ${money(c.toRestore)}?',
        message: 'After the drop safe count, take $from, in small notes and coins. '
            'The imprest is then back at ${money(c.ceiling)}.',
        confirmLabel: 'Restored');
    if (!ok || !context.mounted) return;
    await act(context, ref, () => ref.read(repoProvider).restoreImprest(c.toRestore), 'Change imprest restored.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncBody<ChangeImprest>(
        value: ref.watch(changeImprestP),
        onRetry: () => ref.invalidate(changeImprestP),
        builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ResponsiveGrid(children: [
            KpiCard(label: 'Should be in the box (of ${money(c.ceiling)})', value: money(c.inBox), icon: Icons.savings_rounded),
            KpiCard(label: 'To restore', value: money(c.toRestore), icon: Icons.sync_rounded, warn: c.toRestore > 0),
          ]),
          const SizedBox(height: 16),
          Panel(
            title: 'Change imprest register (FRM-76)',
            trailing: canRestore && c.toRestore > 0
                ? FilledButton(onPressed: () => _restore(context, ref, c), child: const Text('Restore'))
                : null,
            child: Column(children: [
              if (c.uses.isEmpty) const Text('Not used yet.'),
              for (final r in c.uses)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  title: Text('${r.number} | ${r.studentName}'),
                  subtitle: Text('Handed over ${money(r.tendered ?? 0)}, due ${money(r.amount)}'
                      ' | ${kBuckets[r.bucket]}${r.receivedAt == null ? '' : ' | ${stamp(r.receivedAt!)}'}'
                      '${r.restoredAt == null ? '' : '\nRestored ${stamp(r.restoredAt!)} by ${r.restoredBy}'}'),
                  trailing: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(money(r.change), style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (r.restoredAt != null)
                      const StatusChip('Restored', StatusKind.success)
                    else if (r.reversed)
                      const StatusChip('Reversed', StatusKind.neutral)
                    else
                      const StatusChip('To restore', StatusKind.pending),
                  ]),
                ),
            ]),
          ),
        ]),
      );
}

class _FeesPanel extends ConsumerWidget {
  const _FeesPanel({required this.canEdit});
  final bool canEdit;

  Future<void> _edit(BuildContext context, WidgetRef ref, [FeeType? f]) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _FeeDialog(f));
    if (body == null || !context.mounted) return;
    await act(context, ref, () => ref.read(repoProvider).saveFeeType(f?.id, body), 'Price list updated.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String price(double? p) => p == null ? 'entered per invoice' : money(p);
    return AsyncBody<List<FeeType>>(
      value: ref.watch(feeTypesP),
      onRetry: () => ref.invalidate(feeTypesP),
      builder: (l) => Panel(
        title: 'Fees and transport',
        trailing: canEdit ? TextButton(onPressed: () => _edit(context, ref), child: const Text('Add')) : null,
        child: Column(children: [
          for (final f in l)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(f.name),
              subtitle: Text('${fundingLabel(f.bucket, f.ledgerLine)}\n'
                  'Primary: ${price(f.primaryPrice)} | High School: ${price(f.highPrice)}'),
              trailing: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (!f.active) const StatusChip('Not used', StatusKind.neutral),
                if (canEdit)
                  IconButton(
                      tooltip: 'Edit ${f.name}', onPressed: () => _edit(context, ref, f), icon: const Icon(Icons.edit_rounded)),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _FeeDialog extends StatefulWidget {
  const _FeeDialog(this.fee);
  final FeeType? fee;
  @override
  State<_FeeDialog> createState() => _FeeDialogState();
}

class _FeeDialogState extends State<_FeeDialog> {
  late final _name = TextEditingController(text: widget.fee?.name);
  late final _primary = TextEditingController(text: widget.fee?.primaryPrice?.toStringAsFixed(2));
  late final _high = TextEditingController(text: widget.fee?.highPrice?.toStringAsFixed(2));
  late String? _bucket = widget.fee?.bucket;
  late String? _ledger = (widget.fee?.ledgerLine.isEmpty ?? true) ? null : widget.fee!.ledgerLine;
  late bool _active = widget.fee?.active ?? true;

  @override
  void dispose() {
    _name.dispose();
    _primary.dispose();
    _high.dispose();
    super.dispose();
  }

  static bool _priceOk(TextEditingController c) =>
      c.text.trim().isEmpty || (double.tryParse(c.text.trim()) ?? 0) > 0;

  bool get _ok =>
      _name.text.trim().isNotEmpty &&
      _bucket != null &&
      (_bucket != 'FEES' || _ledger != null) &&
      _priceOk(_primary) &&
      _priceOk(_high);

  Widget _price(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label, errorText: _priceOk(c) ? null : 'Enter an amount above 0'),
        ),
      );

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.fee == null ? 'Add to the price list' : 'Edit ${widget.fee!.name}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 6),
              TextField(
                controller: _name,
                maxLength: 100,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Name, e.g. a transport route *', counterText: ''),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _bucket,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Fee income type *'),
                items: [
                  for (final e in kBuckets.entries)
                    if (e.key != 'UNIFORMS_AND_REGALIA') DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _bucket = v),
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
              _price(_primary, 'Price for Primary (USD)'),
              _price(_high, 'Price for High School (USD)'),
              const SizedBox(height: 8),
              const Text('Without a price, the amount is entered on each invoice. '
                  'A new price does not change invoices already raised.'),
              if (widget.fee != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                  title: const Text('In use'),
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
                      'name': _name.text.trim(),
                      'bucket': _bucket,
                      if (_bucket == 'FEES') 'ledgerLine': _ledger,
                      if (_primary.text.trim().isNotEmpty) 'primaryPrice': double.parse(_primary.text.trim()),
                      if (_high.text.trim().isNotEmpty) 'highPrice': double.parse(_high.text.trim()),
                      'active': _active,
                    }),
            child: const Text('Save'),
          ),
        ],
      );
}

class _UniformPricesPanel extends ConsumerWidget {
  const _UniformPricesPanel({required this.canEdit});
  final bool canEdit;

  Future<void> _set(BuildContext context, WidgetRef ref, [UniformPrice? p]) async {
    final v = await showDialog<({int itemId, double price})>(context: context, builder: (_) => _UniformPriceDialog(p));
    if (v == null || !context.mounted) return;
    await act(context, ref, () => ref.read(repoProvider).setUniformPrice(v.itemId, v.price), 'Price saved.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncBody<List<UniformPrice>>(
        value: ref.watch(uniformPricesP),
        onRetry: () => ref.invalidate(uniformPricesP),
        builder: (l) => Panel(
          title: 'Uniforms and regalia',
          trailing: canEdit ? TextButton(onPressed: () => _set(context, ref), child: const Text('Add')) : null,
          child: Column(children: [
            if (l.isEmpty) const Text('No uniform has a selling price yet. Each size is its own stores item.'),
            for (final p in l)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: Text(p.name),
                subtitle: Text('${p.code} | ${qty(p.inStock)} in stock'),
                trailing: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(money(p.price), style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (canEdit)
                    IconButton(
                        tooltip: 'Change price of ${p.name}',
                        onPressed: () => _set(context, ref, p),
                        icon: const Icon(Icons.edit_rounded)),
                ]),
              ),
          ]),
        ),
      );
}

class _UniformPriceDialog extends ConsumerStatefulWidget {
  const _UniformPriceDialog(this.current);
  final UniformPrice? current;
  @override
  ConsumerState<_UniformPriceDialog> createState() => _UniformPriceDialogState();
}

class _UniformPriceDialogState extends ConsumerState<_UniformPriceDialog> {
  late int? _item = widget.current?.itemId;
  late final _price = TextEditingController(text: widget.current?.price.toStringAsFixed(2));

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final price = double.tryParse(_price.text.trim());
    return AlertDialog(
      title: Text(widget.current == null ? 'Price a uniform item' : widget.current!.name),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 6),
          if (widget.current == null)
            AsyncBody<List<Item>>(
              value: ref.watch(itemsP),
              onRetry: () => ref.invalidate(itemsP),
              builder: (all) {
                final active = all.where((i) => i.active).toList();
                final uniforms = active
                    .where((i) => '${i.departmentName} ${i.categoryName}'.toLowerCase().contains(RegExp('uniform|regalia')))
                    .toList();
                return DropdownButtonFormField<int>(
                  value: _item,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Item and size *'),
                  items: [
                    for (final i in uniforms.isEmpty ? active : uniforms)
                      DropdownMenuItem(value: i.id, child: Text(i.label, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _item = v),
                );
              },
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Selling price (USD) *'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed:
              _item == null || price == null || price <= 0 ? null : () => Navigator.pop(context, (itemId: _item!, price: price)),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
