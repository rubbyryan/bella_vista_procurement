import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/requisition_progress.dart';
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';
import '../issuing/issue_stock_dialog.dart';

/// Item requisition. Backend flow (ItemRequisitionService):
/// NEW > STORES_REVIEW > PENDING_HEAD_APPROVAL > PENDING_OM_APPROVAL > READY_FOR_ISSUE > RESOLVED.
/// Stock is issued (issue note, stock movement) only after Head AND Operations Manager approve.
/// A shortage (recommended minus available) is bought through a purchase requisition that only the
/// Stock Controller raises, signed by the OM, OD1 and OD2 (and the RA above USD 1,000).
class RequisitionDetailPage extends ConsumerStatefulWidget {
  const RequisitionDetailPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<RequisitionDetailPage> createState() => _RequisitionDetailPageState();
}

class _RequisitionDetailPageState extends ConsumerState<RequisitionDetailPage> {
  final _comment = TextEditingController();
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
    if (done) _comment.clear();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final one = ref.watch(requisitionByIdP(widget.id));
    final issues = ref.watch(issuesByRequisitionP(widget.id)).valueOrNull ?? <StockIssue>[]; // GET /stock-issues/requisition/{id}
    final prs = ref.watch(prsP).valueOrNull ?? <PurchaseRequest>[];
    final pos = ref.watch(posP).valueOrNull ?? <PurchaseOrder>[];
    final grvs = ref.watch(grvsP).valueOrNull ?? <Grv>[];
    final bal = ref.watch(balancesP).valueOrNull ?? <Balance>[];

    return PageBody(
      title: 'Requisition',
      actions: [
        OutlinedButton.icon(
          style: canvasOutlined(context),
          onPressed: () => context.go('/app/requisitions'),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Back'),
        ),
      ],
      children: [
        AsyncBody<Requisition>(
          value: one,
          onRetry: () => ref.invalidate(requisitionByIdP(widget.id)),
          builder: (r) {
            if (me.role == Role.requester && !me.owns(r.officer)) {
              return const Panel(child: Text('You can only view your own requisitions.'));
            }
            return _body(me, r, issues, latestPrFor(r.id, prs), onHandByItem(bal),
                progressFor(r, prs: prs, pos: pos, grvs: grvs));
          },
        ),
      ],
    );
  }

  Widget _body(Session me, Requisition r, List<StockIssue> issues, PurchaseRequest? pr, Map<int, double> onHand,
      RequisitionProgress progress) {
    final issuedByLine = <int, double>{};
    for (final i in issues) {
      for (final l in i.lines) {
        issuedByLine[l.requisitionLineId] = (issuedByLine[l.requisitionLineId] ?? 0) + l.qty;
      }
    }
    double remaining(ReqLine l) => remainingToIssue(l, issuedByLine[l.id] ?? 0);

    final reviewing = r.status == 'NEW' || r.status == 'STORES_REVIEW';
    final canIssue = (r.status == 'READY_FOR_ISSUE' || r.status == 'PARTIALLY_ISSUED') &&
        r.lines.any((l) => remaining(l) > 0);

    return Column(children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(r.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            StatePill(r.status),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 32, runSpacing: 8, children: [
            Fact('Department', r.department),
            Fact('Requested by', r.officer),
            Fact('Date', r.date == null ? '' : dmy(r.date!)),
            Fact('Stock controller', r.stockController),
          ]),
          const SizedBox(height: 12),
          Text(r.purpose),
        ]),
      ),
      const SizedBox(height: 16),
      // Everyone, including the Requester, sees the whole journey here.
      Panel(title: 'Progress', child: RequisitionProgressView(progress)),
      if (r.headBy != null || r.omBy != null) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Approvals',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (r.headBy != null)
              Text('Headmaster: ${r.headBy}${r.headDate == null ? '' : ' (${stamp(r.headDate!)})'}${r.headComments == null ? '' : ' - "${r.headComments}"'}'),
            if (r.omBy != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Operations Manager: ${r.omBy}${r.omDate == null ? '' : ' (${stamp(r.omDate!)})'}${r.omComments == null ? '' : ' - "${r.omComments}"'}'),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 16),
      Panel(
        title: 'Items',
        child: Column(children: [
          for (var i = 0; i < r.lines.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _lineRow(r.lines[i], issuedByLine[r.lines[i].id] ?? 0, onHand[r.lines[i].item.id]),
          ],
        ]),
      ),
      if (reviewing && me.role == Role.stores) ...[
        const SizedBox(height: 16),
        _ReviewPanel(r: r, onHand: onHand, me: me),
      ],
      if (r.status == 'PENDING_HEAD_APPROVAL' && me.role == Role.head) ...[
        const SizedBox(height: 16),
        _decision('Headmaster decision', 'Approve & send to OM',
                (c) => ref.read(repoProvider).headApprove(r.id, me.name, c),
                (c) => ref.read(repoProvider).headReject(r.id, me.name, c)),
      ],
      if (r.status == 'PENDING_OM_APPROVAL' && me.role == Role.om) ...[
        const SizedBox(height: 16),
        _decision('Operations Manager decision', 'Approve for issue',
                (c) => ref.read(repoProvider).omApprove(r.id, me.name, c),
                (c) => ref.read(repoProvider).omReject(r.id, me.name, c)),
      ],
      if (me.role == Role.stores) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Issue from stock',
          child: Row(children: [
            Expanded(child: Text(_issueNote(r, canIssue))),
            // The button only works once the Headmaster and the Operations Manager have approved.
            Builder(builder: (c) => FilledButton.icon(
                style: ctaStyle(c),
                onPressed: (_busy || !canIssue) ? null : () => _issue(me, r, issuedByLine),
                icon: const Icon(Icons.outbox_rounded),
                label: const Text('Issue stock'))),
          ]),
        ),
      ],
      if ((r.hasShortage && r.allVerified) || pr != null) ...[
        const SizedBox(height: 16),
        _purchasePanel(me, r, pr),
      ],
      if (issues.isNotEmpty) ...[
        const SizedBox(height: 16),
        Panel(
          title: 'Issue notes',
          child: Column(children: [
            for (final i in issues)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${i.number} | issued by ${i.issuedBy}, received by ${i.receivedBy}'),
                subtitle: Text('${i.date == null ? '' : stamp(i.date!)} | ${i.lines.map((l) => '${qty(l.qty)} ${l.item.name} (${l.location})').join(', ')}'),
              ),
          ]),
        ),
      ],
    ]);
  }

  Widget _lineRow(ReqLine l, double issued, double? have) {
    return Builder(builder: (c) {
      final t = Theme.of(c);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(l.item.label, style: t.textTheme.titleMedium?.copyWith(fontSize: 14))),
            Text('x${l.quantity} ${l.uom}'),
          ]),
          if (l.description.isNotEmpty) Text(l.description, style: t.textTheme.labelSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (l.verified) ...[
              Text('Available ${l.available}', style: t.textTheme.labelSmall),
              StatusChip('Recommended ${l.recommended}', StatusKind.inProgress),
              if ((l.shortage ?? 0) > 0) StatusChip('Shortage ${l.shortage}', StatusKind.danger),
            ] else
              Text(have == null ? '' : 'On hand ${qty(have)}', style: t.textTheme.labelSmall),
            if (issued > 0) StatusChip('Issued ${qty(issued)}', StatusKind.success),
            if (l.remarks.isNotEmpty) Text('Stores: ${l.remarks}', style: t.textTheme.labelSmall),
          ]),
        ]),
      );
    });
  }

  Widget _decision(String title, String approveLabel, Future<void> Function(String) approve, Future<void> Function(String) reject) {
    return Panel(
      title: title,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _comment,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Your comment (optional for approval)'),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.end, children: [
          Builder(builder: (c) => OutlinedButton(
              style: dangerOutlined(c),
              onPressed: _busy
                  ? null
                  : () async {
                final v = await showCommentDialog(context,
                    title: 'Reject requisition',
                    message: 'Tell the requester why. A comment is required.',
                    quickReasons: const ['Budget not available', 'Duplicate request', 'Need more information', 'Not a priority now']);
                if (v != null && mounted) await _run(() => reject(v), 'Rejected.');
              },
              child: const Text('Reject'))),
          Builder(builder: (c) => FilledButton(
              style: ctaStyle(c),
              onPressed: _busy ? null : () => _run(() => approve(_comment.text), 'Approved.'),
              child: Text(approveLabel))),
        ]),
      ]),
    );
  }

  /// Why the issue button is on or off.
  String _issueNote(Requisition r, bool canIssue) {
    if (canIssue) {
      return 'Approved by the Headmaster and the Operations Manager. Issue the items and record who received them (issue note).';
    }
    return switch (r.status) {
      'NEW' || 'STORES_REVIEW' => 'Review the stock and submit the requisition for approval first.',
      'PENDING_HEAD_APPROVAL' => 'Waiting for the Headmaster to approve. Stock can only be issued after approval.',
      'PENDING_OM_APPROVAL' => 'Waiting for the Operations Manager to approve. Stock can only be issued after approval.',
      'REJECTED' => 'This requisition was rejected, so nothing can be issued.',
      'RESOLVED' => 'Everything on this requisition has been issued.',
      'READY_FOR_ISSUE' || 'PARTIALLY_ISSUED' => 'Nothing is left to issue on this requisition.',
      _ => 'Stock cannot be issued for this requisition.',
    };
  }

  Future<void> _issue(Session me, Requisition r, Map<int, double> issuedByLine) async {
    final List<Balance> balances;
    try {
      balances = await ref.read(balancesP.future);
    } catch (e) {
      if (mounted) snack(context, 'Could not load stock balances: $e');
      return;
    }
    if (!mounted) return;
    final res = await showIssueStockDialog(context, requisition: r, issuedByLine: issuedByLine, balances: balances);
    if (res == null || !mounted) return;
    await _run(() => ref.read(repoProvider).issueStock(r.id, me.name, res.receivedBy, res.remarks, res.lines),
        'Stock issued. The issue note is listed below.');
  }

  Future<void> _raisePr(Session me, Requisition r) async {
    // group shortages by item (the backend allows one line per item)
    final short = <int, (Item, int)>{};
    for (final l in r.lines) {
      final s = l.shortage ?? 0;
      if (s > 0) short[l.item.id] = (l.item, (short[l.item.id]?.$2 ?? 0) + s);
    }
    final res = await showDialog<_PrResult>(
      context: context,
      builder: (_) => _PrDialog(short: short.values.toList(), purpose: r.purpose),
    );
    if (res == null || !mounted) return;
    await _run(
        () => ref.read(repoProvider).createPurchaseRequest(
            requisitionId: r.id, justification: res.justification, items: res.items),
        'Purchase requisition saved as a draft. Open it to check and submit it for signatures.');
  }

  /// Shortage panel. Only the Stock Controller raises a purchase requisition, and only once the
  /// Headmaster and Operations Manager have approved the item requisition. A rejected or
  /// cancelled one can be replaced by a new one.
  Widget _purchasePanel(Session me, Requisition r, PurchaseRequest? pr) {
    final approved = r.status == 'READY_FOR_ISSUE' || r.status == 'PARTIALLY_ISSUED';
    final canRaise = me.role == Role.stores && approved && r.hasShortage && (pr == null || pr.isClosed);
    final canOpenPr = me.role != Role.requester && me.role != Role.security;
    final String note;
    if (pr != null && !pr.isClosed) {
      note = '${pr.number} | ${money(pr.total)}';
    } else if (pr != null) {
      note = '${pr.number} was ${pr.status == 'REJECTED' ? 'rejected' : 'cancelled'}'
          '${(pr.rejectionReason ?? pr.cancellationReason) == null ? '' : ': "${pr.rejectionReason ?? pr.cancellationReason}"'}.'
          '${me.role == Role.stores ? ' Raise a new one if the items are still needed.' : ''}';
    } else if (!approved) {
      note = 'Some items are not in stock. Once the Headmaster and Operations Manager approve, the Stock Controller raises a purchase requisition for them.';
    } else {
      note = me.role == Role.stores
          ? 'Some items are not in stock. Raise a purchase requisition for the shortage.'
          : 'Some items are not in stock. Waiting for the Stock Controller to raise a purchase requisition.';
    }
    return Panel(
      title: 'Purchase requisition (items not in stock)',
      child: Row(children: [
        Expanded(child: Text(note)),
        if (pr != null) ...[const SizedBox(width: 8), StatePill(pr.status)],
        if (pr != null && canOpenPr)
          TextButton(onPressed: () => context.go('/app/purchase-requests/${pr.id}'), child: const Text('Open')),
        if (canRaise)
          Builder(builder: (c) => FilledButton(
              style: ctaStyle(c),
              onPressed: _busy ? null : () => _raisePr(me, r),
              child: Text(pr == null ? 'Raise purchase requisition' : 'Raise a new one'))),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Stores review: availability and recommended issue quantity per line
// ---------------------------------------------------------------------------
class _ReviewPanel extends ConsumerStatefulWidget {
  const _ReviewPanel({required this.r, required this.onHand, required this.me});
  final Requisition r;
  final Map<int, double> onHand;
  final Session me;
  @override
  ConsumerState<_ReviewPanel> createState() => _ReviewPanelState();
}

class _ReviewPanelState extends ConsumerState<_ReviewPanel> {
  late final Map<int, TextEditingController> _avail = {};
  late final Map<int, TextEditingController> _rec = {};
  late final Map<int, TextEditingController> _note = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final l in widget.r.lines) {
      final have = (widget.onHand[l.item.id] ?? 0).floor();
      final a = l.available ?? have;
      // Recommend the full request by default: whatever is not on the shelf becomes the shortage to buy.
      final rec = l.recommended ?? l.quantity;
      _avail[l.id] = TextEditingController(text: '$a');
      _rec[l.id] = TextEditingController(text: '$rec');
      _note[l.id] = TextEditingController(text: l.remarks);
    }
  }

  @override
  void dispose() {
    for (final c in [..._avail.values, ..._rec.values, ..._note.values]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validate() {
    for (final l in widget.r.lines) {
      final a = int.tryParse(_avail[l.id]!.text);
      final c = int.tryParse(_rec[l.id]!.text);
      if (a == null || c == null || a < 0 || c < 0) return 'Enter available and recommended quantities for every item.';
      if (c > l.quantity) return 'Recommended quantity cannot exceed the requested quantity (${l.item.name}).';
    }
    return null;
  }

  Future<void> _save({required bool submit}) async {
    final err = _validate();
    if (err != null) {
      snack(context, err);
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(repoProvider);
    final lines = [
      for (final l in widget.r.lines)
        {
          'requisitionLineId': l.id,
          'quantityAvailable': int.parse(_avail[l.id]!.text),
          'quantityRecommended': int.parse(_rec[l.id]!.text),
          'storesRemarks': _note[l.id]!.text.trim(),
        }
    ];
    await act(context, ref, () async {
      await repo.storesReview(widget.r.id, widget.me.name, lines);
      if (submit) await repo.submitRequisition(widget.r.id, widget.me.name);
    }, submit ? 'Sent to the Headmaster for approval.' : 'Stores review saved.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Stores review',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Enter what is on the shelf and how much you recommend supplying. The recommendation can be more than '
            'what is available, even when stock is zero: the difference is the shortage the Stock Controller buys '
            'through a purchase requisition.'),
        const SizedBox(height: 12),
        for (final l in widget.r.lines)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${l.item.label} | requested ${l.quantity} ${l.uom}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(spacing: 12, runSpacing: 8, children: [
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _avail[l.id],
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Available'),
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _rec[l.id],
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Recommended'),
                  ),
                ),
                SizedBox(
                  width: 260,
                  child: TextField(controller: _note[l.id], decoration: const InputDecoration(labelText: 'Stores remarks')),
                ),
              ]),
              const SizedBox(height: 6),
              Builder(builder: (_) {
                final a = int.tryParse(_avail[l.id]!.text) ?? 0;
                final c = int.tryParse(_rec[l.id]!.text) ?? 0;
                final short = c - a > 0 ? c - a : 0;
                final issueNow = c < a ? c : a;
                return Wrap(spacing: 8, runSpacing: 4, children: [
                  StatusChip('Issue from stock ${issueNow < 0 ? 0 : issueNow}', StatusKind.inProgress),
                  if (short > 0) StatusChip('Shortage to buy $short', StatusKind.danger),
                ]);
              }),
            ]),
          ),
        Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.end, children: [
          OutlinedButton(onPressed: _busy ? null : () => _save(submit: false), child: const Text('Save review')),
          FilledButton(
            style: ctaStyle(context),
            onPressed: _busy ? null : () => _save(submit: true),
            child: const Text('Save & send for approval'),
          ),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Purchase requisition dialog (shortage lines only)
// ---------------------------------------------------------------------------
class _PrResult {
  _PrResult(this.justification, this.items);
  final String justification;
  final List<Map<String, dynamic>> items;
}

class _PrDialog extends StatefulWidget {
  const _PrDialog({required this.short, required this.purpose});
  final List<(Item, int)> short;
  final String purpose;
  @override
  State<_PrDialog> createState() => _PrDialogState();
}

class _PrDialogState extends State<_PrDialog> {
  late final _just = TextEditingController(text: 'Items not in stock. ${widget.purpose}');
  late final Map<int, TextEditingController> _price = {for (final e in widget.short) e.$1.id: TextEditingController()};

  @override
  void dispose() {
    _just.dispose();
    for (final c in _price.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Every price must be above zero: a missing price would understate the total and could skip the RA.
    final ok = _price.values.every((c) => (double.tryParse(c.text) ?? 0) > 0);
    var total = 0.0;
    for (final e in widget.short) {
      total += e.$2 * (double.tryParse(_price[e.$1.id]!.text) ?? 0);
    }
    return AlertDialog(
      title: const Text('Raise purchase requisition'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in widget.short) ...[
              Text('${e.$1.label}: buy ${e.$2} ${e.$1.uom}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextField(
                controller: _price[e.$1.id],
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Estimated unit price (USD) *'),
              ),
              const SizedBox(height: 12),
            ],
            TextField(controller: _just, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Justification')),
            const SizedBox(height: 8),
            Text('Estimated total ${money(total)}${total > 1000 ? ' (above USD 1,000: the RA signs too)' : ''}'),
            const SizedBox(height: 4),
            const Text('Signed by the Operations Manager, then OD1 and OD2. It is saved as a draft; submit it from its page.'),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(
              context,
              _PrResult(_just.text.trim(), [
                for (final e in widget.short)
                  {'itemId': e.$1.id, 'quantity': e.$2, 'estimatedUnitPrice': double.parse(_price[e.$1.id]!.text)}
              ])),
          child: const Text('Save draft'),
        ),
      ],
    );
  }
}