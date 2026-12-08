import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

class PrDetailPage extends ConsumerStatefulWidget {
  const PrDetailPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<PrDetailPage> createState() => _PrDetailPageState();
}

class _PrDetailPageState extends ConsumerState<PrDetailPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f, String ok) async {
    setState(() => _busy = true);
    await act(context, ref, f, ok);
    if (mounted) setState(() => _busy = false);
  }

  /// The approval step this user signs, if any (the backend matches the user's role to the step).
  String? _myStep(Session me) {
    if (kApprovalStepOrder.contains(me.roleCode)) return me.roleCode;
    return switch (me.role) {
      Role.om => 'OPERATIONS_MANAGER',
      Role.od1 => 'OD1',
      Role.od2 => 'OD2',
      Role.ra => 'RA',
      _ => null,
    };
  }

  bool _raisedByMe(Session me, PurchaseRequest p) {
    if (me.role != Role.stores) return false;
    if (p.raisedByUsername.isNotEmpty) return p.raisedByUsername.toLowerCase() == me.username.trim().toLowerCase();
    return me.owns(p.requestedBy);
  }

  List<StepInfo> _steps(PurchaseRequest p) => [
        StepInfo(
            'Raised',
            switch (p.status) {
              'DRAFT' => BVStepState.current,
              'CANCELLED' => BVStepState.rejected,
              _ => BVStepState.done,
            }),
        for (final step in p.chain) StepInfo(approvalStepLabel(step), p.stepState(step)),
        StepInfo('Order', p.status == 'CONVERTED_TO_PO' ? BVStepState.done : (p.status == 'APPROVED' ? BVStepState.current : BVStepState.todo)),
      ];

  Future<void> _createPo(Session me, PurchaseRequest p, Map<int, double> ordered) async {
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _PoDialog(pr: p, ordered: ordered, me: me.name),
    );
    if (res == null || !mounted) return;
    await _run(() => ref.read(repoProvider).createPurchaseOrder(res), 'Purchase order created (draft). Issue it to send it to the supplier.');
  }

  Future<void> _sign(PurchaseRequest p, String step) async {
    final res = await showSignDialog(
      context,
      title: 'Approve ${p.number}',
      message: 'You are signing as ${approvalStepTitle(step)} for ${money(p.total)}. Your signature is stored with this approval.',
    );
    if (res == null || !mounted) return;
    await _run(() => ref.read(repoProvider).approvePurchaseRequest(p.id, res.signature, res.comment), 'Signed and approved.');
  }

  Future<void> _reject(PurchaseRequest p) async {
    final v = await showCommentDialog(context,
        title: 'Reject ${p.number}',
        message: 'A reason is required. A rejected purchase requisition is closed; the Stock Controller can raise a new one.',
        quickReasons: const ['Price too high', 'Get more quotations', 'Budget not available', 'Not a priority now']);
    if (v != null && mounted) await _run(() => ref.read(repoProvider).rejectPurchaseRequest(p.id, v), 'Rejected.');
  }

  Future<void> _cancel(PurchaseRequest p) async {
    final v = await showCommentDialog(context,
        title: 'Cancel ${p.number}',
        message: 'Give a reason. You can raise a new purchase requisition afterwards.',
        confirmLabel: 'Cancel purchase requisition');
    if (v != null && mounted) await _run(() => ref.read(repoProvider).cancelPurchaseRequest(p.id, v), 'Purchase requisition cancelled.');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final orders = ref.watch(posP).valueOrNull ?? <PurchaseOrder>[];

    return PageBody(
      title: 'Purchase requisition',
      actions: [
        OutlinedButton.icon(
          style: canvasOutlined(context),
          onPressed: () => context.go('/app/purchases'),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Back'),
        ),
      ],
      children: [
        AsyncBody<PurchaseRequest>(
          value: ref.watch(prByIdP(widget.id)),
          onRetry: () => ref.invalidate(prByIdP(widget.id)),
          builder: (p) {
            final myOrders = orders.where((o) => o.prId == p.id && o.status != 'CANCELLED').toList();
            // quantity already ordered per PR line
            final ordered = <int, double>{};
            for (final o in myOrders) {
              for (final l in o.lines) {
                ordered[l.prLineId] = (ordered[l.prLineId] ?? 0) + l.quantity;
              }
            }
            final canPo = me.role == Role.stores &&
                (p.status == 'APPROVED' || p.status == 'CONVERTED_TO_PO') &&
                p.lines.any((l) => l.quantity - (ordered[l.id] ?? 0) > 0);
            return _body(me, p, myOrders, ordered, canPo);
          },
        ),
      ],
    );
  }

  Widget _body(Session me, PurchaseRequest p, List<PurchaseOrder> myOrders, Map<int, double> ordered, bool canPo) {
    final myStep = _myStep(me);
    final mine = _raisedByMe(me, p);
    final iSigned = p.approval.signedBy(me.username);
    final canSign = p.isPending && myStep != null && p.approval.awaiting.contains(myStep) && !iSigned && !mine;
    final e = Theme.of(context).colorScheme.error;

    return Column(children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(p.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            StatePill(p.status),
            Text('Total ${money(p.total)}${p.needsRa ? ' (above USD 1,000: RA signs too)' : ''}'),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 32, runSpacing: 8, children: [
            Fact('Requisition', p.requisitionNumber),
            Fact('Raised by (Stock Controller)', p.requestedBy),
            Fact('Department', p.department),
            Fact('Date', p.date == null ? '' : dmy(p.date!)),
            if (p.submittedAt != null) Fact('Submitted', stamp(p.submittedAt!)),
            if (p.approvedAt != null) Fact('Approved', stamp(p.approvedAt!)),
          ]),
          if (p.justification.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(p.justification),
          ],
          if (p.status == 'REJECTED' && p.rejectionReason != null) ...[
            const SizedBox(height: 12),
            Text('Rejected: "${p.rejectionReason}"', style: TextStyle(color: e)),
          ],
          if (p.status == 'CANCELLED') ...[
            const SizedBox(height: 12),
            Text('Cancelled${p.cancellationReason == null ? '' : ': "${p.cancellationReason}"'}', style: TextStyle(color: e)),
          ],
          if (p.requisitionId != 0)
            TextButton(onPressed: () => context.go('/app/requisitions/${p.requisitionId}'), child: Text('Open ${p.requisitionNumber}')),
        ]),
      ),
      const SizedBox(height: 16),
      Panel(
        title: 'Signed approvals',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ChainStepper(_steps(p)),
          const SizedBox(height: 8),
          if (p.isPending && p.approval.awaiting.isNotEmpty)
            Text('Waiting for: ${p.approval.awaiting.map(approvalStepTitle).join(' and ')}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
          if (p.status == 'DRAFT') const Text('Draft: the Stock Controller has not submitted it for approval yet.'),
          for (final h in p.approval.history)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (h.signatureId != null) ...[StoredSignature(h.signatureId!), const SizedBox(width: 12)],
                Expanded(
                  child: Text(
                    '${approvalStepTitle(h.step)}: ${h.approverName} ${h.approved ? 'approved' : 'rejected'}'
                    '${h.decidedAt == null ? '' : ' (${stamp(h.decidedAt!)})'}'
                    '${h.comment == null ? '' : ' - "${h.comment}"'}',
                    style: h.approved ? null : TextStyle(color: e),
                  ),
                ),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      Panel(
        title: 'Items to buy',
        child: Column(children: [
          for (final l in p.lines)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(l.item.label),
              subtitle: Text('${qty(l.quantity)} ${l.uom} at ${money(l.unitPrice)}${(ordered[l.id] ?? 0) > 0 ? ' | ordered ${qty(ordered[l.id]!)}' : ''}'),
              trailing: Text(money(l.total)),
            ),
        ]),
      ),
      // Stock Controller who raised it: submit / cancel
      if (mine && (p.status == 'DRAFT' || p.isPending)) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Stock Controller',
          child: Row(children: [
            Expanded(
              child: Text(p.status == 'DRAFT'
                  ? 'Check the items and prices, then submit it. The Operations Manager signs first, then OD1 and OD2${p.needsRa ? ', then the RA' : ''}.'
                  : 'Waiting for signatures. You can still cancel it.'),
            ),
            const SizedBox(width: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              Builder(builder: (c) => OutlinedButton(
                  style: dangerOutlined(c), onPressed: _busy ? null : () => _cancel(p), child: const Text('Cancel'))),
              if (p.status == 'DRAFT')
                Builder(builder: (c) => FilledButton(
                    style: ctaStyle(c),
                    onPressed: _busy
                        ? null
                        : () => _run(() => ref.read(repoProvider).submitPurchaseRequest(p.id),
                            'Submitted. The Operations Manager signs next.'),
                    child: const Text('Submit for approval'))),
            ]),
          ]),
        ),
      ],
      // Signer whose step is open: sign & approve, or reject
      if (canSign) ...[
        const SizedBox(height: 16),
        Panel(
          title: '${approvalStepTitle(myStep!)} decision',
          child: Row(children: [
            const Expanded(child: Text('Approving needs your signature. Rejecting needs a reason.')),
            const SizedBox(width: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              Builder(builder: (c) => OutlinedButton(
                  style: dangerOutlined(c), onPressed: _busy ? null : () => _reject(p), child: const Text('Reject'))),
              Builder(builder: (c) => FilledButton.icon(
                  style: ctaStyle(c),
                  onPressed: _busy ? null : () => _sign(p, myStep!),
                  icon: const Icon(Icons.draw_rounded),
                  label: const Text('Sign & approve'))),
            ]),
          ]),
        ),
      ] else if (p.isPending && myStep != null && p.approval.required.contains(myStep) && !iSigned && !mine) ...[
        const SizedBox(height: 16),
        Panel(
          child: Text('Your signature (${approvalStepTitle(myStep)}) comes after '
              '${p.approval.awaiting.map(approvalStepTitle).join(' and ')}.'),
        ),
      ],
      if (canPo) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Purchase order',
          child: Row(children: [
            const Expanded(child: Text('Approved. Create the purchase order for the supplier.')),
            Builder(builder: (c) => FilledButton(
                style: ctaStyle(c), onPressed: _busy ? null : () => _createPo(me, p, ordered), child: const Text('Create purchase order'))),
          ]),
        ),
      ],
      if (myOrders.isNotEmpty) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Purchase orders',
          child: Column(children: [
            for (final o in myOrders)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => context.go('/app/purchase-orders/${o.id}'),
                title: Text('${o.number} | ${o.supplier}'),
                subtitle: Text(money(o.total)),
                trailing: StatePill(o.status),
              ),
          ]),
        ),
      ],
    ]);
  }
}

// ---------------------------------------------------------------------------
class _PoDialog extends StatefulWidget {
  const _PoDialog({required this.pr, required this.ordered, required this.me});
  final PurchaseRequest pr;
  final Map<int, double> ordered;
  final String me;
  @override
  State<_PoDialog> createState() => _PoDialogState();
}

class _PoDialogState extends State<_PoDialog> {
  final _supplier = TextEditingController();
  final _contact = TextEditingController();
  final _address = TextEditingController();
  final _location = TextEditingController(text: 'Bella Vista College, Mazowe');
  final _terms = TextEditingController();
  final _remarks = TextEditingController();
  final _tax = TextEditingController(text: '0');
  DateTime? _expected;
  late final Map<int, TextEditingController> _qty = {
    for (final l in widget.pr.lines) l.id: TextEditingController(text: qty(l.quantity - (widget.ordered[l.id] ?? 0))),
  };
  late final Map<int, TextEditingController> _price = {
    for (final l in widget.pr.lines) l.id: TextEditingController(text: l.unitPrice.toStringAsFixed(2)),
  };

  @override
  void dispose() {
    for (final c in [_supplier, _contact, _address, _location, _terms, _remarks, _tax, ..._qty.values, ..._price.values]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _supplier.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Create purchase order'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: _supplier, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Supplier name *')),
            const SizedBox(height: 8),
            TextField(controller: _contact, decoration: const InputDecoration(labelText: 'Supplier contact')),
            const SizedBox(height: 8),
            TextField(controller: _address, decoration: const InputDecoration(labelText: 'Supplier address')),
            const SizedBox(height: 8),
            InkWell(
              onTap: () async {
                final d = await showDatePicker(
                    context: context, initialDate: DateTime.now().add(const Duration(days: 7)), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
                if (d != null) setState(() => _expected = d);
              },
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Expected delivery', suffixIcon: Icon(Icons.calendar_today_rounded)),
                child: Text(_expected == null ? 'Not set' : dmy(_expected!)),
              ),
            ),
            const SizedBox(height: 8),
            TextField(controller: _location, decoration: const InputDecoration(labelText: 'Delivery location')),
            const SizedBox(height: 8),
            TextField(controller: _terms, decoration: const InputDecoration(labelText: 'Payment terms')),
            const SizedBox(height: 8),
            TextField(controller: _tax, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Tax amount (USD)')),
            const Divider(height: 24),
            for (final l in widget.pr.lines) ...[
              Text(l.item.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: TextField(controller: _qty[l.id], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Quantity (${l.uom})'))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: _price[l.id], keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Unit price'))),
              ]),
              const SizedBox(height: 10),
            ],
            TextField(controller: _remarks, decoration: const InputDecoration(labelText: 'Remarks')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () {
            final items = <Map<String, dynamic>>[];
            for (final l in widget.pr.lines) {
              final q = double.tryParse(_qty[l.id]!.text) ?? 0;
              if (q > 0) {
                items.add({
                  'purchaseRequestLineId': l.id,
                  'quantity': q,
                  'unitPrice': double.tryParse(_price[l.id]!.text) ?? l.unitPrice,
                });
              }
            }
            Navigator.pop(context, {
              'purchaseRequestId': widget.pr.id,
              'supplierName': _supplier.text.trim(),
              'supplierContact': _contact.text.trim(),
              'supplierAddress': _address.text.trim(),
              if (_expected != null) 'expectedDeliveryDate': '${_expected!.year.toString().padLeft(4, '0')}-${_expected!.month.toString().padLeft(2, '0')}-${_expected!.day.toString().padLeft(2, '0')}',
              'deliveryLocation': _location.text.trim(),
              'paymentTerms': _terms.text.trim(),
              'remarks': _remarks.text.trim(),
              'preparedBy': widget.me,
              'taxAmount': double.tryParse(_tax.text) ?? 0,
              'items': items,
            });
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}