import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/requisition_progress.dart';
import '../../core/signature_png.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';
import '../cash/advance_dialog.dart';
import '../cash/advances_page.dart';
import 'pr_form_dialog.dart';
import 'quotations_panel.dart';

const _padHeight = 140.0;

class PrDetailPage extends ConsumerStatefulWidget {
  const PrDetailPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<PrDetailPage> createState() => _PrDetailPageState();
}

class _PrDetailPageState extends ConsumerState<PrDetailPage> {
  final _comment = TextEditingController();
  final _padKey = GlobalKey();
  List<List<Offset>> _strokes = const [];
  bool _busy = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, String ok) async {
    setState(() => _busy = true);
    final done = await act(context, ref, f, ok);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) {
      _comment.clear();
      _strokes = const [];
    }
  }

  Future<void> _sign(PurchaseRequest p) async {
    final box = _padKey.currentContext?.findRenderObject() as RenderBox?;
    if (_strokes.isEmpty || box == null) return;
    final pad = Size(box.size.width, _padHeight);
    await _run(() async {
      final image = await signatureDataUrl(_strokes, pad);
      await ref.read(repoProvider).approvePurchaseRequest(p.id, image, _comment.text);
    }, 'Signed and approved.');
  }

  Future<void> _reject(PurchaseRequest p) async {
    final v = await showCommentDialog(context,
        title: 'Reject purchase request',
        message: 'A comment is required. Rejection is final: the Stock Controller has to raise a new request.',
        quickReasons: const ['Budget not available', 'Price too high', 'Duplicate request', 'Not a priority now']);
    if (v != null && mounted) await _run(() => ref.read(repoProvider).rejectPurchaseRequest(p.id, v), 'Rejected.');
  }

  Future<void> _edit(Session me, PurchaseRequest p) async {
    final List<Item> items;
    final List<Recommendation> recs;
    try {
      items = await ref.read(itemsP.future);
      recs = await ref.read(recommendationsP.future);
    } catch (e) {
      if (mounted) snack(context, 'Could not load the items: $e');
      return;
    }
    if (!mounted) return;
    final res = await showPrFormDialog(context,
        existing: p, catalogue: items.where((i) => i.active).toList(), recommendations: recs);
    if (res == null || !mounted) return;
    final repo = ref.read(repoProvider);
    await _run(() async {
      await repo.updatePurchaseRequest(p.id, res.body);
      if (res.submit) await _submitSaved(p.id, p.number);
    }, res.submit ? 'Submitted for approval.' : 'Draft saved.');
  }

  /// The changes are already stored at this point, so reload even if submitting fails.
  Future<void> _submitSaved(int id, String number) async {
    try {
      await ref.read(repoProvider).submitPurchaseRequest(id);
    } on ApiException catch (e) {
      refreshAll(ref);
      throw ApiException('$number was saved as a draft but not submitted: ${e.message}', e.status);
    }
  }

  Future<void> _delete(PurchaseRequest p) async {
    final yes = await confirmDialog(context,
        title: 'Delete ${p.number}?', message: 'The draft is removed for good.', confirmLabel: 'Delete draft');
    if (!yes || !mounted) return;
    final router = GoRouter.of(context);
    setState(() => _busy = true);
    final ok = await act(context, ref, () => ref.read(repoProvider).deletePurchaseRequest(p.id), 'Draft deleted.');
    if (mounted) setState(() => _busy = false);
    if (ok) router.go('/app/purchases');
  }

  Future<void> _cancel(PurchaseRequest p) async {
    final yes = await confirmDialog(context,
        title: 'Cancel ${p.number}?',
        message: 'Nobody can sign it after this. You can raise a new request for the same requisition.',
        confirmLabel: 'Cancel request');
    if (yes && mounted) await _run(() => ref.read(repoProvider).cancelPurchaseRequest(p.id), 'Purchase request cancelled.');
  }

  Future<void> _createPo(Session me, PurchaseRequest p, Map<int, double> ordered, Quotation? quote) async {
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _PoDialog(pr: p, ordered: ordered, me: me.name, quote: quote),
    );
    if (res == null || !mounted) return;
    await _run(() => ref.read(repoProvider).createPurchaseOrder(res), 'Purchase order created (draft). Issue it to send it to the supplier.');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final orders = ref.watch(posP).valueOrNull ?? <PurchaseOrder>[];

    return PageBody(
      title: 'Purchase request',
      actions: [
        OutlinedButton.icon(
          style: canvasOutlined(context),
          onPressed: () => context.go('/app/purchases'),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Back'),
        ),
      ],
      children: [
        AsyncBody<List<PurchaseRequest>>(
          value: ref.watch(prsP),
          onRetry: () => ref.invalidate(prsP),
          builder: (all) {
            final p = all.where((x) => x.id == widget.id).firstOrNull;
            if (p == null) return const Panel(child: Text('Purchase request not found.'));
            final myOrders = orders.where((o) => o.prId == p.id && o.status != 'CANCELLED').toList();
            // quantity already ordered per PR line
            final ordered = <int, double>{};
            for (final o in myOrders) {
              for (final l in o.lines) {
                ordered[l.prLineId] = (ordered[l.prLineId] ?? 0) + l.quantity;
              }
            }
            // The Stock Controller raises the request; the Operations Manager raises the order.
            final canPo = me.role == Role.om &&
                (p.status == 'APPROVED' || p.status == 'CONVERTED_TO_PO') &&
                p.lines.any((l) => l.quantity - (ordered[l.id] ?? 0) > 0);
            return _body(me, p, myOrders, ordered, canPo);
          },
        ),
      ],
    );
  }

  Future<void> _advance(PurchaseRequest p) async {
    final body = await showAdvanceDialog(context, p);
    if (body == null || !mounted) return;
    setState(() => _busy = true);
    await act(context, ref, () => ref.read(repoProvider).createAdvance(body), 'Advance agreed. The HOA raises the voucher next.');
    if (mounted) setState(() => _busy = false);
  }

  Widget _body(Session me, PurchaseRequest p, List<PurchaseOrder> myOrders, Map<int, double> ordered, bool canPo) {
    final advances = (ref.watch(advancesP).valueOrNull ?? const <Advance>[]).where((a) => a.prId == p.id).toList();
    // The server says whose signature is next; the person who raised it cannot sign.
    final step = approvalStepOf(me.role);
    final canSign = step != null && p.approval.awaiting.contains(step) && p.raisedBy != me.username;
    final mine = me.role == Role.stores && (p.raisedBy.isEmpty || me.owns(p.raisedBy));
    final isDraft = p.status == 'DRAFT';
    final repo = ref.read(repoProvider);

    return Column(children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(p.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            StatePill(p.status),
            PriorityChip(p.priority),
            if (p.outsideBudget) const StatusChip('Outside budget', StatusKind.danger),
            Text('Total ${money(p.total)}${p.needsRa ? ' (RA must also sign)' : ''}'),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 32, runSpacing: 8, children: [
            Fact('Requisition', p.requisitionNumber),
            Fact('Requested by', p.requestedBy),
            Fact('Department', p.department),
            Fact('Date', p.date == null ? '' : dmy(p.date!)),
            if (p.requiredBy != null) Fact('Required by', dmy(p.requiredBy!)),
            if (p.budgetLine.isNotEmpty) Fact('Budget line', p.budgetLine),
            if (p.budgetBalance != null) Fact('Left on budget line', money(p.budgetBalance!)),
            if (p.bucket.isNotEmpty) Fact('Funded by', fundingLabel(p.bucket, p.ledgerLine)),
          ]),
          const SizedBox(height: 12),
          Text(p.justification),
          if (p.requisitionId != 0)
            TextButton(onPressed: () => context.go('/app/requisitions/${p.requisitionId}'), child: Text('Open ${p.requisitionNumber}')),
        ]),
      ),
      const SizedBox(height: 16),
      Panel(
        title: 'Approvals',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ChainStepper(p.steps),
          const SizedBox(height: 8),
          if (p.approval.history.isNotEmpty)
            for (final e in p.approval.history) SignedEntry(e)
          else
            ..._unsignedHistory(p),
          if (p.status == 'REJECTED')
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Rejection is final. The Stock Controller can raise a new purchase request.'),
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
      if (mine && (isDraft || p.isPending)) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Stock Controller',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(isDraft
                ? 'This is a draft. Submit it for approval.'
                : 'Waiting for signatures. You can still cancel it.'),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              if (isDraft) ...[
                Builder(builder: (c) => FilledButton(
                    style: ctaStyle(c),
                    onPressed: _busy
                        ? null
                        : () => _run(() => repo.submitPurchaseRequest(p.id), 'Submitted for approval.'),
                    child: const Text('Submit for approval'))),
                OutlinedButton(onPressed: _busy ? null : () => _edit(me, p), child: const Text('Edit')),
                Builder(builder: (c) => OutlinedButton(
                    style: dangerOutlined(c), onPressed: _busy ? null : () => _delete(p), child: const Text('Delete draft'))),
              ] else
                Builder(builder: (c) => OutlinedButton(
                    style: dangerOutlined(c), onPressed: _busy ? null : () => _cancel(p), child: const Text('Cancel request'))),
            ]),
          ]),
        ),
      ],
      if (canSign) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Your decision',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _comment,
              minLines: 2,
              maxLines: 4,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'Your comment (optional for approval)'),
            ),
            const SizedBox(height: 8),
            const Text('Sign below to approve'),
            const SizedBox(height: 8),
            ConstrainedBox(
              key: _padKey,
              constraints: const BoxConstraints(maxWidth: 420),
              child: SignaturePad(height: _padHeight, onChanged: (s) => setState(() => _strokes = s)),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              Builder(builder: (c) => OutlinedButton(
                  style: dangerOutlined(c), onPressed: _busy ? null : () => _reject(p), child: const Text('Reject'))),
              Builder(builder: (c) => FilledButton(
                  style: ctaStyle(c),
                  onPressed: (_busy || _strokes.isEmpty) ? null : () => _sign(p),
                  child: const Text('Sign & approve'))),
            ]),
          ]),
        ),
      ],
      // Shown on drafts too: Stores attaches the quotations while preparing the request, so every
      // signer sees them (correction of 17 December).
      ...[
        const SizedBox(height: 16),
        QuotationsPanel(p, onUse: canPo && !_busy ? (q) => _createPo(me, p, ordered, q) : null),
      ],
      if (p.status == 'APPROVED' && myOrders.isEmpty && me.role == Role.om) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Or buy with cash',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('For a cash-only purchase, give someone a purchase advance instead of raising a purchase order. '
                'The HOA pays it from HP4, the goods go through Stores, and the receipts and change come back '
                'within 2 working days.'),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _advance(p),
              icon: const Icon(Icons.payments_outlined),
              label: const Text('Buy with cash (advance)'),
            ),
          ]),
        ),
      ],
      if (advances.isNotEmpty) ...[
        const SizedBox(height: 16),
        Panel(title: 'Purchase advance', child: Column(children: [for (final a in advances) AdvanceRow(a)])),
      ],
      if (p.isApproved && p.status != 'CONVERTED_TO_ADVANCE' && myOrders.isEmpty && me.role != Role.om) ...[
        const SizedBox(height: 16),
        const Panel(title: 'Purchase order', child: Text('Approved. Waiting for the Operations Manager to raise the purchase order.')),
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

/// Approvals recorded before signatures existed have names only.
List<Widget> _unsignedHistory(PurchaseRequest p) {
  String line(String who, String by, DateTime? at, String? comment) =>
      '$who: $by${at == null ? '' : ' (${stamp(at)})'}${comment == null ? '' : ' - "$comment"'}';
  return [
    if (p.omBy != null) Text(line('Operations Manager', p.omBy!, p.omDate, p.omComments)),
    if (p.od1By != null) Text(line('OD1', p.od1By!, p.od1Date, p.od1Comments)),
    if (p.od2By != null) Text(line('OD2', p.od2By!, p.od2Date, p.od2Comments)),
    if (p.raBy != null) Text(line('RA', p.raBy!, p.raDate, p.raComments)),
    if (p.od1RejBy != null) Text(line('Rejected by OD1', p.od1RejBy!, null, p.od1RejComments)),
    if (p.od2RejBy != null) Text(line('Rejected by OD2', p.od2RejBy!, null, p.od2RejComments)),
    if (p.raRejBy != null) Text(line('Rejected by RA', p.raRejBy!, null, p.raRejComments)),
  ];
}

// ---------------------------------------------------------------------------
class _PoDialog extends StatefulWidget {
  const _PoDialog({required this.pr, required this.ordered, required this.me, required this.quote});
  /// Null below USD 500, where the supplier is typed in.
  final Quotation? quote;
  final PurchaseRequest pr;
  final Map<int, double> ordered;
  final String me;
  @override
  State<_PoDialog> createState() => _PoDialogState();
}

class _PoDialogState extends State<_PoDialog> {
  late final _supplier = TextEditingController(text: widget.quote?.supplier ?? '');
  late final _contact = TextEditingController(text: widget.quote?.contact ?? '');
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
            TextField(
              controller: _supplier,
              readOnly: widget.quote != null,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: widget.quote != null ? 'Supplier (from the quotation)' : 'Supplier'),
            ),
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