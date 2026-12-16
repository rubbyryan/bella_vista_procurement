import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Public holidays and college closures. They are not working days, so they are skipped when the system works
/// out the 2-working-day deadline for acquitting purchase advances and petty cash handouts
/// (BVC-BOP-FIN-028 s.4.6 and s.6). The System Administrator keeps the list; everyone else can see it.
class HolidaysPage extends ConsumerStatefulWidget {
  const HolidaysPage({super.key});

  @override
  ConsumerState<HolidaysPage> createState() => _HolidaysPageState();
}

class _HolidaysPageState extends ConsumerState<HolidaysPage> {
  final _name = TextEditingController();
  DateTime? _date;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3, 12, 31),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _add() async {
    setState(() => _busy = true);
    final ok = await act(context, ref, () => ref.read(repoProvider).addHoliday(_date!, _name.text), 'Holiday added.');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) {
        _date = null;
        _name.clear();
      }
    });
  }

  Future<void> _delete(Holiday h) async {
    final yes = await confirmDialog(context,
        title: 'Remove holiday',
        message: 'Remove ${h.name} (${dmy(h.date)})? Due dates will be worked out again without it.',
        confirmLabel: 'Remove');
    if (yes && mounted) {
      await act(context, ref, () => ref.read(repoProvider).deleteHoliday(h.id), 'Holiday removed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const SizedBox();
    final canManage = me.role == Role.admin;
    final nameOk = _name.text.trim().isNotEmpty;
    return PageBody(
      title: 'Public holidays',
      subtitle: 'Not working days: skipped when working out the 2 working days to acquit advances and petty cash.',
      children: [
        if (canManage) ...[
          Panel(
            title: 'Add a holiday or closure',
            child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.event_rounded),
                label: Text(_date == null ? 'Choose date' : dmy(_date!)),
              ),
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _name,
                  maxLength: 120,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Name, e.g. Heroes Day', counterText: ''),
                ),
              ),
              Builder(
                builder: (c) => FilledButton(
                  style: ctaStyle(c),
                  onPressed: _busy || _date == null || !nameOk ? null : _add,
                  child: const Text('Add'),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 16),
        ],
        AsyncBody<List<Holiday>>(
          value: ref.watch(holidaysP),
          onRetry: () => ref.invalidate(holidaysP),
          builder: (list) {
            final today = DateTime.now();
            final start = DateTime(today.year, today.month, today.day);
            final upcoming = list.where((h) => !h.date.isBefore(start)).toList();
            final past = list.where((h) => h.date.isBefore(start)).toList();
            Widget row(Holiday h) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_busy_rounded),
                  title: Text(h.name),
                  subtitle: Text(dmy(h.date)),
                  trailing: canManage
                      ? IconButton(
                          tooltip: 'Remove',
                          onPressed: () => _delete(h),
                          icon: const Icon(Icons.delete_outline_rounded),
                        )
                      : null,
                );
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Panel(
                title: 'Coming up',
                child: upcoming.isEmpty
                    ? const Text('No holidays entered. Only weekends are skipped.')
                    : Column(children: [for (final h in upcoming) row(h)]),
              ),
              if (past.isNotEmpty) ...[
                const SizedBox(height: 16),
                Panel(title: 'Past', child: Column(children: [for (final h in past) row(h)])),
              ],
            ]);
          },
        ),
      ],
    );
  }
}
