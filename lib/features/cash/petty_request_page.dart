import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/requisition_progress.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// FRM-08: the first issue of the imprest, or a weekly top-up.
/// OM requests > OD1 and OD2 sign > HOA raises a voucher per fee income bucket > signed and paid from HP4.
class PettyRequestPage extends ConsumerStatefulWidget {
  const PettyRequestPage({super.key, required this.id});
  final int id;
  @override
  ConsumerState<PettyRequestPage> createState() => _PettyRequestPageState();
}

class _PettyRequestPageState extends ConsumerState<PettyRequestPage> {
  bool _busy = false;
  bool _signed = false;
  final _comment = TextEditingController();
  final _pad = GlobalKey<SignatureFieldState>();

  Future<void> _approve(PettyRequest q) async {
    final image = await _pad.currentState!.capture();
    if (mounted) await _run(() => ref.read(repoProvider).approvePettyRequest(q.id, image, _comment.text), 'Signed and approved.');
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, String ok) async {
    setState(() => _busy = true);
    await act(context, ref, f, ok);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reject(PettyRequest q) async {
    final reason = await showCommentDialog(context, title: 'Reject request', message: 'Say what the Operations Manager must correct.');
    if (reason != null && mounted) await _run(() => ref.read(repoProvider).rejectPettyRequest(q.id, reason), 'Request rejected.');
  }

  Future<void> _vouchers(PettyRequest q) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _VoucherDialog(q));
    if (body != null && mounted) {
      await _run(() => ref.read(repoProvider).pettyRequestVouchers(q.id, body), 'Voucher(s) raised. They go to the Operations Manager.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    return PageBody(
      title: 'Petty cash request',
      actions: [
        OutlinedButton.icon(
          style: canvasOutlined(context),
          onPressed: () => context.go('/app/petty-cash'),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('Back'),
        ),
      ],
      children: [
        AsyncBody<PettyRequest>(
          value: ref.watch(pettyRequestByIdP(widget.id)),
          onRetry: () => ref.invalidate(pettyRequestByIdP(widget.id)),
          builder: (q) => _body(me, q),
        ),
      ],
    );
  }

  Widget _body(Session me, PettyRequest q) {
    const gap = SizedBox(height: 16);
    final pending = q.status == 'PENDING_OD_APPROVAL';
    final canApprove = pending &&
        ((me.role == Role.od1 && q.od1.isEmpty) || (me.role == Role.od2 && q.od2.isEmpty));
    final missing = q.isInitial
        ? q.vouchers.where((v) => !v.isClosed).isEmpty
        : q.byBucket.any((b) => b.voucher == null || b.voucher!.isClosed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(q.number, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            StatePill(q.status),
            Text(money(q.amount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 32, runSpacing: 8, children: [
            Fact('Type', q.typeLabel),
            Fact('Ceiling', money(q.ceiling)),
            Fact('Requested by', q.requestedBy),
            if (q.requestedAt != null) Fact('Requested', stamp(q.requestedAt!)),
            if (!q.isInitial) ...[
              Fact('Receipts', money(q.receipts ?? 0)),
              Fact('Cash counted', money(q.cashCounted ?? 0)),
              Fact('Difference', (q.variance ?? 0).abs() < 0.005 ? 'None' : money(q.variance!)),
            ],
            Fact('OD1', q.od1.isEmpty ? '' : '${q.od1}${q.od1At == null ? '' : ', ${stamp(q.od1At!)}'}'),
            Fact('OD2', q.od2.isEmpty ? '' : '${q.od2}${q.od2At == null ? '' : ', ${stamp(q.od2At!)}'}'),
            if (q.fundedAt != null) Fact('Paid into the box', stamp(q.fundedAt!)),
          ]),
          if (q.explanation.isNotEmpty) ...[const SizedBox(height: 12), Text('Explanation: "${q.explanation}"')],
          if (q.status == 'REJECTED') ...[
            const SizedBox(height: 12),
            Text('Rejected by ${q.rejectedBy}: "${q.rejectionReason}". The receipts can go on a new request.'),
          ],
        ]),
      ),
      gap,
      Panel(title: 'Progress', child: ChainStepper(q.steps)),
      if (q.od1SignatureId != null || q.od2SignatureId != null) ...[
        gap,
        Panel(
          title: 'Signed by the Operations Directors (FRM-08)',
          child: Wrap(spacing: 24, runSpacing: 16, children: [
            if (q.od1SignatureId != null)
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('OD1', style: TextStyle(fontWeight: FontWeight.w600)),
                SignatureImage(q.od1SignatureId!, q.od1),
                if (q.od1Comment.isNotEmpty) Text('"${q.od1Comment}"'),
              ]),
            if (q.od2SignatureId != null)
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('OD2', style: TextStyle(fontWeight: FontWeight.w600)),
                SignatureImage(q.od2SignatureId!, q.od2),
                if (q.od2Comment.isNotEmpty) Text('"${q.od2Comment}"'),
              ]),
          ]),
        ),
      ],
      if (q.byBucket.isNotEmpty || q.vouchers.isNotEmpty) ...[
        gap,
        Panel(
          title: 'Paid from HP4',
          child: Column(children: [
            for (final b in q.byBucket)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: b.voucher == null ? null : () => context.go('/app/payments/${b.voucher!.id}'),
                title: Text(fundingLabel(b.bucket, b.ledgerLine)),
                subtitle: Text(b.voucher == null ? 'No voucher yet' : 'Voucher ${b.voucher!.number}'),
                trailing: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(money(b.amount)),
                  if (b.voucher != null) StatePill(b.voucher!.status),
                ]),
              ),
          ]),
        ),
      ],
      if (canApprove) ...[
        gap,
        Panel(
          title: 'Your decision',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(q.isInitial
                ? 'Issue the ${money(q.amount)} petty cash imprest from HP4.'
                : 'Top up the box by ${money(q.amount)}, charged to the buckets the receipts were spent from.'),
            const SizedBox(height: 8),
            TextField(controller: _comment, maxLength: 1000, decoration: const InputDecoration(labelText: 'Comment (optional)', counterText: '')),
            const SizedBox(height: 12),
            const Text('Sign to approve'),
            const SizedBox(height: 8),
            SignatureField(key: _pad, onChanged: (x) => setState(() => _signed = x)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              Builder(builder: (c) => OutlinedButton(style: dangerOutlined(c), onPressed: _busy ? null : () => _reject(q), child: const Text('Reject'))),
              Builder(
                builder: (c) => FilledButton(
                  style: ctaStyle(c),
                  onPressed: _busy || !_signed ? null : () => _approve(q),
                  child: const Text('Sign and approve'),
                ),
              ),
            ]),
          ]),
        ),
      ],
      if (q.status == 'APPROVED' && me.role == Role.hoa && missing) ...[
        gap,
        Panel(
          title: 'Head Office Admin',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(q.isInitial
                ? 'Raise the voucher for the ${money(q.amount)} imprest.'
                : 'Raise one voucher for each fee income type charged.'),
            const SizedBox(height: 12),
            Builder(builder: (c) => FilledButton(style: ctaStyle(c), onPressed: _busy ? null : () => _vouchers(q), child: const Text('Raise voucher(s)'))),
          ]),
        ),
      ],
      if (q.spends.isNotEmpty) ...[
        gap,
        Panel(
          title: 'Receipts claimed (FRM-19)',
          child: Column(children: [
            for (final s in q.spends)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${s.number} | ${s.description}'),
                subtitle: Text('${s.recipient} | ${s.funding}${s.receiptRef.isEmpty ? '' : ' | receipt ${s.receiptRef}'}'),
                trailing: Text(money(s.spent ?? 0)),
              ),
          ]),
        ),
      ],
    ]);
  }
}

class _VoucherDialog extends StatefulWidget {
  const _VoucherDialog(this.q);
  final PettyRequest q;
  @override
  State<_VoucherDialog> createState() => _VoucherDialogState();
}

class _VoucherDialogState extends State<_VoucherDialog> {
  final _budget = TextEditingController(text: 'Petty cash imprest');
  String _type = 'OPEX';
  String? _bucket, _ledger;

  @override
  void dispose() {
    _budget.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.q.isInitial;
    final ok = !initial || (_bucket != null && (_bucket != 'FEES' || _ledger != null) && _budget.text.trim().isNotEmpty);
    return AlertDialog(
      title: const Text('Raise petty cash voucher(s)'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: 'OPEX', label: Text('Opex')), ButtonSegment(value: 'CAPEX', label: Text('Capex'))],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          if (initial) ...[
            const SizedBox(height: 12),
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
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _ledger,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Fees ledger line *'),
                items: [for (final e in kLedgerLines.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _ledger = v),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _budget,
              maxLength: 150,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Budget line *', counterText: ''),
            ),
          ] else ...[
            const SizedBox(height: 12),
            for (final b in widget.q.byBucket.where((b) => b.voucher == null || b.voucher!.isClosed))
              Text('${fundingLabel(b.bucket, b.ledgerLine)}: ${money(b.amount)}'),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'expenditureType': _type,
                    if (initial) 'bucket': _bucket,
                    if (initial && _bucket == 'FEES') 'ledgerLine': _ledger,
                    if (initial) 'budgetLine': _budget.text.trim(),
                  }),
          child: const Text('Raise'),
        ),
      ],
    );
  }
}
