import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/requisition_progress.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';

/// One purchase advance:
/// OM agrees > HOA raises the voucher > OM (+ OD1, OD2 above $300) sign > HOA pays from HP4 >
/// Stores checks the goods (GRV) > the requester signs and the stock is added (BVC-BOP-PROC-003 s.3.6;
/// a restock has no requester, so the stock goes in at Stores) > HOA acquits (receipts + change = advance)
/// within 2 working days.
class AdvanceDetailPage extends ConsumerStatefulWidget {
  const AdvanceDetailPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<AdvanceDetailPage> createState() => _AdvanceDetailPageState();
}

class _AdvanceDetailPageState extends ConsumerState<AdvanceDetailPage> {
  bool _busy = false;
  final _qty = <int, TextEditingController>{};
  final _rej = <int, TextEditingController>{};
  final _why = <int, TextEditingController>{};
  final _pad = GlobalKey<SignatureFieldState>();
  bool _signed = false;
  final _signRemarks = TextEditingController();
  final _loc = <int, int?>{};
  final _goodsRemarks = TextEditingController();
  final _receipts = TextEditingController();
  final _change = TextEditingController();
  final _refs = TextEditingController();

  @override
  void dispose() {
    for (final c in [..._qty.values, ..._rej.values, ..._why.values]) {
      c.dispose();
    }
    _signRemarks.dispose();
    _goodsRemarks.dispose();
    _receipts.dispose();
    _change.dispose();
    _refs.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, String ok) async {
    setState(() => _busy = true);
    await act(context, ref, f, ok);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _voucher(Advance a) async {
    final type = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Raise the advance voucher'),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text('${money(a.amount)} to ${a.holderName}, from ${a.funding}. Is it Capex or Opex?'),
          ),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'OPEX'), child: const Text('Opex (running costs)')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 'CAPEX'), child: const Text('Capex (assets over USD 100, projects)')),
        ],
      ),
    );
    if (type != null && mounted) {
      await _run(() => ref.read(repoProvider).advanceVoucher(a.id, type), 'Voucher raised. It goes to the Operations Manager.');
    }
  }

  Future<void> _cancel(Advance a) async {
    final reason = await showCommentDialog(context,
        title: 'Cancel advance', message: 'The purchase request can then be ordered or advanced again.', confirmLabel: 'Cancel advance', minChars: 3);
    if (reason != null && mounted) {
      await _run(() => ref.read(repoProvider).cancelAdvance(a.id, reason), 'Advance cancelled.');
    }
  }

  String? _goodsError(Advance a) {
    for (final l in a.lines) {
      final t = (_qty[l.prLineId]?.text ?? '').trim();
      final v = double.tryParse(t);
      if (v == null || v < 0) return '${l.itemName}: enter the quantity bought (0 if none).';
      if (v > l.quantity) return '${l.itemName}: at most ${qty(l.quantity)} was approved.';
      if (v > 0 && _loc[l.prLineId] == null) return '${l.itemName}: choose where it is stored.';
      final rt = (_rej[l.prLineId]?.text ?? '').trim();
      final r = rt.isEmpty ? 0.0 : double.tryParse(rt);
      if (r == null || r < 0) return '${l.itemName}: refused must be a number, 0 or more.';
      if (r > 0 && (_why[l.prLineId]?.text ?? '').trim().isEmpty) return '${l.itemName}: say why items were refused.';
    }
    return null;
  }

  Widget _goodsForm(Advance a) {
    final locations = (ref.watch(locationsP).valueOrNull ?? const <Location>[]).where((l) => l.active).toList();
    for (final l in a.lines) {
      _qty.putIfAbsent(l.prLineId, () => TextEditingController(text: qty(l.quantity)));
      _rej.putIfAbsent(l.prLineId, () => TextEditingController());
      _why.putIfAbsent(l.prLineId, () => TextEditingController());
      _loc.putIfAbsent(l.prLineId, () => locations.length == 1 ? locations.first.id : null);
    }
    final err = _goodsError(a);
    return Panel(
      title: 'Check the goods (GRV)',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${a.holderName} bought these with the advance. Inspect them, count what you accept, and refuse anything '
            'wrong, damaged or expired. '
            '${a.needsRequesterSignature ? 'The requester then signs, and the stock is added.' : 'This is a restock, so the accepted goods go straight into stock.'}'),
        const SizedBox(height: 12),
        for (final l in a.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 220, child: Text('${l.itemName} (approved ${qty(l.quantity)} ${l.uom})')),
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _qty[l.prLineId],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: 'Accepted (${l.uom})'),
                ),
              ),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _rej[l.prLineId],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Refused'),
                ),
              ),
              if ((double.tryParse(_rej[l.prLineId]!.text.trim()) ?? 0) > 0)
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: _why[l.prLineId],
                    maxLength: 500,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Why refused', counterText: ''),
                  ),
                ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<int>(
                  value: _loc[l.prLineId],
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Stored at'),
                  items: [for (final x in locations) DropdownMenuItem(value: x.id, child: Text(x.name))],
                  onChanged: (v) => setState(() => _loc[l.prLineId] = v),
                ),
              ),
            ]),
          ),
        TextField(controller: _goodsRemarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks', counterText: '')),
        if (err != null) ...[
          const SizedBox(height: 8),
          Text(err, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 12),
        Builder(
          builder: (c) => FilledButton(
            style: ctaStyle(c),
            onPressed: _busy || err != null
                ? null
                : () => _run(
                      () => ref.read(repoProvider).advanceGoods(a.id, {
                        'lines': [
                          for (final l in a.lines)
                            {
                              'purchaseRequestLineId': l.prLineId,
                              'stockLocationId': _loc[l.prLineId],
                              'quantity': double.parse(_qty[l.prLineId]!.text.trim()),
                              'quantityRejected': double.tryParse(_rej[l.prLineId]!.text.trim()) ?? 0,
                              if (_why[l.prLineId]!.text.trim().isNotEmpty) 'rejectionReason': _why[l.prLineId]!.text.trim(),
                            },
                        ],
                        if (_goodsRemarks.text.trim().isNotEmpty) 'remarks': _goodsRemarks.text.trim(),
                      }),
                      a.needsRequesterSignature
                          ? 'Goods checked. The requester now signs for them.'
                          : 'Goods added to stock. The HOA can now acquit the advance.',
                    ),
            child: Text(a.needsRequesterSignature ? 'Record goods' : 'Add to stock'),
          ),
        ),
      ]),
    );
  }

  Widget _signForm(Advance a) {
    return Panel(
      title: 'Sign for the goods',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('These were bought with cash for your requisition. Check what Stores accepted, then sign. '
            'The goods go into stock when you sign (BVC-BOP-PROC-003 s.3.6).'),
        const SizedBox(height: 8),
        for (final g in a.goods) Text('${g.itemName}: ${qty(g.quantity)} ${g.uom}'),
        const SizedBox(height: 12),
        TextField(controller: _signRemarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)', counterText: '')),
        const SizedBox(height: 8),
        SignatureField(key: _pad, onChanged: (x) => setState(() => _signed = x)),
        const SizedBox(height: 12),
        Builder(
          builder: (c) => FilledButton(
            style: ctaStyle(c),
            onPressed: _busy || !_signed
                ? null
                : () async {
                    final image = await _pad.currentState!.capture();
                    if (mounted) {
                      await _run(() => ref.read(repoProvider).signAdvanceGoods(a.id, image, _signRemarks.text),
                          'Signed. The goods are now in stock.');
                    }
                  },
            child: const Text('Sign for goods'),
          ),
        ),
      ]),
    );
  }

  Widget _acquitForm(Advance a) {
    final receipts = double.tryParse(_receipts.text.trim());
    final change = double.tryParse(_change.text.trim());
    final total = (receipts ?? 0) + (change ?? 0);
    final adds = receipts != null && change != null && receipts >= 0 && change >= 0 && (total - a.amount).abs() < 0.005;
    final refsOk = (receipts ?? 0) <= 0 || _refs.text.trim().isNotEmpty;
    return Panel(
      title: 'Acquit the advance (FRM-09)',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${a.holderName} returns the receipts and any change. Together they must equal the ${money(a.amount)} advanced.'),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 8, children: [
          SizedBox(
            width: 180,
            child: TextField(
              controller: _receipts,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Receipts total (USD)'),
            ),
          ),
          SizedBox(
            width: 180,
            child: TextField(
              controller: _change,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Change returned (USD)'),
            ),
          ),
          SizedBox(
            width: 260,
            child: TextField(
              controller: _refs,
              maxLength: 500,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Receipt numbers', counterText: ''),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        if (receipts != null && change != null && !adds)
          Text('Receipts + change = ${money(total)}, not ${money(a.amount)}.',
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (!refsOk) Text('Enter the receipt numbers.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (adds && (change ?? 0) > 0) Text('The ${money(change!)} change goes back into HP4 (${a.funding}).'),
        const SizedBox(height: 12),
        Builder(
          builder: (c) => FilledButton(
            style: ctaStyle(c),
            onPressed: _busy || !adds || !refsOk
                ? null
                : () => _run(
                      () => ref.read(repoProvider).acquitAdvance(a.id, {
                        'receiptsTotal': double.parse(receipts!.toStringAsFixed(2)),
                        'changeReturned': double.parse(change!.toStringAsFixed(2)),
                        'receiptReferences': _refs.text.trim(),
                      }),
                      'Advance acquitted.',
                    ),
            child: const Text('Acquit'),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Purchase advance',
      actions: [
        OutlinedButton.icon(
          style: canvasOutlined(context),
          onPressed: () => context.go('/app/advances'),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Back'),
        ),
      ],
      children: [
        AsyncBody<Advance>(
          value: ref.watch(advanceByIdP(widget.id)),
          onRetry: () => ref.invalidate(advanceByIdP(widget.id)),
          builder: (a) => _body(me, a),
        ),
      ],
    );
  }

  Widget _body(Session me, Advance a) {
    const gap = SizedBox(height: 16);
    final active = a.activeVoucher;
    final mine = a.holder.isNotEmpty && a.holder.toLowerCase() == me.username.toLowerCase();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(a.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            StatePill(a.status),
            if (a.overdue) const StatusChip('Overdue', StatusKind.danger),
            Text(money(a.amount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 32, runSpacing: 8, children: [
            Fact('Given to', a.holderName),
            Fact('Purchase request', a.prNumber),
            if (a.reqNumber.isNotEmpty) Fact('Requisition', a.reqNumber),
            Fact('Funded by', a.funding),
            Fact('Budget line', a.budgetLine),
            Fact('Agreed by', a.createdBy),
            if (a.issuedAt != null) Fact('Paid out', stamp(a.issuedAt!)),
            if (a.dueBy != null) Fact('Acquit by', dmy(a.dueBy!)),
          ]),
          if (a.description.isNotEmpty) ...[const SizedBox(height: 12), Text(a.description)],
          if (me.role != Role.requester)
            TextButton(onPressed: () => context.go('/app/purchase-requests/${a.prId}'), child: Text('Open ${a.prNumber}')),
        ]),
      ),
      gap,
      Panel(title: 'Progress', child: ChainStepper(a.steps)),
      if (a.overdue) ...[
        gap,
        Panel(
          child: Text(
            'Not acquitted within 2 working days. The HOA tells the Operations Manager, OD1 and OD2 the next working day. '
            '${a.holderName} gets no more money until it is acquitted (BVC-BOP-FIN-028 s.6).',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
      if (a.vouchers.isNotEmpty && canSeePayments(me.role)) ...[
        gap,
        Panel(
          title: 'Payment voucher',
          child: Column(children: [
            for (final v in a.vouchers)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => context.go('/app/payments/${v.id}'),
                title: Text(v.number),
                subtitle: Text(money(v.amount)),
                trailing: StatePill(v.status),
              ),
          ]),
        ),
      ],
      if (a.status == 'AWAITING_PAYMENT' && active == null && (me.role == Role.hoa || me.role == Role.om)) ...[
        gap,
        Panel(
          title: me.role == Role.hoa ? 'Head Office Admin' : 'Operations Manager',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(me.role == Role.hoa
                ? 'Raise the payment voucher. Once it is signed, pay ${a.holderName} from HP4.'
                : 'Waiting for the HOA to raise the voucher. You can still cancel the advance.'),
            const SizedBox(height: 12),
            if (me.role == Role.hoa)
              Builder(builder: (c) => FilledButton(style: ctaStyle(c), onPressed: _busy ? null : () => _voucher(a), child: const Text('Raise payment voucher')))
            else
              Builder(builder: (c) => OutlinedButton(style: dangerOutlined(c), onPressed: _busy ? null : () => _cancel(a), child: const Text('Cancel advance'))),
          ]),
        ),
      ],
      if (a.status == 'ISSUED' && a.goodsAt == null && me.role == Role.stores) ...[gap, _goodsForm(a)],
      if (a.status == 'ISSUED' && a.awaitingRequesterSignature && me.owns(a.requester)) ...[gap, _signForm(a)],
      if (a.status == 'ISSUED' && a.awaitingRequesterSignature && !me.owns(a.requester) && me.role != Role.requester) ...[
        gap,
        Panel(child: Text('Waiting for ${a.requester} to sign for the goods. Stock is added when they sign.')),
      ],
      if (a.status == 'ISSUED' && a.stockAddedAt != null && me.role == Role.hoa) ...[gap, _acquitForm(a)],
      if (a.status == 'ISSUED' && mine) ...[
        gap,
        Panel(
          title: 'What you need to do',
          child: Text('Buy only the items on ${a.prNumber}. Bring the goods to Stores, and the receipts and change to the '
              'Head Office Admin${a.dueBy == null ? '' : ' by ${dmy(a.dueBy!)}'}.'),
        ),
      ],
      if (a.goodsAt != null) ...[
        gap,
        Panel(
          title: 'Goods received (GRV)',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final g in a.goods)
              Text('${g.itemName}: ${qty(g.quantity)} ${g.uom} accepted${g.location.isEmpty ? '' : ' at ${g.location}'}'
                  '${g.rejected > 0 ? ', ${qty(g.rejected)} refused ("${g.rejectionReason}")' : ''}'),
            const SizedBox(height: 8),
            Text('Checked by ${a.goodsBy}, ${stamp(a.goodsAt!)}${a.goodsRemarks.isEmpty ? '' : '. "${a.goodsRemarks}"'}'),
            if (a.requesterSignatureId != null) ...[
              const SizedBox(height: 12),
              Text('Signed by the requester, ${a.requesterSignedBy}${a.requesterSignedAt == null ? '' : ', ${stamp(a.requesterSignedAt!)}'}'
                  '${a.requesterRemarks.isEmpty ? '' : '. "${a.requesterRemarks}"'}'),
              SignatureImage(a.requesterSignatureId!, a.requesterSignedBy),
            ],
            if (a.stockAddedAt != null) Text('In stock since ${stamp(a.stockAddedAt!)}.')
            else const Text('Not in stock yet: waiting for the requester to sign.'),
          ]),
        ),
      ],
      if (a.status == 'ACQUITTED') ...[
        gap,
        Panel(
          title: 'Acquittal',
          child: Wrap(spacing: 32, runSpacing: 8, children: [
            Fact('Receipts', money(a.receipts ?? 0)),
            Fact('Change returned', money(a.change ?? 0)),
            Fact('Receipt numbers', a.receiptRefs),
            Fact('Acquitted by', a.acquittedBy),
            if (a.acquittedAt != null) Fact('Acquitted', stamp(a.acquittedAt!)),
          ]),
        ),
      ],
      if (a.status == 'CANCELLED') ...[gap, Panel(child: Text('Cancelled: "${a.cancelReason}"'))],
    ]);
  }
}
