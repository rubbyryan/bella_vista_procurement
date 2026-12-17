import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/requisition_progress.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';
import 'pay_dialog.dart';

/// Payment voucher: HOA raises > OM authorises > OD1 + OD2 co-sign above USD 300 > RA above USD 1,000 or
/// outside budget > HOA pays from HP4.
class VoucherDetailPage extends ConsumerStatefulWidget {
  const VoucherDetailPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<VoucherDetailPage> createState() => _VoucherDetailPageState();
}

class _VoucherDetailPageState extends ConsumerState<VoucherDetailPage> {
  final _comment = TextEditingController();
  final _pad = GlobalKey<SignatureFieldState>();
  bool _signed = false;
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
    setState(() {
      _busy = false;
      if (done) _signed = false;
    });
    if (done) _comment.clear();
  }

  Future<void> _authorise(PaymentVoucher v) => _run(() async {
        final image = await _pad.currentState!.capture();
        await ref.read(repoProvider).authoriseVoucher(v.id, image, _comment.text);
      }, 'Signed.');

  Future<void> _reject(PaymentVoucher v) async {
    final reason = await showCommentDialog(context,
        title: 'Reject payment voucher',
        message: 'A comment is required. Rejection is final: the Head Office Admin has to raise a new voucher.');
    if (reason != null && mounted) await _run(() => ref.read(repoProvider).rejectVoucher(v.id, reason), 'Rejected.');
  }

  Future<void> _cancel(PaymentVoucher v) async {
    final x = await askFields(context,
        title: 'Cancel payment voucher', labels: const ['Reason'], required: const [true], confirm: 'Cancel voucher', danger: true);
    if (x != null && mounted) await _run(() => ref.read(repoProvider).cancelVoucher(v.id, x[0]), 'Voucher cancelled.');
  }

  Future<void> _pay(PaymentVoucher v) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => PayDialog(v));
    if (body != null && mounted) {
      await _run(() => ref.read(repoProvider).payVoucher(v.id, body), 'Paid. The HP4 balance has been updated.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Payment voucher',
      actions: [
        OutlinedButton.icon(
          style: canvasOutlined(context),
          onPressed: () => context.go('/app/payments'),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Back'),
        ),
      ],
      children: [
        AsyncBody<List<PaymentVoucher>>(
          value: ref.watch(vouchersP),
          onRetry: () => ref.invalidate(vouchersP),
          builder: (all) {
            final v = all.where((x) => x.id == widget.id).firstOrNull;
            return v == null ? const Panel(child: Text('Payment voucher not found.')) : _body(me, v);
          },
        ),
      ],
    );
  }

  Widget _body(Session me, PaymentVoucher v) {
    const gap = SizedBox(height: 16);
    final canSign = v.approval.awaiting.contains(approvalStepOf(me.role)) && v.raisedBy != me.username;
    final open = v.approval.awaiting.isNotEmpty || v.status == 'AUTHORISED';
    return Column(children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(v.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            if (v.status == 'PAID') PaidStamp(v.paidAt) else StatePill(v.status),
            Text(money(v.amount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 32, runSpacing: 8, children: [
            Fact('Pay to', v.payee),
            Fact('For', v.purposeLabel),
            Fact(v.isSupplierInvoice ? 'Invoice' : 'Reference', v.invoiceNumber),
            if (v.isSupplierInvoice) ...[
              Fact('Purchase order', v.poNumber),
              Fact('Purchase request', v.prNumber),
              Fact('Requisition', v.reqNumber.isEmpty ? 'Restock' : v.reqNumber),
            ],
            if (v.isSupplierInvoice) Fact('Invoice date', v.invoiceDate == null ? '' : dmy(v.invoiceDate!)),
            Fact('Funded by', v.funding),
            Fact('Classification', v.expenditure == 'CAPEX' ? 'Capex' : 'Opex'),
            Fact('Budget line', v.budgetLine),
            Fact('Raised by', v.raisedByName),
            Fact('Raised', v.raisedAt == null ? '' : stamp(v.raisedAt!)),
          ]),
          if (v.description.isNotEmpty) ...[const SizedBox(height: 12), Text(v.description)],
          if (v.poId != 0)
            TextButton(onPressed: () => context.go('/app/purchase-orders/${v.poId}'), child: Text('Open ${v.poNumber}'))
          else if (v.advanceId != null)
            TextButton(onPressed: () => context.go('/app/advances/${v.advanceId}'), child: Text('Open advance ${v.invoiceNumber}'))
          else if (v.pettyCashRequestId != null)
            TextButton(
                onPressed: () => context.go('/app/petty-cash/requests/${v.pettyCashRequestId}'),
                child: Text('Open petty cash request ${v.invoiceNumber}')),
        ]),
      ),
      gap,
      Panel(title: 'Progress', child: ChainStepper(v.steps)),
      if (v.isSupplierInvoice) ...[
      gap,
      Panel(
        title: 'Three-way match',
        child: Wrap(spacing: 32, runSpacing: 8, children: [
          Fact('Purchase order', money(v.orderTotal)),
          Fact('Goods received', money(v.received)),
          if (v.vouchered > 0) Fact('Vouchered before', money(v.vouchered)),
          Fact('Invoice', money(v.amount)),
        ]),
      ),
      ],
      if (v.approval.history.isNotEmpty || v.isClosed) ...[
        gap,
        Panel(
          title: 'Authorisation',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in v.approval.history) SignedEntry(e),
            if (v.cancellationReason != null) Text('Cancelled: "${v.cancellationReason}"'),
            if (v.status == 'REJECTED')
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Rejection is final. The Head Office Admin can raise a new voucher.'),
              ),
          ]),
        ),
      ],
      if (canSign) ...[
        gap,
        Panel(
          title: 'Your decision',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _comment,
              minLines: 2,
              maxLines: 4,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'Your comment (optional)'),
            ),
            const SizedBox(height: 8),
            const Text('Sign below to authorise the payment'),
            const SizedBox(height: 8),
            SignatureField(key: _pad, onChanged: (x) => setState(() => _signed = x)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              Builder(builder: (c) => OutlinedButton(
                  style: dangerOutlined(c), onPressed: _busy ? null : () => _reject(v), child: const Text('Reject'))),
              Builder(builder: (c) => FilledButton(
                  style: ctaStyle(c),
                  onPressed: (_busy || !_signed) ? null : () => _authorise(v),
                  child: const Text('Sign & authorise'))),
            ]),
          ]),
        ),
      ],
      if (me.role == Role.hoa && open) ...[
        gap,
        Panel(
          title: 'Head Office Admin',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v.status == 'AUTHORISED'
                ? 'Authorised. Pay from HP4 and have the payee sign.'
                : 'Waiting for signatures before it can be paid.'),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              Builder(builder: (c) => OutlinedButton(
                  style: dangerOutlined(c), onPressed: _busy ? null : () => _cancel(v), child: const Text('Cancel voucher'))),
              if (v.status == 'AUTHORISED')
                Builder(builder: (c) => FilledButton(
                    style: ctaStyle(c), onPressed: _busy ? null : () => _pay(v), child: const Text('Pay from HP4'))),
            ]),
          ]),
        ),
      ],
      if (v.status == 'PAID') ...[
        gap,
        Panel(
          title: 'Payment',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 32, runSpacing: 8, children: [
              Fact('Method', kPaymentMethods[v.method] ?? v.method),
              Fact('Reference', v.reference),
              Fact('Paid by', v.paidBy),
              Fact('Received by', v.payeeSigner),
            ]),
            if (v.payeeSignatureId != null) ...[
              const SizedBox(height: 12),
              SignatureImage(v.payeeSignatureId!, v.payeeSigner),
            ],
          ]),
        ),
      ],
    ]);
  }
}

/// The PAID stamp on a settled voucher.
class PaidStamp extends StatelessWidget {
  const PaidStamp(this.at, {super.key});
  final DateTime? at;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.tertiary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(border: Border.all(color: c, width: 3), borderRadius: BorderRadius.circular(6)),
      child: Text('PAID${at == null ? '' : ' ${dmy(at!)}'}',
          style: TextStyle(color: c, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
    );
  }
}
