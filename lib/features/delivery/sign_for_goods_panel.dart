import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/signatures.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// The requester signs for delivered goods (BVC-BOP-PROC-003, 3.6). Shown on
/// their requisition after Stores has verified the delivery.
class SignForGoodsPanel extends ConsumerStatefulWidget {
  const SignForGoodsPanel(this.grv, {super.key});
  final Grv grv;

  @override
  ConsumerState<SignForGoodsPanel> createState() => _SignForGoodsPanelState();
}

class _SignForGoodsPanelState extends ConsumerState<SignForGoodsPanel> {
  final _pad = GlobalKey<SignatureFieldState>();
  final _remarks = TextEditingController();
  bool _signed = false;
  bool _busy = false;

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _sign() async {
    setState(() => _busy = true);
    await act(context, ref, () async {
      final image = await _pad.currentState!.capture();
      await ref.read(repoProvider).grvSignByRequester(widget.grv.id, image, _remarks.text);
    }, 'Signed. Waiting for the Operations Manager to add the goods to stock.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.grv;
    return Panel(
      title: 'Sign for the delivery',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${g.supplier} delivered these goods and ${g.verifiedBy ?? 'Stores'} checked them (${g.number}). '
            'Sign if they are what you asked for. If something is wrong, do not sign: tell Stores or the Operations Manager.'),
        const SizedBox(height: 12),
        for (final l in g.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('${l.item.label}: ${qty(l.accepted)} ${l.uom} accepted'
                '${l.rejected > 0 ? ', ${qty(l.rejected)} rejected' : ''}'),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _remarks,
          maxLength: 1000,
          decoration: const InputDecoration(labelText: 'Remarks (optional)', counterText: ''),
        ),
        const SizedBox(height: 12),
        const Text('Your signature'),
        const SizedBox(height: 8),
        SignatureField(key: _pad, onChanged: (x) => setState(() => _signed = x)),
        const SizedBox(height: 12),
        Builder(
          builder: (c) => FilledButton(
            style: ctaStyle(c),
            onPressed: (_busy || !_signed) ? null : _sign,
            child: const Text('Sign for the goods'),
          ),
        ),
      ]),
    );
  }
}
