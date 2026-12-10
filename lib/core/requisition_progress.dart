import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'state.dart';
import 'widgets.dart';

// ---------------------------------------------------------------------------
// End-to-end progress of an item requisition, for everyone including the
// Requester (who cannot open the purchase pages):
//
//   Raised > Stores check > Head > OM
//     > (only when something must be bought)
//       Purchase request > OM > OD1 > OD2 > (RA above USD 1,000) > Purchase order > Delivered
//   > Issued
// ---------------------------------------------------------------------------

extension PurchaseRequestSteps on PurchaseRequest {
  /// Position of one signature in the approval chain.
  BVStepState stepState(String step) {
    if (isApproved) return BVStepState.done;
    final d = approval.decisionFor(step);
    if (d != null) return d.approved ? BVStepState.done : BVStepState.rejected;
    return approval.awaiting.contains(step) ? BVStepState.current : BVStepState.todo;
  }

  List<StepInfo> get steps => [for (final s in chain) StepInfo(approvalStepLabel(s), stepState(s))];
}

class ProgressStage {
  const ProgressStage(this.label, this.state, [this.detail = '']);
  final String label;
  final BVStepState state;

  /// Plain-language sentence used when this stage is the current or rejected one.
  final String detail;
}

class RequisitionProgress {
  RequisitionProgress(this.stages, {this.completeText = 'Complete: everything has been issued.'});
  final List<ProgressStage> stages;
  final String completeText;

  int get total => stages.length;
  int get done => stages.where((s) => s.state == BVStepState.done).length;
  double get fraction => total == 0 ? 0 : done / total;
  bool get rejected => stages.any((s) => s.state == BVStepState.rejected);
  bool get complete => total > 0 && done == total;

  /// One sentence: what is happening now (or why it stopped).
  String get headline {
    final rej = stages.where((s) => s.state == BVStepState.rejected).firstOrNull;
    if (rej != null) return rej.detail;
    final current = stages.where((s) => s.state == BVStepState.current).toList();
    if (current.isEmpty) return complete ? completeText : 'Not started yet.';
    // OD1 and OD2 sign at the same time: say so in one sentence.
    final ods = current.where((s) => s.label == 'OD1' || s.label == 'OD2').toList();
    if (ods.length == 2 && current.first.label.startsWith('OD')) {
      return 'Waiting for OD1 and OD2 to sign the purchase request.';
    }
    return current.first.detail;
  }

  List<StepInfo> get steps => [for (final s in stages) StepInfo(s.label, s.state)];
}

/// Latest purchase request, purchase order and delivery for [r], then its progress.
RequisitionProgress progressFor(
  Requisition r, {
  List<PurchaseRequest> prs = const [],
  List<PurchaseOrder> pos = const [],
  List<Grv> grvs = const [],
}) {
  final pr = latestPrFor(r.id, prs);
  final po = pr == null
      ? null
      : (pos.where((o) => o.prId == pr.id && o.status != 'CANCELLED').toList()..sort((a, b) => b.id.compareTo(a.id)))
          .firstOrNull;
  final grv = po == null
      ? null
      : (grvs.where((g) => g.poId == po.id && g.status != 'CANCELLED').toList()..sort((a, b) => b.id.compareTo(a.id)))
          .firstOrNull;
  return requisitionProgress(r, pr: pr, po: po, grv: grv);
}

/// The most recent purchase request raised for a requisition (a new one may follow a rejection).
PurchaseRequest? latestPrFor(int requisitionId, List<PurchaseRequest> prs) =>
    (prs.where((p) => p.requisitionId == requisitionId).toList()..sort((a, b) => b.id.compareTo(a.id))).firstOrNull;

RequisitionProgress requisitionProgress(Requisition r, {PurchaseRequest? pr, PurchaseOrder? po, Grv? grv}) {
  final s = r.status;
  final stages = <ProgressStage>[
    ProgressStage('Raised', BVStepState.done, 'Requisition ${r.number} raised.'),
  ];

  // ---- Stores > Head > OM --------------------------------------------------
  const labels = ['Stores check', 'Head', 'OM'];
  const waiting = [
    'Stores is checking the stock for this requisition.',
    'Waiting for the Headmaster to approve.',
    'Waiting for the Operations Manager to approve.',
  ];
  final rejectedReq = s == 'REJECTED';
  final rejectedAt = r.headBy != null ? 2 : 1; // Head approved first, so a later rejection is the OM's
  final cur = switch (s) {
    'NEW' || 'STORES_REVIEW' => 0,
    'PENDING_HEAD_APPROVAL' => 1,
    'PENDING_OM_APPROVAL' => 2,
    _ => 3,
  };
  for (var i = 0; i < 3; i++) {
    final BVStepState st;
    if (rejectedReq) {
      st = i < rejectedAt ? BVStepState.done : (i == rejectedAt ? BVStepState.rejected : BVStepState.todo);
    } else {
      st = i < cur ? BVStepState.done : (i == cur ? BVStepState.current : BVStepState.todo);
    }
    final rejText = i == 1
        ? 'Rejected by the Headmaster${r.headComments == null ? '.' : ': "${r.headComments}"'}'
        : 'Rejected by the Operations Manager${r.omComments == null ? '.' : ': "${r.omComments}"'}';
    stages.add(ProgressStage(labels[i], st, st == BVStepState.rejected ? rejText : waiting[i]));
  }
  final approved = !rejectedReq && cur >= 3;

  // Was any of it on the shelf when Stores checked?
  final hasStockToIssue = r.lines.any((l) => (l.recommended ?? 0) > 0 && (l.available ?? 0) > 0);

  // Under the old review rule a requisition was closed before its purchased items arrived.
  final closedEarly = s == 'RESOLVED' && r.lines.any((l) => l.cappedAtStock);

  // ---- Purchasing (only when Stores found a shortage) ----------------------
  // Once everything is issued an unfinished purchase no longer holds the requester up.
  final issuedWithoutPurchase = s == 'RESOLVED' && !closedEarly && po?.status != 'FULLY_RECEIVED';
  final needsPurchase = !rejectedReq && !issuedWithoutPurchase && (r.hasShortage || pr != null);
  var purchaseDone = !needsPurchase;
  if (needsPurchase) {
    // Purchase request raised and submitted by the Stock Controller
    final BVStepState prState;
    String prDetail;
    if (!approved && pr == null) {
      prState = BVStepState.todo;
      prDetail = '';
    } else if (pr == null) {
      prState = BVStepState.current;
      prDetail = 'Some items are not in stock. Waiting for the Stock Controller to raise a purchase request.';
    } else if (pr.status == 'DRAFT') {
      prState = BVStepState.current;
      prDetail = 'The Stock Controller is preparing purchase request ${pr.number}.';
    } else if (pr.status == 'CANCELLED') {
      prState = BVStepState.current;
      prDetail = 'Purchase request ${pr.number} was cancelled. The Stock Controller will raise a new one.';
    } else {
      prState = BVStepState.done;
      prDetail = 'Purchase request ${pr.number} submitted.';
    }
    stages.add(ProgressStage('Purchase req.', prState, prDetail));

    // Signed approvals: OM > OD1 + OD2 > RA (above USD 1,000)
    final submitted = pr != null && pr.status != 'DRAFT' && pr.status != 'CANCELLED';
    final chain = pr?.chain ?? const ['OPERATIONS_MANAGER', 'OD1', 'OD2'];
    for (final step in chain) {
      final st = (submitted && pr != null) ? pr.stepState(step) : BVStepState.todo;
      final d = pr?.approval.decisionFor(step);
      final detail = st == BVStepState.rejected
          ? 'Purchase request rejected by ${approvalStepTitle(step)}'
              '${d?.comment == null && pr?.rejectionReason == null ? '.' : ': "${d?.comment ?? pr?.rejectionReason}"'}'
              ' The Stock Controller can raise a new one.'
          : 'Waiting for ${approvalStepTitle(step)} to sign purchase request ${pr?.number ?? ''}.';
      stages.add(ProgressStage(approvalStepLabel(step), st, detail));
    }
    final prApproved = pr != null && (pr.status == 'APPROVED' || pr.status == 'CONVERTED_TO_PO');

    // Purchase order
    final BVStepState poState;
    var poDetail = '';
    if (po != null && po.status != 'DRAFT') {
      poState = BVStepState.done;
      poDetail = 'Purchase order ${po.number} sent to ${po.supplier}.';
    } else if (po != null) {
      poState = BVStepState.current;
      poDetail = 'Purchase order ${po.number} is being prepared.';
    } else if (prApproved) {
      poState = BVStepState.current;
      poDetail = 'Approved. Waiting for the purchase order to be raised.';
    } else {
      poState = BVStepState.todo;
    }
    stages.add(ProgressStage('Order', poState, poDetail));

    // Delivered (GRV approved, stock added)
    final BVStepState delState;
    var delDetail = '';
    if (po != null && po.status == 'FULLY_RECEIVED') {
      delState = BVStepState.done;
      delDetail = 'Delivered and added to stock.';
    } else if (po != null && (po.status == 'ISSUED' || po.status == 'PARTIALLY_RECEIVED')) {
      delState = BVStepState.current;
      delDetail = switch (grv?.status) {
        'DRAFT' || 'PENDING_STOCK_VERIFICATION' => 'Delivery ${grv!.number} arrived and is being checked by Stores.',
        'PENDING_OM_APPROVAL' => 'Delivery ${grv!.number} is waiting for the Operations Manager to add it to stock.',
        _ => po.status == 'PARTIALLY_RECEIVED'
            ? 'Part of the order has been delivered. Waiting for the rest from ${po.supplier}.'
            : 'Waiting for ${po.supplier} to deliver (order ${po.number}).',
      };
    } else {
      delState = BVStepState.todo;
    }
    stages.add(ProgressStage('Delivered', delState, delDetail));
    purchaseDone = delState == BVStepState.done;
  }

  // ---- Issued from Stores ---------------------------------------------------
  final BVStepState issueState;
  var issueDetail = '';
  if (s == 'RESOLVED') {
    issueState = BVStepState.done;
    issueDetail = closedEarly ? 'The items in stock have been issued.' : 'Everything has been issued.';
  } else if (needsPurchase && !hasStockToIssue && !purchaseDone) {
    // Nothing was in stock: there is nothing to collect until the delivery arrives.
    issueState = BVStepState.todo;
  } else if (approved && (s == 'READY_FOR_ISSUE' || s == 'PARTIALLY_ISSUED')) {
    issueState = BVStepState.current;
    issueDetail = s == 'PARTIALLY_ISSUED'
        ? (purchaseDone
            ? 'Part has been issued. The rest is ready to collect from Stores.'
            : 'Items in stock have been issued. The rest will be issued after delivery.')
        : (purchaseDone ? 'Approved. Ready to collect from Stores.' : 'Items in stock can be issued now; the rest after delivery.');
  } else {
    issueState = BVStepState.todo;
  }
  stages.add(ProgressStage('Issued', issueState, issueDetail));

  return RequisitionProgress(
    stages,
    completeText: closedEarly
        ? 'Items in stock were issued and the purchased items have been delivered to Stores.'
        : 'Complete: everything has been issued.',
  );
}

// ---------------------------------------------------------------------------
// Widgets
// ---------------------------------------------------------------------------

Color _barColor(BuildContext c, RequisitionProgress p) {
  final s = Theme.of(c).colorScheme;
  if (p.rejected) return s.error;
  if (p.complete) return s.tertiary;
  return s.secondary;
}

/// Loads the purchasing data a requisition's progress depends on, then shows the
/// full view, or one thin bar when [compact]. Used on the Requester's dashboard
/// and list as well as on the detail page.
class RequisitionProgressLoader extends ConsumerWidget {
  const RequisitionProgressLoader(this.requisition, {super.key, this.compact = false});
  final Requisition requisition;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prs = ref.watch(prsP);
    final pos = ref.watch(posP);
    final grvs = ref.watch(grvsP);

    // Purchasing only matters when Stores found a shortage, so a failure there
    // must not hide the progress of an ordinary requisition.
    final ready = prs.hasValue && pos.hasValue && grvs.hasValue;
    if (!ready && requisition.hasShortage) {
      if (prs.hasError || pos.hasError || grvs.hasError) {
        return compact
            ? const SizedBox.shrink()
            : Row(children: [
                const Expanded(child: Text('Could not load the purchasing progress.')),
                TextButton(
                  onPressed: () {
                    ref.invalidate(prsP);
                    ref.invalidate(posP);
                    ref.invalidate(grvsP);
                  },
                  child: const Text('Try again'),
                ),
              ]);
      }
      return const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 10), child: LinearProgressIndicator(minHeight: 6));
    }

    final progress = progressFor(
      requisition,
      prs: prs.valueOrNull ?? const [],
      pos: pos.valueOrNull ?? const [],
      grvs: grvs.valueOrNull ?? const [],
    );
    return compact ? RequisitionProgressBar(progress) : RequisitionProgressView(progress);
  }
}

/// Full progress: headline, progress bar with percentage, and every stage.
class RequisitionProgressView extends StatelessWidget {
  const RequisitionProgressView(this.progress, {super.key});
  final RequisitionProgress progress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final pct = (progress.fraction * 100).round();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(progress.headline, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 10,
              color: _barColor(context, progress),
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              semanticsLabel: 'Requisition progress',
              semanticsValue: '$pct percent',
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text('$pct%', style: t.labelLarge),
      ]),
      const SizedBox(height: 4),
      Text('${progress.done} of ${progress.total} steps done', style: t.labelSmall),
      const SizedBox(height: 14),
      ChainStepper(progress.steps),
    ]);
  }
}

/// Compact progress for list rows: a thin bar and one line saying what is happening.
class RequisitionProgressBar extends StatelessWidget {
  const RequisitionProgressBar(this.progress, {super.key});
  final RequisitionProgress progress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress.fraction,
            minHeight: 6,
            color: _barColor(context, progress),
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            semanticsLabel: 'Requisition progress',
            semanticsValue: '${(progress.fraction * 100).round()} percent',
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${progress.done}/${progress.total} | ${progress.headline}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}
