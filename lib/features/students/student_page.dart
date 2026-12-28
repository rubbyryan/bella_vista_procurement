import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/student_store.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';
import 'charge_dialogs.dart';
import 'receipt_dialogs.dart';
import 'student_dialog.dart';

/// One student's account: invoices, receipts and uniforms handed over.
class StudentPage extends ConsumerWidget {
  const StudentPage({super.key, required this.id});
  final int id;

  Future<void> _charge(BuildContext context, WidgetRef ref, Student s) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ChargeDialog(s));
    if (body == null || !context.mounted) return;
    await act(context, ref, () => ref.read(repoProvider).chargeStudent(body), 'Invoice raised.');
  }

  Future<void> _uniforms(BuildContext context, WidgetRef ref, Student s) async {
    final lines =
        await showDialog<List<Map<String, dynamic>>>(context: context, builder: (_) => UniformInvoiceDialog(s));
    if (lines == null || !context.mounted) return;
    await act(context, ref, () => ref.read(repoProvider).invoiceUniforms(s.id, lines), 'Uniform invoice raised.');
  }

  Future<void> _receive(BuildContext context, WidgetRef ref, StudentAccount a) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ReceivePaymentDialog(a));
    if (body == null || !context.mounted) return;
    StudentReceipt? receipt;
    await act(context, ref, () async => receipt = await ref.read(repoProvider).receiveStudentPayment(body),
        'Receipt issued.');
    if (receipt != null && context.mounted) {
      await showDialog<void>(context: context, builder: (_) => ReceiptDialog(receipt!));
    }
  }

  Future<void> _withReason(BuildContext context, WidgetRef ref, String title, String note, String done,
      Future<void> Function(String reason) f) async {
    final v = await askFields(context,
        title: title, note: note, labels: const ['Reason'], required: const [true], confirm: 'Confirm', danger: true);
    if (v == null || !context.mounted) return;
    await act(context, ref, () => f(v.first), done);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final account = ref.watch(studentAccountP(id));
    final a = account.valueOrNull;
    final isFro = me.roleCode == 'FRO';
    final isOm = me.role == Role.om;
    return PageBody(
      title: a?.student.name ?? 'Student',
      subtitle: a == null ? null : '${a.student.number} | ${a.student.className}',
      actions: [
        if (isFro && a != null) ...[
          OutlinedButton.icon(
              onPressed: () => editStudent(context, ref, a.student),
              icon: const Icon(Icons.edit_rounded),
              label: const Text('Edit')),
          if (a.student.active) ...[
            OutlinedButton.icon(
                onPressed: () => _charge(context, ref, a.student),
                icon: const Icon(Icons.post_add_rounded),
                label: const Text('Add charge')),
            OutlinedButton.icon(
                onPressed: () => _uniforms(context, ref, a.student),
                icon: const Icon(Icons.checkroom_rounded),
                label: const Text('Uniforms')),
          ],
          FilledButton.icon(
            style: ctaStyle(context),
            onPressed: a.student.balance > 0 ? () => _receive(context, ref, a) : null,
            icon: const Icon(Icons.payments_rounded),
            label: const Text('Receive payment'),
          ),
        ],
      ],
      children: [
        AsyncBody<StudentAccount>(
          value: account,
          onRetry: () => ref.invalidate(studentAccountP(id)),
          builder: (a) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Panel(
              child: Wrap(spacing: 32, runSpacing: 12, children: [
                Fact('Owing', money(a.student.balance)),
                Fact('School', kSections[a.student.section] ?? ''),
                Fact('Boarding', kResidences[a.student.residence] ?? ''),
                if (a.student.dateOfBirth != null) Fact('Date of birth', dmy(a.student.dateOfBirth!)),
                Fact('Parent or guardian', a.student.guardianName),
                Fact('Phone', a.student.guardianPhone),
                if (a.student.guardianEmail.isNotEmpty) Fact('Email', a.student.guardianEmail),
                if (!a.student.active) const StatusChip('Left', StatusKind.neutral),
              ]),
            ),
            const SizedBox(height: 16),
            Panel(
              title: 'Invoices',
              child: Column(children: [
                if (a.charges.isEmpty) const Text('Nothing charged yet.'),
                for (final c in a.charges)
                  _ChargeTile(
                    c,
                    onCancel: isOm && c.status == 'UNPAID'
                        ? () => _withReason(context, ref, 'Cancel ${c.number}?', '${c.title}, ${money(c.amount)}.',
                            'Invoice cancelled.', (r) => ref.read(repoProvider).cancelCharge(c.id, r))
                        : null,
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            Panel(
              title: 'Receipts',
              child: Column(children: [
                if (a.receipts.isEmpty) const Text('Nothing paid yet.'),
                for (final r in a.receipts)
                  ReceiptTile(
                    r,
                    onReverse: isOm
                        ? () => _withReason(
                            context,
                            ref,
                            'Reverse ${r.number}?',
                            'The ${money(r.amount)} becomes owing again. The receipt stays on file as reversed.',
                            'Receipt reversed.',
                            (x) => ref.read(repoProvider).reverseReceipt(r.id, x))
                        : null,
                  ),
              ]),
            ),
            if (a.releases.isNotEmpty) ...[
              const SizedBox(height: 16),
              Panel(
                title: 'Uniforms handed over',
                child: Column(children: [
                  for (final r in a.releases)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text('${r.number} | ${r.items}'),
                      subtitle: Text('${r.invoice} | from ${r.releasedBy} to ${r.receivedBy}'
                          '${r.at == null ? '' : ' | ${stamp(r.at!)}'}'),
                      trailing: SignatureImage(r.recipientSignatureId, r.receivedBy),
                    ),
                ]),
              ),
            ],
          ]),
        ),
      ],
    );
  }
}

class _ChargeTile extends StatelessWidget {
  const _ChargeTile(this.c, {this.onCancel});
  final StudentCharge c;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final lines = [
      '${c.number} | ${fundingLabel(c.bucket, c.ledgerLine)}',
      if (c.lines.isNotEmpty)
        c.lines
            .map((l) => '${l.quantity} x ${l.item} at ${money(l.unitPrice)}${l.released == 0 ? '' : ' (${l.released} handed over)'}')
            .join('; '),
      if (c.coversFrom != null && c.coversTo != null) 'Lunch from ${dmy(c.coversFrom!)} to ${dmy(c.coversTo!)}',
      if (c.dueDate != null && c.balance > 0) 'Pay by ${dmy(c.dueDate!)}',
      if (c.status == 'PARTIALLY_PAID') '${money(c.paid)} paid, ${money(c.balance)} owing',
      if (c.status == 'CANCELLED') 'Cancelled by ${c.cancelledBy}: ${c.cancellationReason}',
    ];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(c.title),
      subtitle: Text(lines.join('\n')),
      trailing: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(money(c.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
        StatePill(c.status),
        if (onCancel != null)
          IconButton(tooltip: 'Cancel ${c.number}', onPressed: onCancel, icon: const Icon(Icons.cancel_outlined)),
      ]),
    );
  }
}
