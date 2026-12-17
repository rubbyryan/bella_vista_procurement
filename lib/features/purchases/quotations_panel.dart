import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/open_file.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Supplier quotations on a purchase request, cheapest first, each with its written quotation attached
/// (PDF or photo), and the comparison schedule (FRM-52) when there are two or more. The Stock Controller
/// and the Operations Manager record them; everyone who signs sees them. [onUse] starts an order from one.
class QuotationsPanel extends ConsumerWidget {
  const QuotationsPanel(this.request, {super.key, this.onUse});
  final PurchaseRequest request;
  /// Order from a quotation, or with null below USD 500, where no quotation is required.
  final void Function(Quotation?)? onUse;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final v = await askFields(context,
        title: 'Add quotation',
        labels: const ['Supplier', 'Quoted total (USD)', 'Quotation number', 'Supplier contact', 'Notes'],
        required: const [true, true, false, false, false],
        confirm: 'Save quotation');
    if (v == null || !context.mounted) return;
    final amount = double.tryParse(v[1].replaceAll(',', ''));
    if (amount == null || amount < 0.01) {
      snack(context, 'Enter the quoted total as a number, e.g. 250.00.');
      return;
    }
    await act(context, ref, () => ref.read(repoProvider).addQuotation(request.id, {
          'supplierName': v[0],
          'amount': double.parse(amount.toStringAsFixed(2)),
          'reference': v[2],
          'supplierContact': v[3],
          'notes': v[4],
        }), 'Quotation saved.');
  }

  static const _maxBytes = 5 * 1024 * 1024;

  Future<void> _attach(BuildContext context, WidgetRef ref, Quotation q) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      withData: true,
    );
    final f = picked?.files.single;
    if (f == null || !context.mounted) return;
    final bytes = f.bytes;
    if (bytes == null) {
      snack(context, 'Could not read the file.');
      return;
    }
    if (bytes.length > _maxBytes) {
      snack(context, 'The file is larger than 5 MB. Scan at a lower resolution or send a smaller PDF.');
      return;
    }
    await act(context, ref, () => ref.read(repoProvider).attachQuotationFile(request.id, q.id, f.name, base64Encode(bytes)),
        'Quotation file attached.');
  }

  Future<void> _view(BuildContext context, WidgetRef ref, Quotation q) async {
    try {
      final bytes = await ref.read(repoProvider).quotationFile(request.id, q.id);
      if (!context.mounted) return;
      if (q.fileType.startsWith('image/')) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('${q.supplier}: ${q.fileName}'),
            content: InteractiveViewer(child: Image.memory(bytes, fit: BoxFit.contain)),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
          ),
        );
        return;
      }
      final opened = await openBytes(bytes, q.fileType, q.fileName);
      if (!opened && context.mounted) snack(context, 'PDF files open in the web app.');
    } catch (e) {
      if (context.mounted) snack(context, '$e');
    }
  }

  Future<void> _removeFile(BuildContext context, WidgetRef ref, Quotation q) async {
    final yes = await confirmDialog(context,
        title: 'Remove the file?', message: '${q.fileName} from ${q.supplier}\'s quotation', confirmLabel: 'Remove');
    if (yes && context.mounted) {
      await act(context, ref, () => ref.read(repoProvider).removeQuotationFile(request.id, q.id), 'File removed.');
    }
  }

  /// FRM-52: the quotations side by side, cheapest first, with how much more each one costs.
  Widget _schedule(List<Quotation> list) {
    final low = list.map((q) => q.amount).reduce((a, b) => a < b ? a : b);
    final suppliers = {for (final q in list) q.supplier.trim().toLowerCase()}.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Comparison schedule (FRM-52)', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Table(
          columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(2), 2: FlexColumnWidth(2), 3: FlexColumnWidth(2)},
          children: [
            const TableRow(children: [
              Text('Supplier', style: TextStyle(fontWeight: FontWeight.w600)),
              Text('Quoted', style: TextStyle(fontWeight: FontWeight.w600)),
              Text('Above lowest', style: TextStyle(fontWeight: FontWeight.w600)),
              Text('Written quote', style: TextStyle(fontWeight: FontWeight.w600)),
            ]),
            for (final q in list)
              TableRow(children: [
                Text(q.supplier),
                Text(money(q.amount)),
                Text(q.amount == low ? 'Lowest' : '+${money(q.amount - low)}'),
                Text(q.hasFile ? 'Attached' : 'Missing'),
              ]),
          ],
        ),
        const SizedBox(height: 4),
        Text('$suppliers different supplier${suppliers == 1 ? '' : 's'}; '
            '${list.where((q) => q.hasFile).length} of ${list.length} written quotations attached.'),
      ]),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Quotation q) async {
    final yes = await confirmDialog(context,
        title: 'Remove quotation?', message: '${q.supplier}, ${money(q.amount)}', confirmLabel: 'Remove');
    if (yes && context.mounted) {
      await act(context, ref, () => ref.read(repoProvider).deleteQuotation(request.id, q.id), 'Quotation removed.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionProvider)?.role;
    final canEdit = (role == Role.stores || role == Role.om) && !request.isClosed;
    final canDelete = canEdit && request.status != 'CONVERTED_TO_PO';
    final quotes = ref.watch(quotationsP(request.id));
    final list = quotes.valueOrNull ?? const <Quotation>[];
    final needed = request.quotationsNeeded;
    final suppliers = {for (final q in list) q.supplier.trim().toLowerCase()}.length;
    final enough = suppliers >= needed;

    return Panel(
      title: 'Quotations',
      trailing: canEdit
          ? TextButton.icon(
              onPressed: () => _add(context, ref), icon: const Icon(Icons.add_rounded), label: const Text('Add quotation'))
          : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (quotes.hasError)
          Text('${quotes.error}')
        else if (quotes.isLoading && list.isEmpty)
          const Text('Loading...')
        else if (list.isEmpty)
          Text(needed == 0
              ? 'No quotation is needed below USD 500: the invoice or receipt and the GRV are the documents.'
              : 'No quotations recorded yet.'),
        if (!enough && !request.isClosed)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(needed == 3
                ? 'Purchases of USD 500 or more need written quotations from three suppliers before the order ($suppliers of 3).'
                : 'No quotation is needed below USD 500.'),
          )
        else if (onUse != null && list.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Compare the quotations, then choose the supplier to order from.'),
          ),
        if (onUse != null && needed == 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: () => onUse!(null),
              icon: const Icon(Icons.receipt_long_rounded),
              label: const Text('Create order without a quotation'),
            ),
          ),
        if (list.length >= 2) _schedule(list),
        for (final q in list)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${q.supplier} | ${money(q.amount)}'),
            subtitle: Text([
              if (q.reference.isNotEmpty) q.reference,
              if (q.contact.isNotEmpty) q.contact,
              if (q.notes.isNotEmpty) q.notes,
              'recorded by ${q.by}',
              q.hasFile ? 'file: ${q.fileName}' : 'no written quotation attached',
            ].join(' | ')),
            trailing: Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (q.hasFile)
                IconButton(
                    tooltip: 'Open the written quotation',
                    onPressed: () => _view(context, ref, q),
                    icon: const Icon(Icons.visibility_rounded)),
              if (canEdit)
                IconButton(
                    tooltip: q.hasFile ? 'Replace the file' : 'Attach the written quotation (PDF or photo)',
                    onPressed: () => _attach(context, ref, q),
                    icon: const Icon(Icons.attach_file_rounded)),
              if (canDelete && q.hasFile)
                IconButton(
                    tooltip: 'Remove the file',
                    onPressed: () => _removeFile(context, ref, q),
                    icon: const Icon(Icons.link_off_rounded)),
              if (onUse != null && enough) TextButton(onPressed: () => onUse!(q), child: const Text('Order from')),
              if (canDelete)
                IconButton(
                    tooltip: 'Remove quotation',
                    onPressed: () => _delete(context, ref, q),
                    icon: const Icon(Icons.delete_outline_rounded)),
            ]),
          ),
      ]),
    );
  }
}
