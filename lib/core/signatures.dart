import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'signature_png.dart';
import 'state.dart';
import 'widgets.dart';

/// A signature pad whose drawing can be read as a PNG data URL:
/// give it a GlobalKey<SignatureFieldState> and call [SignatureFieldState.capture].
class SignatureField extends StatefulWidget {
  const SignatureField({super.key, required this.onChanged});

  /// Called with true once something has been drawn, false after Clear.
  final ValueChanged<bool> onChanged;

  @override
  State<SignatureField> createState() => SignatureFieldState();
}

class SignatureFieldState extends State<SignatureField> {
  static const _height = 140.0;
  List<List<Offset>> _strokes = const [];

  Future<String> capture() {
    final box = context.findRenderObject() as RenderBox;
    return signatureDataUrl(_strokes, Size(box.size.width, _height));
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SignaturePad(
          height: _height,
          onChanged: (s) {
            _strokes = s;
            widget.onChanged(s.isNotEmpty);
          },
        ),
      );
}

/// A stored signature, on white in every theme.
class SignatureImage extends ConsumerWidget {
  const SignatureImage(this.id, this.signer, {super.key});
  final int id;
  final String signer;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        width: 120,
        height: 44,
        color: Colors.white,
        child: ref.watch(signatureImageP(id)).when(
              data: (b) => Image.memory(b, fit: BoxFit.contain, semanticLabel: 'Signature of $signer'),
              loading: () => const SizedBox(),
              error: (_, __) => const Icon(Icons.draw_rounded, color: Colors.black45),
            ),
      );
}

/// One signed decision: who, when, comment and the stored signature image.
class SignedEntry extends StatelessWidget {
  const SignedEntry(this.entry, {super.key});
  final ApprovalEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(spacing: 16, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (e.signatureId != null) SignatureImage(e.signatureId!, e.by),
        Text(
          '${approvalStepLabel(e.step)}: ${e.approved ? 'signed' : 'rejected'} by ${e.by}'
          '${e.at == null ? '' : ' (${stamp(e.at!)})'}${e.comment == null ? '' : ' - "${e.comment}"'}',
          style: e.approved ? null : TextStyle(color: t.colorScheme.error),
        ),
      ]),
    );
  }
}
