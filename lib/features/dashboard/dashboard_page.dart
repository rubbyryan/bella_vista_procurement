import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'admin_dashboard.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';
import '../stock/stock_page.dart' show lowStockCount;

class _Work {
  _Work(this.kind, this.ref, this.why, this.path, this.status, this.at);
  final String kind;
  final String ref;
  final String why;
  final String path;
  final String status;
  final int at;
}

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  List<_Work> _work(Session me, List<Requisition> reqs, List<PurchaseRequest> prs, List<PurchaseOrder> pos, List<Grv> grvs,
      List<PaymentVoucher> vouchers, List<Advance> advances, List<PettyRequest> petty, PettySummary? box) {
    final w = <_Work>[];
    for (final r in reqs) {
      final p = '/app/requisitions/${r.id}';
      switch (me.role) {
        case Role.stores:
          if (r.status == 'NEW' || r.status == 'STORES_REVIEW') w.add(_Work('Requisition', r.number, 'Check stock and send for approval', p, r.status, r.id));
          if (r.status == 'READY_FOR_ISSUE' || r.status == 'PARTIALLY_ISSUED') w.add(_Work('Requisition', r.number, 'Issue stock', p, r.status, r.id));
        case Role.head:
          if (r.status == 'PENDING_HEAD_APPROVAL') w.add(_Work('Requisition', r.number, 'Approval needed', p, r.status, r.id));
        case Role.om:
          if (r.status == 'PENDING_OM_APPROVAL') w.add(_Work('Requisition', r.number, 'Approval needed', p, r.status, r.id));
        case Role.requester:
          if (me.owns(r.officer) && r.status == 'REJECTED') w.add(_Work('Requisition', r.number, 'Rejected: see the comment', p, r.status, r.id));
        default:
          break;
      }
    }
    for (final r in prs) {
      final p = '/app/purchase-requests/${r.id}';
      switch (me.role) {
        case Role.head || Role.om || Role.od1 || Role.od2 || Role.ra:
          if (r.approval.awaiting.contains(approvalStepOf(me.role)) && r.raisedBy != me.username) {
            w.add(_Work('Purchase request', r.number, 'Your signature is needed', p, r.status, r.id));
          }
        case Role.stores:
          if (r.status == 'DRAFT' && (r.raisedBy.isEmpty || me.owns(r.raisedBy))) {
            w.add(_Work('Purchase request', r.number, 'Submit for approval', p, r.status, r.id));
          }
        default:
          break;
      }
      if (me.role == Role.om && r.status == 'APPROVED') {
        w.add(_Work('Purchase request', r.number, 'Create the purchase order', p, r.status, r.id));
      }
    }
    for (final o in pos) {
      final p = '/app/purchase-orders/${o.id}';
      if (me.role == Role.om && o.status == 'DRAFT') {
        w.add(_Work('Purchase order', o.number, 'Issue to the supplier', p, o.status, o.id));
      }
      if (me.role == Role.hoa) {
        // Goods have arrived and nothing has been vouchered yet.
        if ((o.status == 'PARTIALLY_RECEIVED' || o.status == 'FULLY_RECEIVED') &&
            !vouchers.any((v) => v.poId == o.id && !v.isClosed)) {
          w.add(_Work('Purchase order', o.number, 'Match the invoice and raise the payment voucher', p, o.status, o.id));
        }
      }
      if ((me.role == Role.stores || me.role == Role.security) && (o.status == 'ISSUED' || o.status == 'PARTIALLY_RECEIVED')) {
        w.add(_Work('Purchase order', o.number, 'Receive the delivery when it arrives', p, o.status, o.id));
      }
    }
    for (final g in grvs) {
      final p = '/app/deliveries/${g.id}';
      if (g.status == 'DRAFT' && (me.role == Role.stores || me.role == Role.security)) w.add(_Work('Delivery', g.number, 'Submit for verification', p, g.status, g.id));
      if (g.status == 'PENDING_STOCK_VERIFICATION' && me.role == Role.stores) w.add(_Work('Delivery', g.number, 'Verify the delivery', p, g.status, g.id));
      if (g.awaitingRequester && me.owns(g.requester ?? '')) {
        // Requesters have no Deliveries page, so they sign on their requisition.
        final reqId = prs.where((r) => r.id == pos.where((o) => o.id == g.poId).firstOrNull?.prId).firstOrNull?.requisitionId;
        if (reqId != null) w.add(_Work('Delivery', g.number, 'Sign for the goods', '/app/requisitions/$reqId', g.status, g.id));
      }
      if (g.status == 'PENDING_OM_APPROVAL' && me.role == Role.om) w.add(_Work('Delivery', g.number, 'Approve and add to stock', p, g.status, g.id));
    }
    for (final v in vouchers) {
      final p = '/app/payments/${v.id}';
      if (v.approval.awaiting.contains(approvalStepOf(me.role)) && v.raisedBy != me.username) {
        w.add(_Work('Payment voucher', v.number, 'Your signature is needed', p, v.status, v.id));
      }
      if (v.status == 'AUTHORISED' && me.role == Role.hoa) {
        w.add(_Work('Payment voucher', v.number, 'Pay from HP4', p, v.status, v.id));
      }
    }
    // Purchase advances (BVC-BOP-FIN-028 s.6)
    for (final a in advances) {
      final p = '/app/advances/${a.id}';
      final mine = a.holder.toLowerCase() == me.username.toLowerCase();
      if (me.role == Role.hoa && a.status == 'AWAITING_PAYMENT' && a.activeVoucher == null) {
        w.add(_Work('Purchase advance', a.number, 'Raise the advance voucher', p, a.status, a.id));
      }
      if (me.role == Role.stores && a.status == 'ISSUED' && a.goodsAt == null) {
        w.add(_Work('Purchase advance', a.number, 'Check the goods bought (GRV)', p, a.status, a.id));
      }
      if (a.status == 'ISSUED' && a.awaitingRequesterSignature && me.owns(a.requester)) {
        w.add(_Work('Purchase advance', a.number, 'Sign for the goods bought with cash', p, a.status, a.id));
      }
      if (me.role == Role.hoa && a.status == 'ISSUED' && a.stockAddedAt != null) {
        w.add(_Work('Purchase advance', a.number, 'Acquit: receipts and change', p, a.status, a.id));
      }
      if (a.overdue && (me.role == Role.hoa || me.role == Role.om || me.role == Role.od1 || me.role == Role.od2)) {
        w.add(_Work('Purchase advance', a.number, 'Overdue: ${a.holderName} has not acquitted', p, a.status, a.id));
      }
      if (mine && a.status == 'ISSUED') {
        w.add(_Work('Purchase advance', a.number,
            'Return receipts and change${a.dueBy == null ? '' : ' by ${dmy(a.dueBy!)}'}', p, a.status, a.id));
      }
    }
    // Petty cash (BVC-BOP-FIN-028 s.4)
    for (final q in petty) {
      final p = '/app/petty-cash/requests/${q.id}';
      if (q.status == 'PENDING_OD_APPROVAL' &&
          ((me.role == Role.od1 && q.od1.isEmpty) || (me.role == Role.od2 && q.od2.isEmpty))) {
        w.add(_Work('Petty cash', q.number, 'Sign the ${q.typeLabel.toLowerCase()}', p, q.status, q.id));
      }
      final needsVoucher = q.isInitial
          ? q.vouchers.where((v) => !v.isClosed).isEmpty
          : q.byBucket.any((b) => b.voucher == null || b.voucher!.isClosed);
      if (me.role == Role.hoa && q.status == 'APPROVED' && needsVoucher) {
        w.add(_Work('Petty cash', q.number, 'Raise the petty cash voucher', p, q.status, q.id));
      }
    }
    if (me.role == Role.om && box != null && box.overdueCount > 0) {
      w.add(_Work('Petty cash', 'Box', '${box.overdueCount} handout(s) overdue: collect receipts and change',
          '/app/petty-cash', 'OPEN', 0));
    }
    return w;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    if (me.role == Role.admin) return const AdminDashboard();
    final reqsA = ref.watch(requisitionsP);
    final prsA = ref.watch(prsP);
    final posA = ref.watch(posP);
    final grvsA = ref.watch(grvsP);
    final vouchers = canSeePayments(me.role)
        ? (ref.watch(vouchersP).valueOrNull ?? const <PaymentVoucher>[])
        : const <PaymentVoucher>[];
    final advances = me.role == Role.security
        ? const <Advance>[]
        : (ref.watch(advancesP).valueOrNull ?? const <Advance>[]);
    final petty = canSeePettyCash(me.role)
        ? (ref.watch(pettyRequestsP).valueOrNull ?? const <PettyRequest>[])
        : const <PettyRequest>[];
    final box = me.role == Role.om ? ref.watch(pettyCashP).valueOrNull : null;
    final itemsA = ref.watch(itemsP);
    final balA = ref.watch(balancesP);

    final err = [reqsA, prsA, posA, grvsA].where((a) => a.hasError).firstOrNull;
    final loading = [reqsA, prsA, posA, grvsA].any((a) => a.isLoading && !a.hasValue);

    PageBody wrap(List<Widget> c) => PageBody(
      title: '${me.roleTitle} Dashboard',
      subtitle: '${_greeting()}, ${me.name.split(' ').first}${me.role == Role.requester && me.department.isNotEmpty ? ' | ${me.department}' : ''}',
      children: c,
    );

    if (err != null) {
      return wrap([AsyncBody<int>(value: AsyncError(err.error!, StackTrace.empty), builder: (_) => const SizedBox(), onRetry: () => refreshAll(ref))]);
    }
    if (loading) return wrap(const [Panel(child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())))]);

    final reqs = reqsA.value!;
    final prs = prsA.value!;
    final pos = posA.value!;
    final grvs = grvsA.value!;
    final work = _work(me, reqs, prs, pos, grvs, vouchers, advances, petty, box)..sort((a, b) => a.at.compareTo(b.at));
    final low = (itemsA.valueOrNull != null && balA.valueOrNull != null) ? lowStockCount(itemsA.valueOrNull!, balA.valueOrNull!) : null;
    void go(String p) => context.go(p);
    final myReqs = me.role == Role.requester
        ? (reqs.where((r) => me.owns(r.officer)).toList()..sort((a, b) => b.id.compareTo(a.id)))
        : <Requisition>[];

    final kpis = <Widget>[
      KpiCard(label: 'Waiting for me', value: '${work.length}', icon: Icons.pending_actions_rounded, warn: work.isNotEmpty),
      if (me.role != Role.security && me.role != Role.od1 && me.role != Role.od2 && me.role != Role.ra)
        KpiCard(
          label: me.role == Role.requester ? 'My open requisitions' : 'Open requisitions',
          value: '${reqs.where((r) => !const ['RESOLVED', 'REJECTED', 'CONVERTED_TO_PURCHASE'].contains(r.status) && (me.role != Role.requester || me.owns(r.officer))).length}',
          icon: Icons.description_rounded,
          onTap: () => go('/app/requisitions'),
        ),
      if (me.role != Role.requester && me.role != Role.head && me.role != Role.security)
        KpiCard(
          label: 'Open purchase requests',
          value: '${prs.where((p) => !const ['CONVERTED_TO_PO', 'CONVERTED_TO_ADVANCE', 'CANCELLED', 'REJECTED'].contains(p.status)).length}',
          icon: Icons.shopping_cart_rounded,
          onTap: () => go('/app/purchases'),
        ),
      if (me.role == Role.hoa || me.role == Role.om || me.role == Role.od1 || me.role == Role.od2)
        KpiCard(
          label: 'Unpaid vouchers',
          value: '${vouchers.where((v) => !v.isClosed && v.status != 'PAID').length}',
          icon: Icons.payments_rounded,
          onTap: () => go('/app/payments'),
        ),
      if (me.role == Role.stores || me.role == Role.om || me.role == Role.security)
        KpiCard(
          label: 'Deliveries in progress',
          value: '${grvs.where((g) => !g.stockAdded && g.status != 'REJECTED').length}',
          icon: Icons.local_shipping_rounded,
          onTap: () => go('/app/deliveries'),
        ),
      if ((me.role == Role.stores || me.role == Role.om) && low != null)
        KpiCard(label: 'Items at reorder level', value: '$low', icon: Icons.warning_amber_rounded, warn: low > 0, onTap: () => go('/app/stock')),
    ];

    return wrap([
      ResponsiveGrid(children: kpis),
      Panel(
        title: 'Waiting for you',
        child: work.isEmpty
            ? const Padding(padding: EdgeInsets.all(8), child: Text('Nothing is waiting for you. Great work!'))
            : Column(children: [
          for (var i = 0; i < work.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListRow(
              path: work[i].path,
              ref: work[i].ref,
              a: work[i].kind,
              b: work[i].why,
              chip: StatePill(work[i].status),
            ),
          ],
        ]),
      ),
      if (me.role == Role.requester)
        Panel(
          title: 'My recent requisitions',
          child: myReqs.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    const Expanded(child: Text('You have not made any requisitions yet.')),
                    TextButton(onPressed: () => go('/app/requisitions/new'), child: const Text('New requisition')),
                  ]),
                )
              : Column(children: [
                  for (var i = 0; i < myReqs.length && i < 5; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListRow(
                      path: '/app/requisitions/${myReqs[i].id}',
                      ref: myReqs[i].number,
                      a: 'Requisition',
                      b: myReqs[i].summary,
                      chip: StatePill(myReqs[i].status),
                    ),
                  ],
                  if (myReqs.length > 5)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(onPressed: () => go('/app/requisitions'), child: Text('View all ${myReqs.length}')),
                    ),
                ]),
        ),
    ]);
  }
}