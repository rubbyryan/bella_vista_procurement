import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';

/// The onsite petty cash imprest (BVC-BOP-FIN-028 s.4), kept by the Operations Manager.
class PettyCashPage extends ConsumerStatefulWidget {
  const PettyCashPage({super.key});
  @override
  ConsumerState<PettyCashPage> createState() => _PettyCashPageState();
}

class _PettyCashPageState extends ConsumerState<PettyCashPage> {
  String _tab = 'spends';

  Future<void> _payOut(PettySummary s) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _SpendDialog(cash: s.cash));
    if (body == null || !mounted) return;
    await act(context, ref, () => ref.read(repoProvider).recordPettySpend(body), 'Petty cash voucher recorded.');
  }

  Future<void> _acquit(PettySpend sp) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _AcquitDialog(sp));
    if (body == null || !mounted) return;
    await act(context, ref, () => ref.read(repoProvider).acquitPettySpend(sp.id, body), 'Acquitted.');
  }

  Future<void> _request(PettySummary s) async {
    final body = s.issued
        ? await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _TopUpDialog(s))
        : <String, dynamic>{'type': 'INITIAL'};
    if (body == null || !mounted) return;
    await act(context, ref, () => ref.read(repoProvider).createPettyRequest(body),
        'Request sent to OD1 and OD2 for approval.');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final summary = ref.watch(pettyCashP).valueOrNull;
    final isOm = me.role == Role.om;
    return PageBody(
      title: 'Petty cash',
      subtitle: 'USD 400 imprest kept by the Operations Manager for urgent local purchases in Mazowe. '
          'Topped up weekly from HP4 with OD1 and OD2 approval.',
      actions: [
        if (isOm && summary != null && summary.openRequest == null)
          OutlinedButton.icon(
            onPressed: () => _request(summary),
            icon: const Icon(Icons.request_quote_rounded),
            label: Text(summary.issued ? 'Request top-up' : 'Request the imprest'),
          ),
        if (isOm && summary != null && summary.issued)
          FilledButton.icon(
            style: ctaStyle(context),
            onPressed: summary.cash > 0 ? () => _payOut(summary) : null,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Pay out'),
          ),
      ],
      children: [
        AsyncBody<PettySummary>(
          value: ref.watch(pettyCashP),
          onRetry: () => ref.invalidate(pettyCashP),
          builder: (s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ResponsiveGrid(children: [
              KpiCard(
                  label: 'Cash in the box (of ${money(s.ceiling)})',
                  value: s.issued ? money(s.cash) : 'Not issued',
                  icon: Icons.savings_rounded),
              KpiCard(
                  label: 'Receipts to claim (${s.unclaimedCount})', value: money(s.unclaimed), icon: Icons.receipt_long_rounded),
              KpiCard(
                label: s.overdueCount > 0 ? 'Awaiting receipt, ${s.overdueCount} overdue' : 'Awaiting receipt',
                value: '${s.openCount}',
                icon: Icons.hourglass_bottom_rounded,
                warn: s.overdueCount > 0,
              ),
            ]),
            if (s.openRequest != null) ...[
              const SizedBox(height: 16),
              Panel(
                title: 'Open request',
                child: ListRow(
                  path: '/app/petty-cash/requests/${s.openRequest!.id}',
                  ref: s.openRequest!.number,
                  a: s.openRequest!.typeLabel,
                  b: 'Requested by ${s.openRequest!.requestedBy}',
                  amount: s.openRequest!.amount,
                  date: s.openRequest!.requestedAt,
                  chip: StatePill(s.openRequest!.status),
                ),
              ),
            ],
          ]),
        ),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'spends', label: Text('Petty cash vouchers')),
            ButtonSegment(value: 'requests', label: Text('Requests')),
          ],
          selected: {_tab},
          onSelectionChanged: (x) => setState(() => _tab = x.first),
        ),
        if (_tab == 'spends')
          AsyncBody<List<PettySpend>>(
            value: ref.watch(pettySpendsP),
            onRetry: () => ref.invalidate(pettySpendsP),
            builder: (l) => Panel(
              child: Column(children: [
                if (l.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nothing paid out yet.')),
                for (var i = 0; i < l.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _SpendTile(l[i], onAcquit: isOm && l[i].isOpen ? () => _acquit(l[i]) : null),
                ],
              ]),
            ),
          )
        else
          AsyncBody<List<PettyRequest>>(
            value: ref.watch(pettyRequestsP),
            onRetry: () => ref.invalidate(pettyRequestsP),
            builder: (l) => Panel(
              child: Column(children: [
                const RowHeader(['Reference', 'Type', 'Requested by', 'Amount', 'Date', 'Status']),
                if (l.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No requests yet.')),
                for (var i = 0; i < l.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListRow(
                    path: '/app/petty-cash/requests/${l[i].id}',
                    ref: l[i].number,
                    a: l[i].typeLabel,
                    b: l[i].requestedBy,
                    amount: l[i].amount,
                    date: l[i].requestedAt,
                    chip: StatePill(l[i].status),
                  ),
                ],
              ]),
            ),
          ),
      ],
    );
  }
}

class _SpendTile extends StatelessWidget {
  const _SpendTile(this.s, {this.onAcquit});
  final PettySpend s;
  final VoidCallback? onAcquit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 320,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s.number} | ${s.description}', style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              '${s.recipient} | ${s.funding}${s.category.isEmpty ? '' : ' | ${s.category}'}'
              '${s.spentOn == null ? '' : ' | ${dmy(s.spentOn!)}'}'
              '${s.receiptRef.isEmpty ? '' : ' | receipt ${s.receiptRef}'}'
              '${s.requestNumber.isEmpty ? '' : ' | claimed on ${s.requestNumber}'}',
              style: t.bodySmall,
            ),
          ]),
        ),
        Text(s.isOpen ? '${money(s.given)} given' : money(s.spent ?? s.given),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        if (s.overdue)
          const StatusChip('Overdue', StatusKind.danger)
        else
          StatePill(s.status),
        if (s.isOpen && s.dueBy != null) Text('Due ${dmy(s.dueBy!)}', style: t.bodySmall),
        if (s.signatureId != null) SignatureImage(s.signatureId!, s.recipient),
        if (onAcquit != null) OutlinedButton(onPressed: onAcquit, child: const Text('Receipt back')),
      ]),
    );
  }
}

/// FRM-19: one payment from the box, signed by whoever takes the cash.
class _SpendDialog extends StatefulWidget {
  const _SpendDialog({required this.cash});
  final double cash;
  @override
  State<_SpendDialog> createState() => _SpendDialogState();
}

class _SpendDialogState extends State<_SpendDialog> {
  final _what = TextEditingController();
  final _amount = TextEditingController();
  final _recipient = TextEditingController();
  final _receipt = TextEditingController();
  final _pad = GlobalKey<SignatureFieldState>();
  String? _category, _bucket, _ledger;
  bool _receiptInHand = true;
  bool _signed = false;

  @override
  void dispose() {
    _what.dispose();
    _amount.dispose();
    _recipient.dispose();
    _receipt.dispose();
    super.dispose();
  }

  double? get _value => double.tryParse(_amount.text.trim());

  String? get _amountError {
    if (_amount.text.trim().isEmpty) return null;
    final v = _value;
    if (v == null) return 'Enter a number';
    if (v <= 0) return 'Must be more than 0';
    if (v > widget.cash + 0.001) return 'The box holds ${money(widget.cash)}';
    return null;
  }

  bool get _ok =>
      _what.text.trim().isNotEmpty &&
      _value != null &&
      _amountError == null &&
      _recipient.text.trim().isNotEmpty &&
      _bucket != null &&
      (_bucket != 'FEES' || _ledger != null) &&
      (!_receiptInHand || _receipt.text.trim().isNotEmpty) &&
      _signed;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return AlertDialog(
      title: const Text('Pay out petty cash'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Only urgent local purchases in Mazowe. The box holds ${money(widget.cash)}.'),
            gap,
            TextField(
              controller: _what,
              maxLength: 500,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'What is it for? *', counterText: ''),
            ),
            gap,
            DropdownButtonFormField<String>(
              value: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Cost category'),
              items: [for (final c in kCostCategories) DropdownMenuItem(value: c, child: Text(c))],
              onChanged: (v) => setState(() => _category = v),
            ),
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
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Amount (USD) *', errorText: _amountError),
            ),
            gap,
            TextField(
              controller: _recipient,
              maxLength: 150,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Paid to (person taking the cash) *', counterText: ''),
            ),
            gap,
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _receiptInHand,
              onChanged: (v) => setState(() => _receiptInHand = v),
              title: const Text('Receipt in hand'),
              subtitle: Text(_receiptInHand
                  ? 'Already bought: record the receipt now.'
                  : 'Cash handed out to buy: the receipt and change are due within 2 working days.'),
            ),
            if (_receiptInHand)
              TextField(
                controller: _receipt,
                maxLength: 120,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Receipt number *', counterText: ''),
              ),
            gap,
            const Text('Signature of the person taking the cash *'),
            const SizedBox(height: 8),
            SignatureField(key: _pad, onChanged: (x) => setState(() => _signed = x)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !_ok
              ? null
              : () async {
                  final image = await _pad.currentState!.capture();
                  if (!context.mounted) return;
                  Navigator.pop(context, <String, dynamic>{
                    'description': _what.text.trim(),
                    if (_category != null) 'category': _category,
                    'bucket': _bucket,
                    if (_bucket == 'FEES') 'ledgerLine': _ledger,
                    'amount': double.parse(_value!.toStringAsFixed(2)),
                    'recipientName': _recipient.text.trim(),
                    'recipientSignature': {'image': image},
                    'receiptInHand': _receiptInHand,
                    if (_receiptInHand) 'receiptReference': _receipt.text.trim(),
                  });
                },
          child: const Text('Pay out'),
        ),
      ],
    );
  }
}

/// Cash handed out to buy comes back as a receipt plus change.
class _AcquitDialog extends StatefulWidget {
  const _AcquitDialog(this.s);
  final PettySpend s;
  @override
  State<_AcquitDialog> createState() => _AcquitDialogState();
}

class _AcquitDialogState extends State<_AcquitDialog> {
  final _spent = TextEditingController();
  final _receipt = TextEditingController();

  @override
  void dispose() {
    _spent.dispose();
    _receipt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = double.tryParse(_spent.text.trim());
    final err = _spent.text.trim().isEmpty
        ? null
        : v == null
            ? 'Enter a number'
            : v < 0
                ? 'Cannot be negative'
                : v > widget.s.given + 0.001
                    ? 'More than the ${money(widget.s.given)} given'
                    : null;
    final ok = v != null && err == null && (v == 0 || _receipt.text.trim().isNotEmpty);
    return AlertDialog(
      title: Text('Receipt back: ${widget.s.number}'),
      content: SizedBox(
        width: 400,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${widget.s.recipient} was given ${money(widget.s.given)} for ${widget.s.description}.'),
          const SizedBox(height: 12),
          TextField(
            controller: _spent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: 'Amount on the receipt (USD)', errorText: err),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _receipt,
            maxLength: 120,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Receipt number', counterText: ''),
          ),
          if (v != null && err == null) Text('Change back into the box: ${money(widget.s.given - v)}'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'amountSpent': double.parse(v!.toStringAsFixed(2)),
                    if (_receipt.text.trim().isNotEmpty) 'receiptReference': _receipt.text.trim(),
                  }),
          child: const Text('Acquit'),
        ),
      ],
    );
  }
}

/// FRM-08: the weekly request with last week's acquittal (receipts + cash counted = ceiling).
class _TopUpDialog extends StatefulWidget {
  const _TopUpDialog(this.s);
  final PettySummary s;
  @override
  State<_TopUpDialog> createState() => _TopUpDialogState();
}

class _TopUpDialogState extends State<_TopUpDialog> {
  final _cash = TextEditingController();
  final _why = TextEditingController();

  @override
  void dispose() {
    _cash.dispose();
    _why.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final counted = double.tryParse(_cash.text.trim());
    final variance = counted == null ? null : s.ceiling - s.unclaimed - counted;
    final off = variance != null && variance.abs() >= 0.005;
    final ok = counted != null && counted >= 0 && s.openCount == 0 && s.unclaimed > 0 && (!off || _why.text.trim().isNotEmpty);
    return AlertDialog(
      title: const Text('Request a top-up'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (s.openCount > 0)
            Text('${s.openCount} cash handout(s) still need their receipts. Acquit them first.',
                style: TextStyle(color: Theme.of(context).colorScheme.error))
          else if (s.unclaimed <= 0)
            const Text('There are no receipts to claim back yet.')
          else
            Text('Receipts to claim: ${money(s.unclaimed)} (${s.unclaimedCount}). Count the cash in the box.'),
          const SizedBox(height: 12),
          TextField(
            controller: _cash,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Cash counted in the box (USD)',
              errorText: counted != null && counted < 0 ? 'Cannot be negative' : null,
            ),
          ),
          if (variance != null) ...[
            const SizedBox(height: 8),
            Text(
              off
                  ? 'Receipts + cash = ${money(s.unclaimed + counted!)}, not ${money(s.ceiling)}: '
                      '${variance > 0 ? '${money(variance)} short' : '${money(-variance)} over'}. Explain it.'
                  : 'Receipts + cash = ${money(s.ceiling)}. It balances.',
              style: off ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
            ),
          ],
          if (off)
            TextField(
              controller: _why,
              maxLength: 1000,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Explanation *', counterText: ''),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'type': 'TOP_UP',
                    'cashCounted': double.parse(counted!.toStringAsFixed(2)),
                    if (off) 'varianceExplanation': _why.text.trim(),
                  }),
          child: const Text('Send to OD1 and OD2'),
        ),
      ],
    );
  }
}
