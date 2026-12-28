import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/student_store.dart';
import '../../core/widgets.dart';
import 'student_dialog.dart';

/// Students who may eat in the dining hall on a day (FRM-23, BVC-BOP-KIT-017 s.5).
class DinersPage extends ConsumerStatefulWidget {
  const DinersPage({super.key});
  @override
  ConsumerState<DinersPage> createState() => _DinersPageState();
}

class _DinersPageState extends ConsumerState<DinersPage> {
  late DateTime _day = () {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }();
  String _q = '';

  @override
  Widget build(BuildContext context) => PageBody(
        title: 'Student diners',
        subtitle: 'Boarders, and day scholars whose lunch is fully paid for the day. Staff are not on this list.',
        children: [
          AsyncBody<DinersList>(
            value: ref.watch(dinersP(_day)),
            onRetry: () => ref.invalidate(dinersP(_day)),
            builder: (d) {
              final shown = d.diners.where((x) => _q.isEmpty || '${x.name} ${x.number} ${x.className}'.toLowerCase().contains(_q));
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ResponsiveGrid(children: [
                  KpiCard(label: 'Boarders (all meals)', value: '${d.boarders}', icon: Icons.hotel_rounded),
                  KpiCard(label: 'Day scholars (lunch)', value: '${d.dayScholars}', icon: Icons.lunch_dining_rounded),
                  KpiCard(label: 'Students at lunch', value: '${d.diners.length}', icon: Icons.restaurant_rounded),
                ]),
                const SizedBox(height: 16),
                Panel(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(spacing: 12, runSpacing: 12, children: [
                      SizedBox(width: 200, child: DateField('Day', _day, (x) => setState(() => _day = x))),
                      SizedBox(
                        width: 280,
                        child: TextField(
                          onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                          decoration:
                              const InputDecoration(labelText: 'Search name or class', prefixIcon: Icon(Icons.search_rounded)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    if (shown.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No students here.')),
                    for (final x in shown)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        title: Text(x.name),
                        subtitle: Text('${x.number} | ${x.className} | ${kResidences[x.residence]}\n'
                            '${x.entitlement}${x.paidUntil == null ? '' : ', paid to ${dmy(x.paidUntil!)}'}'),
                      ),
                  ]),
                ),
              ]);
            },
          ),
        ],
      );
}
