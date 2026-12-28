import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/student_store.dart';
import '../../core/widgets.dart';

/// Paid uniform invoices that Stores still has to hand over (BVC-BOP-PROC-003 s.5).
class UniformsPage extends ConsumerWidget {
  const UniformsPage({super.key});

  Future<void> _release(BuildContext context, WidgetRef ref, StudentCharge c) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ReleaseDialog(c));
    if (body == null || !context.mounted) return;
    await act(context, ref, () => ref.read(repoProvider).releaseUniforms(c.id, body), 'Uniforms handed over.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => PageBody(
        title: 'Uniforms to hand over',
        subtitle: 'Only fully paid invoices appear here. Hand over on a signed issue note (FRM-51).',
        children: [
          AsyncBody<List<StudentCharge>>(
            value: ref.watch(uniformsToReleaseP),
            onRetry: () => ref.invalidate(uniformsToReleaseP),
            builder: (l) => Panel(
              child: Column(children: [
                if (l.isEmpty)
                  const Padding(padding: EdgeInsets.all(16), child: Text('No paid uniforms are waiting.')),
                for (final c in l)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    title: Text('${c.studentName} (${c.studentNumber}), ${c.className}'),
                    subtitle: Text('${c.number}\n'
                        '${c.lines.where((x) => x.outstanding > 0).map((x) => '${x.outstanding} x ${x.item}').join('; ')}'),
                    trailing: FilledButton(onPressed: () => _release(context, ref, c), child: const Text('Hand over')),
                  ),
              ]),
            ),
          ),
        ],
      );
}

class _ReleaseDialog extends ConsumerStatefulWidget {
  const _ReleaseDialog(this.charge);
  final StudentCharge charge;
  @override
  ConsumerState<_ReleaseDialog> createState() => _ReleaseDialogState();
}

class _ReleaseDialogState extends ConsumerState<_ReleaseDialog> {
  late final List<UniformLine> _lines = widget.charge.lines.where((l) => l.outstanding > 0).toList();
  late final Map<int, int> _qty = {for (final l in _lines) l.id: l.outstanding};
  final _recipient = TextEditingController();
  final _storesPad = GlobalKey<SignatureFieldState>();
  final _recipientPad = GlobalKey<SignatureFieldState>();
  int? _location;
  bool _storesSigned = false, _recipientSigned = false;

  @override
  void dispose() {
    _recipient.dispose();
    super.dispose();
  }

  double _onHand(List<Balance> b, UniformLine l) => b
      .where((x) => x.location.id == _location && x.item.id == l.itemId)
      .fold(0.0, (a, x) => a + x.qty);

  Future<void> _submit() async {
    final stores = await _storesPad.currentState!.capture();
    final recipient = await _recipientPad.currentState!.capture();
    if (!mounted) return;
    Navigator.pop(context, {
      'locationId': _location,
      'lines': [
        for (final e in _qty.entries)
          if (e.value > 0) {'lineId': e.key, 'quantity': e.value},
      ],
      'receivedBy': _recipient.text.trim(),
      'storesSignature': {'image': stores},
      'recipientSignature': {'image': recipient},
    });
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    final balances = ref.watch(balancesP).valueOrNull ?? const <Balance>[];
    final itemIds = _lines.map((l) => l.itemId).toSet();
    final locations = {
      for (final b in balances)
        if (b.qty > 0 && itemIds.contains(b.item.id)) b.location.id: b.location.name,
    };
    final ok = _location != null &&
        _qty.values.any((q) => q > 0) &&
        _lines.every((l) => _qty[l.id]! <= _onHand(balances, l)) &&
        _recipient.text.trim().isNotEmpty &&
        _storesSigned &&
        _recipientSigned;
    return AlertDialog(
      title: Text('Hand over: ${widget.charge.studentName}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 6),
            if (locations.isEmpty)
              const Text('None of these uniforms is in stock at any location.')
            else
              DropdownButtonFormField<int>(
                value: _location,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'From location *'),
                items: [for (final e in locations.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _location = v),
              ),
            gap,
            for (final l in _lines)
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.item),
                    Text(
                        '${l.outstanding} to hand over'
                        '${_location == null ? '' : ' | ${qty(_onHand(balances, l))} here'}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
                IconButton(
                  tooltip: 'One less ${l.item}',
                  onPressed: _qty[l.id]! == 0 ? null : () => setState(() => _qty[l.id] = _qty[l.id]! - 1),
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                ),
                SizedBox(width: 24, child: Text('${_qty[l.id]}', textAlign: TextAlign.center)),
                IconButton(
                  tooltip: 'One more ${l.item}',
                  onPressed: _qty[l.id]! >= l.outstanding ? null : () => setState(() => _qty[l.id] = _qty[l.id]! + 1),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
              ]),
            gap,
            TextField(
              controller: _recipient,
              maxLength: 150,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Received by *', counterText: ''),
            ),
            gap,
            const Text('Stores Controller signs *'),
            const SizedBox(height: 4),
            SignatureField(key: _storesPad, onChanged: (v) => setState(() => _storesSigned = v)),
            gap,
            const Text('Person receiving countersigns *'),
            const SizedBox(height: 4),
            SignatureField(key: _recipientPad, onChanged: (v) => setState(() => _recipientSigned = v)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: ok ? _submit : null, child: const Text('Sign and hand over')),
      ],
    );
  }
}
