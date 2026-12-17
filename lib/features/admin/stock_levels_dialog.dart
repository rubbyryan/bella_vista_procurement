import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Every item needs a minimum, reorder and maximum level above 0, with minimum <= reorder <= maximum
/// (the server checks the same). Returns what is wrong, or null.
String? levelsProblem(double? min, double? reorder, double? max) {
  if (min == null || reorder == null || max == null) return 'Enter a number in all three levels';
  if (min <= 0 || reorder <= 0 || max <= 0) return 'All three levels must be more than 0';
  if (reorder < min) return 'Reorder level cannot be lower than the minimum';
  if (max < reorder) return 'Maximum cannot be lower than the reorder level';
  return null;
}

/// Lets the Stores Controller set an item's minimum, reorder and maximum levels.
Future<void> showStockLevelsDialog(BuildContext context, WidgetRef ref, Item item) =>
    showDialog<void>(context: context, builder: (_) => _StockLevelsDialog(item: item));

class _StockLevelsDialog extends ConsumerStatefulWidget {
  const _StockLevelsDialog({required this.item});
  final Item item;
  @override
  ConsumerState<_StockLevelsDialog> createState() => _StockLevelsDialogState();
}

class _StockLevelsDialogState extends ConsumerState<_StockLevelsDialog> {
  String _show(double v) => v <= 0 ? '' : qty(v);
  late final _min = TextEditingController(text: _show(widget.item.minLevel));
  late final _reorder = TextEditingController(text: _show(widget.item.reorderLevel));
  late final _max = TextEditingController(text: _show(widget.item.maxLevel));
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_min, _reorder, _max]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _n(TextEditingController c) => double.tryParse(c.text.trim());

  @override
  Widget build(BuildContext context) {
    final problem = levelsProblem(_n(_min), _n(_reorder), _n(_max));
    Widget field(TextEditingController c, String label) => Expanded(
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: '$label (${widget.item.uom})'),
          ),
        );
    return AlertDialog(
      title: Text('Stock levels: ${widget.item.name}'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Minimum: never fall below. Reorder: raise a restock when stock reaches it. '
              'Maximum: the most to hold, which caps the restock suggestion.'),
          const SizedBox(height: 12),
          Row(children: [field(_min, 'Minimum'), const SizedBox(width: 8), field(_reorder, 'Reorder'), const SizedBox(width: 8), field(_max, 'Maximum')]),
          if (problem != null && [_min, _reorder, _max].any((c) => c.text.trim().isNotEmpty)) ...[
            const SizedBox(height: 8),
            Text(problem, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy || problem != null
              ? null
              : () async {
                  setState(() => _busy = true);
                  final ok = await act(
                    context,
                    ref,
                    () => ref.read(repoProvider).setStockLevels(widget.item.id, _n(_min)!, _n(_reorder)!, _n(_max)!),
                    'Stock levels saved for ${widget.item.name}.',
                  );
                  if (!mounted) return;
                  if (ok) {
                    Navigator.pop(context);
                  } else {
                    setState(() => _busy = false);
                  }
                },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
