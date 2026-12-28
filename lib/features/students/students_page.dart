import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/state.dart';
import '../../core/student_store.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';
import 'charge_dialogs.dart';
import 'student_dialog.dart';

/// All students with what they owe. The FRO registers students and charges whole classes here.
class StudentsPage extends ConsumerStatefulWidget {
  const StudentsPage({super.key});
  @override
  ConsumerState<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends ConsumerState<StudentsPage> {
  String _q = '';
  String _filter = 'all';

  Future<void> _chargeClass(List<Student> all) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => BulkChargeDialog(all));
    if (body == null || !mounted) return;
    var result = <String, dynamic>{};
    final ok = await act(
        context, ref, () async => result = await ref.read(repoProvider).chargeMany(body), 'Students charged.');
    if (!ok || !mounted) return;
    final skipped = [
      if (result['alreadyCharged'] != 0) '${result['alreadyCharged']} already charged for this period',
      if (result['notApplicable'] != 0) '${result['notApplicable']} the fee does not apply to',
    ].join(', ');
    snack(context, '${result['charged']} charged.${skipped.isEmpty ? '' : ' Skipped: $skipped.'}');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final isFro = me.roleCode == 'FRO';
    final all = ref.watch(studentsP).valueOrNull;
    return PageBody(
      title: 'Students',
      subtitle: 'Student records and what each student owes.',
      actions: [
        if (isFro && all != null && all.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => _chargeClass(all),
            icon: const Icon(Icons.groups_rounded),
            label: const Text('Charge a class'),
          ),
        if (isFro)
          FilledButton.icon(
            style: ctaStyle(context),
            onPressed: () => editStudent(context, ref),
            icon: const Icon(Icons.person_add_rounded),
            label: const Text('Register student'),
          ),
      ],
      children: [
        AsyncBody<List<Student>>(
          value: ref.watch(studentsP),
          onRetry: () => ref.invalidate(studentsP),
          builder: (l) {
            final active = l.where((s) => s.active).toList();
            final owing = l.where((s) => s.balance > 0).toList();
            final q = _q.trim().toLowerCase();
            final shown = l
                .where((s) => switch (_filter) {
                      'owing' => s.balance > 0,
                      'left' => !s.active,
                      _ => s.active,
                    })
                .where((s) => q.isEmpty || '${s.name} ${s.number} ${s.className} ${s.guardianName}'.toLowerCase().contains(q))
                .toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ResponsiveGrid(children: [
                KpiCard(label: 'Active students', value: '${active.length}', icon: Icons.school_rounded),
                KpiCard(label: 'Students owing', value: '${owing.length}', icon: Icons.person_search_rounded),
                KpiCard(
                    label: 'Total owing',
                    value: money(owing.fold(0.0, (a, s) => a + s.balance)),
                    icon: Icons.account_balance_wallet_rounded),
              ]),
              const SizedBox(height: 16),
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(
                    onChanged: (v) => setState(() => _q = v),
                    decoration: const InputDecoration(
                        labelText: 'Search name, number, class or parent', prefixIcon: Icon(Icons.search_rounded)),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'all', label: Text('Active')),
                        ButtonSegment(value: 'owing', label: Text('Owing')),
                        ButtonSegment(value: 'left', label: Text('Left')),
                      ],
                      selected: {_filter},
                      onSelectionChanged: (x) => setState(() => _filter = x.first),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const RowHeader(['Student number', 'Name', 'Class', 'Owing', '', 'Status']),
                  if (shown.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No students here.')),
                  for (var i = 0; i < shown.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListRow(
                      path: '/app/students/${shown[i].id}',
                      ref: shown[i].number,
                      a: shown[i].name,
                      b: '${shown[i].className} | ${kSections[shown[i].section]} | ${kResidences[shown[i].residence]}',
                      amount: shown[i].balance,
                      chip: !shown[i].active
                          ? const StatusChip('Left', StatusKind.neutral)
                          : shown[i].balance > 0
                              ? const StatusChip('Owing', StatusKind.pending)
                              : const StatusChip('Nothing owing', StatusKind.success),
                    ),
                  ],
                ]),
              ),
            ]);
          },
        ),
      ],
    );
  }
}
